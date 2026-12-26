/*
 * marks_test.c — tests of the C API v2 for marks, Save and XFDF (task 11.3a3,
 * SRC/NATIVE/macos/leanpdf_marks.h). Built and run by SRC/NATIVE/macos/tests/run_marks.sh:
 *
 *   marks_test PLAIN.pdf AES.pdf RC4.pdf OUTDIR WORKER
 *
 * Writes OUTDIR/saved.pdf (the first save, for an external `qpdf --check`) and
 * OUTDIR/export.xfdf. Exit status 0 when every check passes. Never opens a window.
 *
 * Every document is opened, saved, checked and previewed by the confined WORKER (task 29.12a). The
 * saved bytes are compared with the save made in this process (same_as_in_process); async_saves
 * writes a file as the app does, only after a save that succeeded, and checks that a stalled or
 * refused save leaves it as it was, byte for byte.
 */
#include "../../c/leanpdf_assert.h" /* before lean.h */
#include "../leanpdf_marks.h"

#include <lean/lean.h>

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

/* The in-process save (LeanPdf/Shell/FfiMarks.lean, testSave): only this test refers to it. */
extern lean_object *leanpdf_marks_lean_test_save(lean_object *h, lean_object *seed, lean_object *date);
extern lean_object *leanpdf_internal_marks_snapshot(leanpdf_marks *m); /* leanpdf_marks.c */

static int failures = 0;
static int checks = 0;

#define CHECK(cond, ...)                                              \
    do {                                                              \
        checks++;                                                     \
        if (!(cond)) {                                                \
            failures++;                                               \
            fprintf(stderr, "FAIL %s:%d: %s: ", __FILE__, __LINE__, #cond); \
            fprintf(stderr, __VA_ARGS__);                             \
            fprintf(stderr, "\n");                                    \
        }                                                             \
    } while (0)

static uint8_t *read_all(const char *path, size_t *len) {
    FILE *f = fopen(path, "rb");
    if (!f) { perror(path); exit(2); }
    fseek(f, 0, SEEK_END);
    long n = ftell(f);
    fseek(f, 0, SEEK_SET);
    uint8_t *buf = malloc(n > 0 ? (size_t)n : 1);
    if (!buf || fread(buf, 1, (size_t)n, f) != (size_t)n) { perror(path); exit(2); }
    fclose(f);
    *len = (size_t)n;
    return buf;
}

static void write_all(const char *path, const uint8_t *p, size_t n) {
    FILE *f = fopen(path, "wb");
    if (!f || fwrite(p, 1, n, f) != n) { perror(path); exit(2); }
    fclose(f);
}

static const char *nz(const char *s) { return s ? s : "(null)"; }

static size_t count_all(leanpdf_marks *m) {
    leanpdf_mark_list l;
    char *err = NULL;
    if (leanpdf_marks_list_all(m, &l, &err) != 0) { free(err); return (size_t)-1; }
    size_t n = l.count;
    leanpdf_free_mark_list(&l);
    return n;
}

static const leanpdf_mark *find(const leanpdf_mark_list *l, uint64_t id) {
    for (size_t i = 0; i < l->count; i++)
        if (l->marks[i].id == id) return &l->marks[i];
    return NULL;
}

static const char *fixed_date = "D:20261124120000Z";

static int near(double a, double b) { return a - b <= 1.0 / 500 && b - a <= 1.0 / 500; }

static double now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1e3 + ts.tv_nsec / 1e6;
}

/* The save of `m` through the workers holds the bytes of the save made in this process (Save.build,
   which parses the document here), with the same date and seed. */
static void same_as_in_process(leanpdf_marks *m, const uint8_t *seed, size_t seed_len,
                               const leanpdf_save_result *r, const char *what) {
    lean_object *sd = lean_alloc_sarray(1, seed_len, seed_len);
    if (seed_len) memcpy(lean_sarray_cptr(sd), seed, seed_len);
    lean_object *e = leanpdf_marks_lean_test_save(leanpdf_internal_marks_snapshot(m), sd,
                                                  lean_mk_string(fixed_date));
    lean_object *v = lean_ctor_get(e, 0);
    int ok = lean_obj_tag(e) == 1;
    CHECK(ok, "%s: the save in this process: %s", what, ok ? "" : lean_string_cstr(v));
    CHECK(ok && lean_sarray_size(v) == r->size && memcmp(lean_sarray_cptr(v), r->bytes, r->size) == 0,
          "%s: the workers' save has the in-process save's bytes (%zu)", what, r->size);
    if (ok) printf("%s: %zu bytes, workers == in-process\n", what, r->size);
    lean_dec(e);
}

/* D28 (4) and D29, computed from the end box `e` of a note's text alone: the icon is a square of 4/5
   of the box's height, from 8 to 14 units, whose lower-left corner is 1 unit inside the box's upper-right corner. */
static leanpdf_box icon_at_end(leanpdf_box e) {
    double h = e.ury - e.lly, s = h * 4 / 5;
    if (s < 8) s = 8;
    if (s > 14) s = 14;
    leanpdf_box r = {e.urx - 1, e.ury - 1, e.urx - 1 + s, e.ury - 1 + s};
    return r;
}

static int same_box(leanpdf_box a, leanpdf_box b) {
    return near(a.llx, b.llx) && near(a.lly, b.lly) && near(a.urx, b.urx) && near(a.ury, b.ury);
}

/* Issue #11's layout, "blue crates" and "before" on one line of the letter-size page, and lines
   of other heights: each comment's icon is at the end of its text (D29). */
static void end_of_text_notes(const uint8_t *plain, size_t plen) {
    char *err = NULL;
    leanpdf_marks *m = leanpdf_marks_create(plain, plen, &err);
    CHECK(m != NULL, "end-of-text store: %s", nz(err));
    if (!m) { free(err); return; }
    /* sides 8, 8, 12 (4/5 of 15), 8 (the lower limit, for 9) and 14 (the upper one, for 20) */
    leanpdf_box words[] = {{100, 698, 166, 708}, {170, 698, 202, 708}, {100, 640, 180, 655},
                           {100, 600, 150, 609}, {100, 540, 220, 560}};
    const char *texts[] = {"first", "second", "third", "fourth", "fifth"};
    enum { N = sizeof words / sizeof words[0] };
    uint64_t ids[N] = {0};
    for (int i = 0; i < N; i++) {
        uint64_t h = 0;
        CHECK(leanpdf_marks_add_highlight(m, 0, LEANPDF_COLOR_GREEN, &words[i], 1, &h, &err) == 0 &&
              leanpdf_marks_add_comment(m, h, texts[i], &ids[i], &err) == 0,
              "comment %d: %s", i, nz(err));
    }
    leanpdf_mark_list l = {0};
    CHECK(leanpdf_marks_list(m, 0, &l, &err) == 0, "end-of-text list: %s", nz(err));
    for (int i = 0; i < N; i++) {
        const leanpdf_mark *n = find(&l, ids[i]);
        leanpdf_box want = icon_at_end(words[i]);
        CHECK(n && n->is_comment && !n->icon_moved && n->has_rect && same_box(n->rect, want),
              "end-of-text rectangle %d: %g %g %g %g, expected %g %g %g %g", i, n ? n->rect.llx : -1,
              n ? n->rect.lly : -1, n ? n->rect.urx : -1, n ? n->rect.ury : -1, want.llx, want.lly,
              want.urx, want.ury);
        CHECK(ids[i] && leanpdf_marks_hit_at(m, 0, (want.llx + want.urx) / 2,
                                             (want.lly + want.ury) / 2) == ids[i],
              "comment hit %d", i);
    }
    leanpdf_free_mark_list(&l);
    leanpdf_marks_release(m);
    free(err);
}

/* ---- task 29.12a: asynchronous, stalled and refused saves ---- */
typedef struct {
    dispatch_semaphore_t done;
    leanpdf_request_id id;
    leanpdf_status status;
    int code, calls;
    char error[512];
    leanpdf_save_result r;
} saved;

static void on_save(void *c, leanpdf_request_id id, leanpdf_status st, int code, const char *err,
                    leanpdf_save_result *r) {
    saved *s = c;
    s->id = id;
    s->status = st;
    s->code = code;
    s->calls++;
    if (err) snprintf(s->error, sizeof s->error, "%s", err);
    if (r) s->r = *r;
    dispatch_semaphore_signal(s->done);
}

static dispatch_queue_t sq;

/* Submits a save and waits for its callback; the milliseconds from the submission. */
/* Whether the `n` bytes at `p` contain `sub`. An export has a length and no terminating zero, so
   strstr would read past its end (found by AddressSanitizer, 13.11 and 29.15). */
static int bytes_contain(const uint8_t *p, size_t n, const char *sub) {
    size_t k = strlen(sub);
    for (size_t i = 0; p && k <= n && i <= n - k; i++)
        if (memcmp(p + i, sub, k) == 0) return 1;
    return 0;
}

static double save_async(leanpdf_marks *m, const uint8_t *seed, size_t seed_len, saved *s) {
    memset(s, 0, sizeof *s);
    s->done = dispatch_semaphore_create(0);
    double t0 = now_ms();
    leanpdf_request_id id = leanpdf_marks_save_build_async(m, seed, seed_len, fixed_date, 0, sq, on_save, s);
    double dt = now_ms() - t0;
    CHECK(id > 0 && dt < 200, "the asynchronous save returned at once (%.0f ms)", dt);
    CHECK(dispatch_semaphore_wait(s->done, dispatch_time(DISPATCH_TIME_NOW, 60000000000L)) == 0 &&
              s->calls == 1 && s->id == id,
          "the save called back once");
    return now_ms() - t0;
}

/* The app's order: only a save that succeeded is written to `path`. Checks that the file then holds
   the result, or after a failure still `orig`. */
static void write_if_saved(const char *path, saved *s, const uint8_t *orig, size_t n, const char *what) {
    if (s->status == LEANPDF_STATUS_OK) write_all(path, s->r.bytes, s->r.size);
    size_t k = 0;
    uint8_t *now = read_all(path, &k);
    if (s->status == LEANPDF_STATUS_OK)
        CHECK(k == s->r.size && memcmp(now, s->r.bytes, k) == 0, "%s: the file holds the save", what);
    else
        CHECK(k == n && memcmp(now, orig, n) == 0 && !s->r.bytes, "%s: the file is unchanged", what);
    free(now);
}

/* A store with one new highlight on the document at `path`, opened with `o`. */
static leanpdf_marks *marked(const char *path, const leanpdf_open_options *o) {
    char *err = NULL;
    leanpdf_document *d = leanpdf_doc_open_file(path, o, &err);
    CHECK(d != NULL, "open %s: %s", path, nz(err));
    leanpdf_marks *m = d ? leanpdf_marks_create_doc(d, &err) : NULL;
    leanpdf_doc_release(d); /* the store keeps the document open */
    leanpdf_box b = {100, 698, 166, 708};
    CHECK(m && leanpdf_marks_add_highlight(m, 0, LEANPDF_COLOR_YELLOW, &b, 1, NULL, &err) == 0,
          "a new highlight: %s", nz(err));
    free(err);
    return m;
}

/* A one-page document certified with /DocMDP /P 1: Save must refuse it. */
static size_t certified_pdf(char *b, size_t cap) {
    static const char *objs[] = {
        ("<< /Type /Catalog /Pages 2 0 R /AcroForm << /SigFlags 3 /Fields [] >> /Perms << /DocMDP << "
        "/Type /Sig /Reference [<< /TransformMethod /DocMDP /TransformParams << /P 1 >> >>] >> >> >>"),
        "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] >>",
    };
    size_t n = (size_t)snprintf(b, cap, "%%PDF-1.7\n"), at[4] = {0};
    for (int i = 1; i <= 3; i++) {
        at[i] = n;
        n += (size_t)snprintf(b + n, cap - n, "%d 0 obj\n%s\nendobj\n", i, objs[i - 1]);
    }
    size_t x = n;
    n += (size_t)snprintf(b + n, cap - n, "xref\n0 4\n0000000000 65535 f \n");
    for (int i = 1; i <= 3; i++) n += (size_t)snprintf(b + n, cap - n, "%010zu 00000 n \n", at[i]);
    return n + (size_t)snprintf(b + n, cap - n,
                                "trailer\n<< /Size 4 /Root 1 0 R >>\nstartxref\n%zu\n%%%%EOF\n", x);
}

/* ---- tasks 29.8d and 29.11: two highlights on one text, a full page ---- */

/* A one-page document whose page has `n` annotations; the first ones are `first` (up to a NULL; NULL:
   none), as the objects 4, 5, ..., the others of another program. The caller frees it. */
static uint8_t *annots_pdf(int n, const char *const *first, size_t *len) {
    size_t cap = 4096 + (size_t)n * 128, k = 0;
    char *b = malloc(cap);
    size_t *at = calloc((size_t)n + 4, sizeof *at);
    if (!b || !at) exit(2);
#define PUT(...) (k += (size_t)snprintf(b + k, cap - k, __VA_ARGS__))
    PUT("%%PDF-1.7\n");
    at[1] = k; PUT("1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n");
    at[2] = k; PUT("2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n");
    at[3] = k; PUT("3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Annots [");
    for (int i = 0; i < n; i++) PUT("%d 0 R ", i + 4);
    PUT("] >>\nendobj\n");
    for (int i = 0; i < n; i++) {
        at[i + 4] = k;
        if (first && *first) {
            PUT("%d 0 obj\n<< /Type /Annot %s >>\nendobj\n", i + 4, *first++);
            continue;
        }
        PUT("%d 0 obj\n<< /Type /Annot /Subtype /Square /Rect [%d 10 %d 15] >>\nendobj\n", i + 4,
            i % 500, i % 500 + 5);
    }
    size_t x = k;
    PUT("xref\n0 %d\n0000000000 65535 f \n", n + 4);
    for (int i = 1; i < n + 4; i++) PUT("%010zu 00000 n \n", at[i]);
    PUT("trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%zu\n%%%%EOF\n", n + 4, x);
#undef PUT
    if (k >= cap) exit(2);
    free(at);
    *len = k;
    return (uint8_t *)b;
}

/* A one-page document whose page has `n` annotations of another program; the caller frees it. */
static uint8_t *foreign_pdf(int n, size_t *len) { return annots_pdf(n, NULL, len); }

/* Saves `m` as the app does and opens a store of the result (NULL: a check failed). */
static leanpdf_marks *saved_store(leanpdf_marks *m, size_t written, size_t total, const char *what) {
    char *err = NULL;
    leanpdf_save_result r = {0};
    int code = leanpdf_marks_save_build(m, NULL, 0, fixed_date, 0, &r, &err);
    CHECK(code == LEANPDF_SAVE_OK && r.marks_written == written && r.marks_total == total,
          "%s: %d %s, %zu written, %zu in the file", what, code, nz(err), r.marks_written, r.marks_total);
    leanpdf_marks *n = code == LEANPDF_SAVE_OK ? leanpdf_marks_create(r.bytes, r.size, &err) : NULL;
    CHECK(n != NULL, "%s: reopen: %s", what, nz(err));
    leanpdf_free_save_result(&r);
    free(err);
    return n;
}

/* Whether note `id` is listed as a comment in colour `color`. */
static int comment_in(leanpdf_marks *m, uint64_t id, int color) {
    leanpdf_mark_list l = {0};
    if (leanpdf_marks_list(m, 0, &l, NULL) != 0) return 0;
    const leanpdf_mark *c = find(&l, id);
    int ok = c && c->is_comment && c->color == color;
    leanpdf_free_mark_list(&l);
    return ok;
}

static void shared_comment(const uint8_t *plain, size_t plen) {
    char *err = NULL;
    leanpdf_marks *m = leanpdf_marks_create(plain, plen, &err);
    CHECK(m != NULL, "shared: %s", nz(err));
    leanpdf_box q = {100, 698, 166, 708};
    uint64_t a = 0, b = 0, c = 0, again = 0;
    CHECK(leanpdf_marks_add_highlight(m, 0, LEANPDF_COLOR_YELLOW, &q, 1, &a, &err) == 0 &&
              leanpdf_marks_add_highlight(m, 0, LEANPDF_COLOR_GREEN, &q, 1, &b, &err) == 0 &&
              leanpdf_marks_add_comment(m, b, "shared", &c, &err) == 0 &&
              leanpdf_marks_add_comment(m, a, "x", &again, &err) == 0 && again == c,
          "two highlights and their comment: %s", nz(err));
    CHECK(comment_in(m, c, LEANPDF_COLOR_YELLOW), "the comment is the first highlight's");
    leanpdf_marks *n = saved_store(m, 3, 3, "a save of two highlights with one comment");
    leanpdf_marks_release(m);
    if (!n) return;
    CHECK(count_all(n) == 3 && comment_in(n, c, LEANPDF_COLOR_YELLOW), "reopened as it was");
    CHECK(leanpdf_marks_delete(n, a, &err) == 0 && count_all(n) == 2 &&
              comment_in(n, c, LEANPDF_COLOR_GREEN),
          "the comment stays with the second highlight, in its colour");
    CHECK(leanpdf_marks_undo(n, &err) == 0 && comment_in(n, c, LEANPDF_COLOR_YELLOW) &&
              leanpdf_marks_redo(n, &err) == 0 && comment_in(n, c, LEANPDF_COLOR_GREEN),
          "undo and redo");
    m = saved_store(n, 2 + 1, 2, "a save without the first highlight");
    leanpdf_marks_release(n);
    if (!m) return;
    CHECK(count_all(m) == 2 && comment_in(m, c, LEANPDF_COLOR_GREEN), "reopened with the second one");
    CHECK(leanpdf_marks_delete(m, b, &err) == 0 && count_all(m) == 0, "the comment goes with the last one");
    leanpdf_marks_release(m);
}

static void full_page(void) {
    size_t len;
    uint8_t *pdf = foreign_pdf(4090, &len);
    char *err = NULL;
    leanpdf_marks *m = leanpdf_marks_create(pdf, len, &err);
    CHECK(m != NULL, "full page: %s", nz(err));
    free(pdf);
    if (!m) return;
    leanpdf_box q[8];
    for (int i = 0; i < 8; i++) q[i] = (leanpdf_box){100, 100 + 20 * i, 166, 110 + 20 * i};
    /* A note clicked near the corner is where its icon is (29.8d); then five highlights. */
    leanpdf_point corner = {608, 4};
    uint64_t note = 0, last = 0;
    CHECK(leanpdf_marks_add_note(m, 0, LEANPDF_COLOR_BLUE, "corner", LEANPDF_ANCHOR_POINT, &corner,
                                 NULL, 0, &note, &err) == 0, "a note at the corner: %s", nz(err));
    leanpdf_mark_list l = {0};
    CHECK(leanpdf_marks_list(m, 0, &l, &err) == 0, "list");
    const leanpdf_mark *mn = find(&l, note);
    leanpdf_box at = {598, 0, 612, 14};
    CHECK(mn && mn->has_point && mn->point.x == 598 && mn->point.y == 14 && same_box(mn->rect, at),
          "the note's point is its icon's corner");
    leanpdf_free_mark_list(&l);
    for (int i = 0; i < 5; i++)
        CHECK(leanpdf_marks_add_highlight(m, 0, LEANPDF_COLOR_YELLOW, &q[i], 1, &last, &err) == 0,
              "mark %d of six: %s", i + 2, nz(err));
    const char *why = "not added: page 1 would hold 4097 annotations, more than the 4096 a PDF reader "
                      "here looks at";
    leanpdf_marks_state before, after;
    leanpdf_marks_get_state(m, &before);
    leanpdf_point p[2] = {{300, 300}, {320, 320}};
    for (int k = 0; k < 5; k++) {
        const char *kinds[] = {"highlight", "note", "comment", "text box", "drawing"};
        int rc = k == 0 ? leanpdf_marks_add_highlight(m, 0, LEANPDF_COLOR_RED, &q[6], 1, NULL, &err)
               : k == 1 ? leanpdf_marks_add_note(m, 0, LEANPDF_COLOR_RED, "n", LEANPDF_ANCHOR_POINT, p,
                                                 NULL, 0, NULL, &err)
               : k == 2 ? leanpdf_marks_add_comment(m, last, "c", NULL, &err)
               : k == 3 ? leanpdf_marks_add_free_text(m, 0, "t", 300, 300, 12, 0, NULL, &err)
                        : leanpdf_marks_add_ink(m, 0, p, 2, 2, 100, 0, NULL, &err);
        CHECK(rc == -1 && err && strcmp(err, why) == 0, "the seventh, a %s: %d \"%s\"", kinds[k], rc,
              nz(err));
        free(err); err = NULL;
    }
    const char *xfdf = "<xfdf><annots><text page='0' rect='300,300,314,314'/></annots></xfdf>";
    leanpdf_xfdf_import im = {0};
    CHECK(leanpdf_marks_xfdf_import(m, (const uint8_t *)xfdf, strlen(xfdf), &im, &err) == -1 && err &&
              strncmp(err, "nothing imported: page 1 would hold 4097", 40) == 0,
          "the import: %s", nz(err));
    free(err); err = NULL;
    leanpdf_marks_get_state(m, &after);
    CHECK(before.mark_count == 6 && after.mark_count == 6 && before.undo_depth == after.undo_depth,
          "a refused mark changes nothing");
    leanpdf_marks *n = saved_store(m, 6, 6, "a save of the six");
    if (n) {
        CHECK(leanpdf_marks_add_highlight(n, 0, LEANPDF_COLOR_RED, &q[6], 1, NULL, &err) == -1,
              "the reopened page is as full");
        free(err); err = NULL;
        CHECK(leanpdf_marks_delete(n, last, &err) == 0 &&
                  leanpdf_marks_add_highlight(n, 0, LEANPDF_COLOR_RED, &q[6], 1, NULL, &err) == 0,
              "a deletion makes room: %s", nz(err));
        leanpdf_marks_release(saved_store(n, 2, 6, "a save after it"));
        leanpdf_marks_release(n);
    }
    leanpdf_marks_release(m);
    free(err);
}

/* Task 29.11a: a page that another program has filled over the cap after our save. An edit that needs no
   new annotation is made and saved; one that needs one is refused, and the note editor keeps the text. */
#define QUAD "/Rect [100 698 166 708] /QuadPoints [100 708 166 708 100 698 166 698] /C [1 1 0.596]"
static void over_full_page(void) {
    size_t len;
    char *err = NULL;
    const char *two[] = {"/Subtype /Highlight " QUAD " /NM (leanpdf-mark-1) /Contents (c) /Popup 6 0 R",
                         "/Subtype /Highlight " QUAD " /NM (leanpdf-mark-2)",
                         "/Subtype /Popup /Rect [100 698 166 708] /Parent 4 0 R "
                         "/NM (leanpdf-mark-1-popup-3)", NULL};
    uint8_t *pdf = annots_pdf(4100, two, &len);
    leanpdf_marks *m = leanpdf_marks_create(pdf, len, &err);
    free(pdf);
    CHECK(m != NULL && count_all(m) == 3 && comment_in(m, 3, LEANPDF_COLOR_YELLOW),
          "over the cap: two highlights and a comment: %s", nz(err));
    if (!m) return;
    CHECK(leanpdf_marks_delete(m, 1, &err) == 0, "the first highlight goes: %s", nz(err));
    leanpdf_marks *n = saved_store(m, 2 + 1, 2, "over the cap: the comment moves to the second highlight");
    CHECK(n && comment_in(n, 3, LEANPDF_COLOR_YELLOW), "over the cap: reopened with the comment");
    leanpdf_marks_release(n);
    leanpdf_marks_release(m);

    const char *older[] = {"/Subtype /Highlight " QUAD " /NM (leanpdf-mark-1) /Contents (c) /Popup 5 0 R",
                           "/Subtype /Popup /Rect [100 698 166 708] /Parent 4 0 R "
                           "/NM (leanpdf-mark-1-popup-3)",
                           "/Subtype /Text " QUAD " /NM (leanpdf-mark-2) /Contents (older)", NULL};
    pdf = annots_pdf(4100, older, &len);
    m = leanpdf_marks_create(pdf, len, &err);
    free(pdf);
    CHECK(m != NULL && comment_in(m, 3, LEANPDF_COLOR_YELLOW) && !comment_in(m, 2, LEANPDF_COLOR_YELLOW),
          "over the cap: the comment of the file, not the note after it: %s", nz(err));
    if (!m) return;
    leanpdf_marks_state before, after;
    leanpdf_marks_get_state(m, &before);
    CHECK(leanpdf_marks_set_text(m, 3, "", &err) == -1 && err &&
              strcmp(err, "not changed: page 1 would hold 4100 annotations, more than the 4096 a PDF "
                          "reader here looks at") == 0, "emptying the comment: %s", nz(err));
    free(err); err = NULL;
    leanpdf_note_step st = {0};
    CHECK(leanpdf_marks_note_event(m, LEANPDF_NOTE_EV_OPEN, 3, "", &st, &err) == 0, "open: %s", nz(err));
    leanpdf_free_note_step(&st);
    CHECK(leanpdf_marks_note_event(m, LEANPDF_NOTE_EV_EDIT_BUTTON, 0, "", &st, &err) == 0, "edit: %s", nz(err));
    leanpdf_free_note_step(&st);
    CHECK(leanpdf_marks_note_event(m, LEANPDF_NOTE_EV_SAVE_BUTTON, 0, "", &st, &err) == -1 && err &&
              strncmp(err, "not changed: page 1 would hold 4100", 35) == 0, "refused: %s", nz(err));
    free(err); err = NULL;
    leanpdf_marks_get_state(m, &after);
    CHECK(before.mark_count == after.mark_count && before.undo_depth == after.undo_depth && !after.dirty,
          "a refused change changes nothing");
    /* The editor is still in edit mode: another text is saved. */
    CHECK(leanpdf_marks_note_event(m, LEANPDF_NOTE_EV_SAVE_BUTTON, 0, "new", &st, &err) == 0 &&
              st.count == 2 && st.effects[0].effect == LEANPDF_NOTE_FX_SAVE &&
              st.mode == LEANPDF_NOTE_MODE_VIEW, "still editing: %s", nz(err));
    leanpdf_free_note_step(&st);
    CHECK(leanpdf_marks_set_text(m, 3, "new", &err) == 0, "the comment's text changes: %s", nz(err));
    /* The highlight, its comment, and the older note, whose box is not that of an icon. */
    n = saved_store(m, 2 + 1, 3, "over the cap: a changed comment");
    CHECK(n && comment_in(n, 3, LEANPDF_COLOR_YELLOW), "over the cap: it is still the comment");
    leanpdf_marks_release(n);
    leanpdf_marks_release(m);
}
#undef QUAD

static void async_saves(const uint8_t *plain, size_t plen, const uint8_t *aes, size_t alen,
                        const char *dir, const char *worker) {
    char path[4096], link[4096], deaf[4096];
    snprintf(path, sizeof path, "%s/opened.pdf", dir);
    sq = dispatch_queue_create("org.leanpdf.marks-test", DISPATCH_QUEUE_SERIAL);
    saved s;

    /* A save that succeeds; it saves the store as it was when it was asked for. */
    write_all(path, plain, plen);
    leanpdf_marks *m = marked(path, NULL);
    memset(&s, 0, sizeof s);
    s.done = dispatch_semaphore_create(0);
    leanpdf_request_id id = leanpdf_marks_save_build_async(m, NULL, 0, fixed_date, 0, sq, on_save, &s);
    leanpdf_box b2 = {170, 698, 202, 708};
    CHECK(id > 0 && leanpdf_marks_add_highlight(m, 0, LEANPDF_COLOR_RED, &b2, 1, NULL, NULL) == 0,
          "an edit while the save is built");
    leanpdf_marks_release(m); /* the save keeps the store */
    CHECK(dispatch_semaphore_wait(s.done, dispatch_time(DISPATCH_TIME_NOW, 60000000000L)) == 0 &&
              s.status == LEANPDF_STATUS_OK && s.code == LEANPDF_SAVE_OK && s.calls == 1 && s.id == id &&
              s.r.marks_written == 1 && s.r.marks_total == 1,
          "async save: %d %s, %zu marks", s.code, s.error, s.r.marks_total);
    write_if_saved(path, &s, plain, plen, "async save");
    leanpdf_free_save_result(&s.r);
    CHECK(leanpdf_marks_save_build_async(NULL, NULL, 0, NULL, 0, sq, on_save, &s) == 0, "NULL store -> 0");

    /* Encrypted: with a seed the in-process bytes, without one refused. */
    uint8_t seed[64];
    for (int i = 0; i < 64; i++) seed[i] = (uint8_t)(i * 7 + 3);
    write_all(path, aes, alen);
    m = marked(path, NULL);
    save_async(m, NULL, 0, &s);
    CHECK(s.status == LEANPDF_STATUS_ERROR && s.code == LEANPDF_SAVE_ERR_NEED_SEED,
          "async encrypted save without a seed: %d %s", s.code, s.error);
    write_if_saved(path, &s, aes, alen, "encrypted, no seed");
    save_async(m, seed, sizeof seed, &s);
    CHECK(s.status == LEANPDF_STATUS_OK, "async encrypted save: %d %s", s.code, s.error);
    same_as_in_process(m, seed, sizeof seed, &s.r, "async AES save");
    write_if_saved(path, &s, aes, alen, "async encrypted save");
    leanpdf_free_save_result(&s.r);
    leanpdf_marks_release(m);

    /* Stalled in the build or in the check: an error at the deadline, the file and the store as they
       were. The same store then saves nothing half-done: it is still dirty. */
    const char *kinds[] = {"saveBuild", "strictCheck"};
    const char *texts[] = {"the document took too long (no answer within 1 s; its worker was stopped)",
                           "checking the saved file took too long"};
    write_all(path, plain, plen);
    for (int k = 0; k < 2; k++) {
        leanpdf_open_options o = {.deadline_ms = 1000, .test_stall_ms = 8000, .test_stall_on = kinds[k]};
        m = marked(path, &o);
        double dt = save_async(m, NULL, 0, &s);
        CHECK(s.status == LEANPDF_STATUS_ERROR && s.code == LEANPDF_SAVE_ERR_BUILD &&
                  strcmp(s.error, texts[k]) == 0,
              "save stalled in %s: %d \"%s\"", kinds[k], s.code, s.error);
        /* The deadline is counted on a clock of whole milliseconds, so it can pass up to 1 ms early on
           this one, which has nanoseconds (failed once at just under 1000). */
        CHECK(dt > 1000 - 1 && dt < 6000, "the save stalled in %s ended at the deadline (%.0f ms)", kinds[k], dt);
        printf("stalled save (%s): %.0f ms: \"%s\"\n", kinds[k], dt, s.error);
        write_if_saved(path, &s, plain, plen, kinds[k]);
        leanpdf_marks_state st;
        leanpdf_marks_get_state(m, &st);
        CHECK(st.dirty && st.mark_count == 1, "the store is unchanged after the stalled save");
        leanpdf_marks_release(m);
    }

    /* The checker never reads the file it is sent: the write is under the deadline too. The worker
       path is a link that changes after the document's own worker has started. */
    snprintf(link, sizeof link, "%s/worker-link", dir);
    snprintf(deaf, sizeof deaf, "%s/worker-deaf", dir);
    write_all(deaf, (const uint8_t *)"#!/bin/sh\nexec sleep 30\n", 24);
    unlink(link);
    CHECK(chmod(deaf, 0700) == 0 && symlink(worker, link) == 0, "the worker link");
    leanpdf_open_options via = {.worker_path = link, .deadline_ms = 1000};
    m = marked(path, &via);
    size_t big = 1 << 20; /* more than a pipe holds */
    char *text = malloc(big + 1);
    memset(text, 'x', big);
    text[big] = 0;
    leanpdf_point at = {300, 400};
    CHECK(leanpdf_marks_add_note(m, 0, LEANPDF_COLOR_BLUE, text, LEANPDF_ANCHOR_POINT, &at, NULL, 0, NULL,
                                 NULL) == 0, "a long note");
    free(text);
    unlink(link);
    CHECK(symlink(deaf, link) == 0, "the link to the worker that does not read");
    double dt = save_async(m, NULL, 0, &s);
    CHECK(s.status == LEANPDF_STATUS_ERROR && strcmp(s.error, texts[1]) == 0 && dt < 8000,
          "a checker that does not read: %.0f ms \"%s\"", dt, s.error);
    printf("checker that does not read: %.0f ms: \"%s\"\n", dt, s.error);
    write_if_saved(path, &s, plain, plen, "checker that does not read");
    leanpdf_marks_release(m);
    unlink(link);
    unlink(deaf);

    /* Refused: a certified document. */
    char cert[4096];
    size_t clen = certified_pdf(cert, sizeof cert);
    write_all(path, (const uint8_t *)cert, clen);
    m = marked(path, NULL);
    save_async(m, NULL, 0, &s);
    CHECK(s.status == LEANPDF_STATUS_ERROR && s.code == LEANPDF_SAVE_ERR_CERTIFIED &&
              strstr(s.error, "certified") && strstr(s.error, "XFDF"),
          "a certified document is refused: %d %s", s.code, s.error);
    printf("refused save: \"%s\"\n", s.error);
    write_if_saved(path, &s, (const uint8_t *)cert, clen, "refused save");
    leanpdf_marks_release(m);
    unlink(path);

    /* A stalled preview is an error at the deadline. */
    char *err = NULL;
    leanpdf_marks *n = leanpdf_marks_create(plain, plen, &err);
    leanpdf_box b = {100, 698, 166, 708};
    leanpdf_save_result r = {0};
    CHECK(n && leanpdf_marks_add_highlight(n, 0, LEANPDF_COLOR_YELLOW, &b, 1, NULL, &err) == 0 &&
              leanpdf_marks_save_build(n, NULL, 0, fixed_date, 0, &r, &err) == LEANPDF_SAVE_OK,
          "a file with a saved mark: %s", nz(err));
    leanpdf_marks_release(n);
    leanpdf_open_options o = {.deadline_ms = 1000, .test_stall_ms = 8000, .test_stall_on = "preview"};
    leanpdf_document *d = leanpdf_doc_open_bytes(r.bytes, r.size, &o, &err);
    n = d ? leanpdf_marks_create_doc(d, &err) : NULL;
    leanpdf_doc_release(d);
    CHECK(n && leanpdf_marks_recolor(n, 1, LEANPDF_COLOR_RED, &err) == 0, "recolour: %s", nz(err));
    leanpdf_marks_bytes pv;
    CHECK(n && leanpdf_marks_preview(n, NULL, &pv, &err) == -1 && err && strcmp(err, texts[0]) == 0 &&
              pv.size == 0,
          "a stalled preview: \"%s\"", nz(err));
    free(err);
    leanpdf_marks_release(n);
    leanpdf_free_save_result(&r);
    CHECK(leanpdf_marks_create_doc(NULL, NULL) == NULL, "a store without a document");
}

int main(int argc, char **argv) {
    if (argc != 6) {
        fprintf(stderr, "usage: %s PLAIN.pdf AES.pdf RC4.pdf OUTDIR WORKER\n", argv[0]);
        return 2;
    }
    char path[4096];
    CHECK(leanpdf_set_worker_path(argv[5]) == 0, "worker path");
    CHECK(leanpdf_marks_init() == 0, "init");
    CHECK(leanpdf_marks_init() == 0, "init is idempotent");

    size_t plen;
    uint8_t *plain = read_all(argv[1], &plen);
    char *err = NULL;

    end_of_text_notes(plain, plen);

    /* --- create, add a highlight + a note + a comment ---------------------------------- */
    leanpdf_marks *m = leanpdf_marks_create(plain, plen, &err);
    CHECK(m != NULL, "create: %s", nz(err));
    if (!m) return 1;
    leanpdf_marks_state st;
    leanpdf_marks_get_state(m, &st);
    CHECK(st.page_count >= 1 && st.mark_count == 0 && !st.dirty && !st.can_undo,
          "fresh state: pages %zu marks %zu", st.page_count, st.mark_count);
    CHECK(leanpdf_marks_undo(m, &err) == -1 && err && strstr(err, "nothing to undo"),
          "undo on a fresh store: %s", nz(err));
    free(err); err = NULL;

    leanpdf_box q = {100, 698, 166, 708};
    uint64_t hl = 0, note = 0, comment = 0;
    CHECK(leanpdf_marks_add_highlight(m, 0, LEANPDF_COLOR_GREEN, &q, 1, &hl, &err) == 0 && hl > 0,
          "add highlight: %s", nz(err));
    CHECK(leanpdf_marks_add_highlight(m, 0, LEANPDF_COLOR_GREEN, NULL, 0, NULL, &err) == -1,
          "a highlight without quads is refused");
    free(err); err = NULL;
    CHECK(leanpdf_marks_add_highlight(m, 99999, LEANPDF_COLOR_GREEN, &q, 1, NULL, &err) == -1,
          "a page beyond the document is refused");
    free(err); err = NULL;
    CHECK(leanpdf_marks_add_highlight(m, 0, 7, &q, 1, NULL, &err) == -1,
          "a colour outside the palette is refused");
    free(err); err = NULL;

    /* note anchoring (Marks.noteAnchor) */
    leanpdf_point inside = {120, 700}, outside = {300, 400};
    CHECK(leanpdf_marks_note_anchor(&q, 1, &inside) == LEANPDF_ANCHOR_QUADS, "click in selection");
    CHECK(leanpdf_marks_note_anchor(&q, 1, &outside) == LEANPDF_ANCHOR_POINT, "click elsewhere");
    CHECK(leanpdf_marks_note_anchor(&q, 1, NULL) == LEANPDF_ANCHOR_QUADS, "menu with selection");
    CHECK(leanpdf_marks_note_anchor(NULL, 0, NULL) == LEANPDF_ANCHOR_NONE, "nothing");
    int anc = leanpdf_marks_note_anchor(NULL, 0, &outside);
    CHECK(anc == LEANPDF_ANCHOR_POINT, "click without selection");
    CHECK(leanpdf_marks_add_note(m, 0, LEANPDF_COLOR_YELLOW, "hello \xc3\xa9", anc, &outside,
                                 NULL, 0, &note, &err) == 0 && note > hl,
          "add note: %s", nz(err));
    CHECK(leanpdf_marks_add_comment(m, hl, "a comment", &comment, &err) == 0 && comment > note,
          "add comment: %s", nz(err));
    uint64_t again = 0;
    CHECK(leanpdf_marks_add_comment(m, hl, "ignored", &again, &err) == 0 && again == comment,
          "the existing comment is returned");
    CHECK(leanpdf_marks_add_comment(m, note, "x", NULL, &err) == -1, "a note has no comment");
    free(err); err = NULL;

    leanpdf_mark_list l;
    CHECK(leanpdf_marks_list(m, 0, &l, &err) == 0 && l.count == 3, "list page 0: %zu", l.count);
    const leanpdf_mark *mh = find(&l, hl), *mn = find(&l, note), *mc = find(&l, comment);
    CHECK(mh && mh->kind == LEANPDF_MARK_HIGHLIGHT && mh->quad_count == 1 &&
              mh->quads[0].llx == 100 && mh->quads[0].ury == 708 &&
              mh->color == LEANPDF_COLOR_GREEN && mh->r == 0x53 && mh->g == 0xFF &&
              mh->state == LEANPDF_MARK_NEW && mh->has_rect,
          "highlight listed");
    CHECK(mn && mn->kind == LEANPDF_MARK_NOTE && mn->has_point && mn->point.x == 300 &&
              strcmp(mn->text, "hello \xc3\xa9") == 0 && mn->text_len == 8 && !mn->is_comment &&
              mn->has_rect && mn->rect.urx - mn->rect.llx == 14,
          "note listed");
    CHECK(mc && mc->is_comment && mc->quad_count == 1 && mc->color == LEANPDF_COLOR_GREEN,
          "comment listed");
    leanpdf_free_mark_list(&l);
    CHECK(leanpdf_marks_hit_at(m, 0, 120, 700) == hl, "hit test on the highlight's quads");
    CHECK(leanpdf_marks_hit_at(m, 0, 10, 10) == 0, "hit test on nothing");
    CHECK(leanpdf_marks_note_close(m, note, LEANPDF_NOTE_CANCEL, "") == LEANPDF_NOTE_KEEP &&
          leanpdf_marks_note_close(m, note, LEANPDF_NOTE_AWAY, "edited") == LEANPDF_NOTE_KEEP,
          "note with text keeps it");

    /* --- undo / redo --------------------------------------------------------------------- */
    leanpdf_marks_get_state(m, &st);
    CHECK(st.can_undo && !st.can_redo && st.undo_depth == 3 && st.dirty && st.pending == 3,
          "state after 3 adds: undo %zu pending %zu", st.undo_depth, st.pending);
    CHECK(leanpdf_marks_undo(m, &err) == 0, "undo: %s", nz(err));
    CHECK(count_all(m) == 2, "undo removed the comment");
    CHECK(leanpdf_marks_redo(m, &err) == 0, "redo: %s", nz(err));
    CHECK(count_all(m) == 3, "redo restored it");
    leanpdf_marks_get_state(m, &st);
    CHECK(!st.can_redo && st.can_undo, "redo list empty again");

    /* --- free text, ink, slider merge, delete ------------------------------------------ */
    uint64_t ft = 0, ink = 0;
    CHECK(leanpdf_marks_add_free_text(m, 0, "boxed", 200, 600, 12, 0xFF0000, &ft, &err) == 0,
          "free text: %s", nz(err));
    CHECK(leanpdf_marks_add_free_text(m, 0, "x", 200, 600, 2, 0, NULL, &err) == -1,
          "font size 2 refused");
    free(err); err = NULL;
    leanpdf_point stroke[3] = {{50, 50}, {60, 55}, {70, 52}};
    CHECK(leanpdf_marks_add_ink(m, 0, stroke, 3, 2, 80, 0x0000FF, &ink, &err) == 0,
          "ink: %s", nz(err));
    /* Which stroke joins the drawing (task 28.2): only one with equal settings, same page. */
    CHECK(leanpdf_marks_ink_joins(m, ink, 0, 2, 80, 0x0000FF) == 1, "equal settings join");
    CHECK(leanpdf_marks_add_stroke(m, ink, stroke, 2, &err) == 0, "stroke: %s", nz(err));
    CHECK(leanpdf_marks_ink_joins(m, ink, 0, 2, 80, 0x0000FF) == 1, "a third stroke joins too");
    CHECK(leanpdf_marks_ink_joins(m, ink, 0, 3, 80, 0x0000FF) == 0, "another thickness: new mark");
    CHECK(leanpdf_marks_ink_joins(m, ink, 0, 2, 81, 0x0000FF) == 0, "another opacity: new mark");
    CHECK(leanpdf_marks_ink_joins(m, ink, 0, 2, 80, 0x0001FF) == 0, "another colour: new mark");
    CHECK(leanpdf_marks_ink_joins(m, ink, 1, 2, 80, 0x0000FF) == 0, "another page: new mark");
    CHECK(leanpdf_marks_ink_joins(m, ft, 0, 12, 100, 0xFF0000) == 0, "free text is not joined");
    CHECK(leanpdf_marks_ink_joins(m, 0, 0, 2, 80, 0x0000FF) == 0 &&
              leanpdf_marks_ink_joins(m, 424242, 0, 2, 80, 0x0000FF) == 0,
          "no mark, unknown mark: new mark");
    leanpdf_marks_get_state(m, &st);
    size_t depth = st.undo_depth;
    CHECK(leanpdf_marks_set_size(m, ink, 3, 1, &err) == 0 && leanpdf_marks_set_size(m, ink, 4, 1, &err) == 0,
          "slider steps: %s", nz(err));
    leanpdf_marks_seal(m);
    leanpdf_marks_get_state(m, &st);
    CHECK(st.undo_depth == depth + 1, "one slider drag is one undo step (%zu -> %zu)", depth,
          st.undo_depth);
    /* A group (task 11.6a, Paste): a highlight, its comment and a two-stroke drawing made
       through the usual calls are one undo step; redo brings all back; an empty group adds
       no step; undo closes an open group. */
    {
        size_t before = count_all(m), d0;
        leanpdf_marks_get_state(m, &st);
        d0 = st.undo_depth;
        leanpdf_box gq[1] = {{300, 300, 360, 312}};
        uint64_t gh = 0, gn = 0, gi = 0;
        leanpdf_marks_begin_group(m);
        leanpdf_marks_begin_group(m); /* ignored: the group is open */
        CHECK(leanpdf_marks_add_highlight(m, 0, LEANPDF_COLOR_BLUE, gq, 1, &gh, &err) == 0 &&
                  leanpdf_marks_add_note(m, 0, LEANPDF_COLOR_PINK, "travels", LEANPDF_ANCHOR_QUADS,
                                         NULL, gq, 1, &gn, &err) == 0 &&
                  leanpdf_marks_add_ink(m, 0, stroke, 3, 2, 80, 0x00FF00, &gi, &err) == 0 &&
                  leanpdf_marks_add_stroke(m, gi, stroke, 2, &err) == 0,
              "group edits: %s", nz(err));
        leanpdf_marks_end_group(m);
        leanpdf_marks_get_state(m, &st);
        CHECK(st.undo_depth == d0 + 1 && count_all(m) == before + 3,
              "a group is one undo step (%zu -> %zu, %zu marks)", d0, st.undo_depth, count_all(m));
        CHECK(leanpdf_marks_list(m, 0, &l, &err) == 0, "list");
        const leanpdf_mark *gc = find(&l, gn);
        CHECK(gc && gc->is_comment && gc->color == LEANPDF_COLOR_PINK, "the grouped note is the comment");
        leanpdf_free_mark_list(&l);
        CHECK(leanpdf_marks_undo(m, &err) == 0 && count_all(m) == before, "undo takes the group back");
        CHECK(leanpdf_marks_redo(m, &err) == 0 && count_all(m) == before + 3, "redo brings it back");
        CHECK(leanpdf_marks_undo(m, &err) == 0 && count_all(m) == before, "undo again");
        leanpdf_marks_get_state(m, &st);
        d0 = st.undo_depth;
        leanpdf_marks_begin_group(m);
        leanpdf_marks_end_group(m);
        leanpdf_marks_end_group(m); /* no group: nothing */
        leanpdf_marks_get_state(m, &st);
        CHECK(st.undo_depth == d0 && st.can_redo, "an empty group adds no step and keeps redo");
        leanpdf_marks_begin_group(m);
        CHECK(leanpdf_marks_add_highlight(m, 0, LEANPDF_COLOR_RED, gq, 1, &gh, &err) == 0, "hl");
        CHECK(leanpdf_marks_undo(m, &err) == 0 && count_all(m) == before, "undo inside a group");
        leanpdf_marks_end_group(m); /* closed by the undo: nothing */
        leanpdf_marks_get_state(m, &st);
        CHECK(st.undo_depth == d0 && count_all(m) == before, "undo closed the group (%zu)",
              st.undo_depth);
    }
    CHECK(leanpdf_marks_translate(m, ft, 1.5, -2.25, 0, &err) == 0, "move: %s", nz(err));
    CHECK(leanpdf_marks_list(m, 0, &l, &err) == 0, "list");
    const leanpdf_mark *mi = find(&l, ink), *mf = find(&l, ft);
    CHECK(mi && mi->kind == LEANPDF_MARK_INK && mi->stroke_count == 2 && mi->point_count == 5 &&
              mi->size == 4 && mi->opacity == 80 && mi->b == 255,
          "ink listed");
    CHECK(mf && mf->kind == LEANPDF_MARK_FREETEXT && mf->point.x == 201.5 && mf->point.y == 597.75 &&
              mf->r == 255 && mf->size == 12,
          "free text listed");
    leanpdf_free_mark_list(&l);
    CHECK(leanpdf_marks_delete(m, ink, &err) == 0 && leanpdf_marks_delete(m, ft, &err) == 0,
          "delete editors: %s", nz(err));
    CHECK(leanpdf_marks_ink_joins(m, ink, 0, 4, 80, 0x0000FF) == 0, "a deleted drawing is not joined");
    CHECK(leanpdf_marks_delete(m, 424242, &err) == -1, "delete of a missing id refused");
    free(err); err = NULL;
    CHECK(count_all(m) == 3, "back to three marks");

    /* --- save --------------------------------------------------------------------------- */
    leanpdf_save_result sr;
    CHECK(leanpdf_marks_save_build(m, NULL, 0, fixed_date, 10, &sr, &err) ==
              LEANPDF_SAVE_ERR_OUTPUT_LIMIT,
          "a ceiling below the estimate is refused");
    free(err); err = NULL;
    CHECK(leanpdf_marks_output_estimate(m) > plen, "estimate covers the original");
    int rc = leanpdf_marks_save_build(m, NULL, 0, fixed_date, 0, &sr, &err);
    CHECK(rc == LEANPDF_SAVE_OK, "save: %d %s", rc, nz(err));
    CHECK(sr.size > plen && memcmp(sr.bytes, plain, plen) == 0 && sr.appended == sr.size - plen,
          "the original bytes are a prefix (C7)");
    CHECK(sr.marks_written == 3 && sr.marks_total == 3 && sr.flags == 0 && sr.note_count == 0,
          "save counts: written %zu total %zu flags %u", sr.marks_written, sr.marks_total,
          sr.flags);
    same_as_in_process(m, NULL, 0, &sr, "save of new marks");
    snprintf(path, sizeof path, "%s/saved.pdf", argv[4]);
    write_all(path, sr.bytes, sr.size);

    /* disk state and route (the overwrite decision) */
    CHECK(leanpdf_marks_disk_state(m, plain, plen) == LEANPDF_DISK_SAME, "disk same");
    CHECK(leanpdf_marks_disk_state(m, sr.bytes, sr.size) == LEANPDF_DISK_CHANGED, "disk changed");
    CHECK(leanpdf_marks_disk_state(m, NULL, 0) == LEANPDF_DISK_MISSING, "disk missing");
    CHECK(leanpdf_marks_save_route(1, 0, 0, 0) == LEANPDF_ROUTE_OVERWRITE_ASK, "route ask");
    CHECK(leanpdf_marks_save_route(1, 0, 0, 1) == LEANPDF_ROUTE_OVERWRITE, "route confirmed");
    CHECK(leanpdf_marks_save_route(0, 0, 0, 0) == LEANPDF_ROUTE_NOTHING, "route nothing");
    char *s = leanpdf_marks_overwrite_question(m, "t.pdf");
    CHECK(s && strstr(s, "Save 3 new or changed mark(s) into t.pdf?"), "overwrite question: %s", nz(s));
    free(s);
    s = leanpdf_marks_write_problem("t.pdf", 1, 1);
    CHECK(s == NULL, "writable");
    s = leanpdf_marks_write_problem("t.pdf", 0, 1);
    CHECK(s && strstr(s, "read-only"), "read-only: %s", nz(s));
    free(s);
    s = leanpdf_marks_default_target("/tmp/x/paper.pdf");
    CHECK(s && strcmp(s, "/tmp/x/paper-annotated.pdf") == 0, "default target: %s", nz(s));
    free(s);

    /* --- re-create from the saved bytes: the marks are listed as saved ------------------- */
    leanpdf_marks *m2 = leanpdf_marks_create(sr.bytes, sr.size, &err);
    CHECK(m2 != NULL, "create from saved bytes: %s", nz(err));
    if (m2) {
        CHECK(leanpdf_marks_list_all(m2, &l, &err) == 0 && l.count == 3, "three saved marks");
        int all_saved = 1;
        for (size_t i = 0; i < l.count; i++) all_saved &= l.marks[i].state == LEANPDF_MARK_SAVED;
        CHECK(all_saved, "all listed as saved");
        mh = find(&l, hl); mn = find(&l, note); mc = find(&l, comment);
        CHECK(mh && mn && mc && mc->is_comment && strcmp(mc->text, "a comment") == 0 &&
                  strcmp(mn->text, "hello \xc3\xa9") == 0,
              "ids and texts survive the save");
        leanpdf_free_mark_list(&l);
        leanpdf_marks_get_state(m2, &st);
        CHECK(!st.dirty && !st.can_undo, "a fresh store of the saved file is clean");
        /* edit a saved mark: listed as changed */
        CHECK(leanpdf_marks_recolor(m2, hl, LEANPDF_COLOR_RED, &err) == 0, "recolour saved");
        CHECK(leanpdf_marks_list(m2, 0, &l, &err) == 0, "list");
        mh = find(&l, hl);
        CHECK(mh && mh->state == LEANPDF_MARK_SAVED_CHANGED, "recoloured saved mark is changed");
        leanpdf_free_mark_list(&l);
        /* task 11.3e2: the preview shows the recoloured saved highlight */
        leanpdf_marks_bytes pv;
        CHECK(leanpdf_marks_preview(m2, fixed_date, &pv, &err) == 0 && pv.size > sr.size &&
                  memcmp(pv.data, sr.bytes, sr.size) == 0,
              "preview of a recoloured saved mark: %zu bytes %s", pv.size, nz(err));
        leanpdf_marks *mp = pv.size ? leanpdf_marks_create(pv.data, pv.size, &err) : NULL;
        CHECK(mp != NULL, "the preview opens: %s", nz(err));
        if (mp) {
            CHECK(leanpdf_marks_list(mp, 0, &l, &err) == 0, "list preview");
            mh = find(&l, hl);
            CHECK(mh && mh->color == LEANPDF_COLOR_RED && mh->state == LEANPDF_MARK_SAVED,
                  "the preview holds the highlight in red");
            leanpdf_free_mark_list(&l);
            leanpdf_marks_release(mp);
        }
        leanpdf_free_marks_bytes(&pv);
        CHECK(leanpdf_marks_undo(m2, &err) == 0, "undo recolour");
        leanpdf_marks_get_state(m2, &st);
        CHECK(!st.dirty, "undo back to the file's state is clean");
        CHECK(leanpdf_marks_preview(m2, NULL, &pv, &err) == 0 && pv.size == 0 && pv.data == NULL,
              "no preview without changed or deleted saved marks");
        /* delete a saved highlight (its comment goes too): the retention note */
        CHECK(leanpdf_marks_delete(m2, hl, &err) == 0, "delete saved highlight");
        CHECK(count_all(m2) == 1, "highlight and its comment deleted");
        CHECK(leanpdf_marks_preview(m2, NULL, &pv, &err) == 0 && pv.size > 0, "preview after delete");
        mp = pv.size ? leanpdf_marks_create(pv.data, pv.size, &err) : NULL;
        CHECK(mp && count_all(mp) == 1, "the preview no longer holds the deleted marks");
        leanpdf_marks_release(mp);
        leanpdf_free_marks_bytes(&pv);
        leanpdf_save_result sr2;
        rc = leanpdf_marks_save_build(m2, NULL, 0, fixed_date, 0, &sr2, &err);
        CHECK(rc == LEANPDF_SAVE_OK, "save after delete: %d %s", rc, nz(err));
        same_as_in_process(m2, NULL, 0, &sr2, "save of deleted marks");
        CHECK((sr2.flags & LEANPDF_SAVE_NOTE_RETENTION) && sr2.deleted_saved == 2 &&
                  sr2.note_count == 1 && strstr(sr2.notes[0], "earlier revision"),
              "retention note: flags %u deleted %zu", sr2.flags, sr2.deleted_saved);
        CHECK(sr2.size > sr.size && memcmp(sr2.bytes, sr.bytes, sr.size) == 0,
              "second update appends again");
        s = leanpdf_marks_saved_status("/d/t.pdf", &sr2);
        CHECK(s && strstr(s, "saved 2 new, changed or deleted mark(s) as an incremental update") &&
                  strstr(s, "to /d/t.pdf; 1 marks in the file, the original bytes unchanged at its start; note: the 2 deleted mark(s)"),
              "saved status with the retention note: %s", nz(s));
        free(s);
        leanpdf_marks *m3 = leanpdf_marks_create(sr2.bytes, sr2.size, &err);
        CHECK(m3 && count_all(m3) == 1, "deleted marks are gone after reopening");
        leanpdf_marks_release(m3);
        leanpdf_free_save_result(&sr2);
        leanpdf_marks_release(m2);
    }
    free(err); err = NULL;
    leanpdf_free_save_result(&sr);

    /* --- XFDF round trip ----------------------------------------------------------------- */
    leanpdf_marks_bytes x;
    CHECK(leanpdf_marks_xfdf_export(m, "paper.pdf", fixed_date, 10, &x, &err) == -1,
          "export ceiling refused");
    free(err); err = NULL;
    CHECK(leanpdf_marks_xfdf_export(m, "paper.pdf", fixed_date, 0, &x, &err) == 0,
          "export: %s", nz(err));
    CHECK(x.size > 0 && bytes_contain(x.data, x.size, "<highlight"), "export has a highlight");
    snprintf(path, sizeof path, "%s/export.xfdf", argv[4]);
    write_all(path, x.data, x.size);
    leanpdf_marks *mx = leanpdf_marks_create(plain, plen, &err);
    CHECK(mx != NULL, "create for import");
    if (mx) {
        leanpdf_xfdf_import ir;
        CHECK(leanpdf_marks_xfdf_import(mx, x.data, x.size, &ir, &err) == 0, "import: %s", nz(err));
        CHECK(ir.added == 3 && ir.already_present == 0 && ir.skipped == 0, "imported %zu", ir.added);
        leanpdf_free_xfdf_import(&ir);
        CHECK(leanpdf_marks_list_all(mx, &l, &err) == 0 && l.count == 3, "three imported marks");
        mh = find(&l, hl); mc = find(&l, comment);
        CHECK(mh && mc && mc->is_comment && mh->state == LEANPDF_MARK_NEW, "ids kept, unsaved");
        leanpdf_free_mark_list(&l);
        CHECK(leanpdf_marks_xfdf_import(mx, x.data, x.size, &ir, &err) == 0 && ir.added == 0 &&
                  ir.already_present == 3,
              "re-import is idempotent");
        leanpdf_free_xfdf_import(&ir);
        leanpdf_marks_get_state(mx, &st);
        CHECK(st.undo_depth == 1, "an import is one undo step");
        /* malformed and hostile XFDF: an error, never a crash, the store unchanged */
        const char *bad[] = {
            "<xfdf><annots><highlight page=\"0\"",
            ("<?xml version=\"1.0\"?><!DOCTYPE x [<!ENTITY a \"aaaa\"><!ENTITY b \"&a;&a;&a;\">]>"
             "<xfdf>&b;</xfdf>"),
            "<notxfdf/>",
            "\xff\xfe<x/>",
            "",
        };
        for (size_t i = 0; i < sizeof bad / sizeof bad[0]; i++) {
            char *e = NULL;
            int r2 = leanpdf_marks_xfdf_import(mx, (const uint8_t *)bad[i], strlen(bad[i]), &ir, &e);
            CHECK(r2 == -1 && e != NULL, "malformed XFDF %zu refused (%s)", i, nz(e));
            free(e);
        }
        CHECK(count_all(mx) == 3, "store unchanged by refused imports");
        /* a skipped annotation is reported */
        const char *skip = "<xfdf xmlns=\"http://ns.adobe.com/xfdf/\"><annots>"
                           "<underline page=\"0\" coords=\"0,0,1,1,0,0,1,1\"/></annots></xfdf>";
        CHECK(leanpdf_marks_xfdf_import(mx, (const uint8_t *)skip, strlen(skip), &ir, &err) == 0 &&
                  ir.skipped == 1 && ir.skip_count == 1 && strcmp(ir.skip_elements[0], "underline") == 0,
              "skip reported");
        leanpdf_free_xfdf_import(&ir);
        leanpdf_marks_release(mx);
    }
    leanpdf_free_marks_bytes(&x);

    /* --- encrypted documents: IV seed required; RC4 note -------------------------------- */
    size_t alen, rlen;
    uint8_t *aes = read_all(argv[2], &alen);
    leanpdf_marks *me = leanpdf_marks_create(aes, alen, &err);
    CHECK(me != NULL, "create encrypted: %s", nz(err));
    if (me) {
        leanpdf_marks_get_state(me, &st);
        CHECK(st.encrypted, "encrypted flag");
        CHECK(leanpdf_marks_add_highlight(me, 0, LEANPDF_COLOR_BLUE, &q, 1, NULL, &err) == 0, "hl");
        rc = leanpdf_marks_save_build(me, NULL, 0, fixed_date, 0, &sr, &err);
        CHECK(rc == LEANPDF_SAVE_ERR_NEED_SEED && err, "encrypted without seed refused: %d", rc);
        free(err); err = NULL;
        uint8_t seed[64];
        for (int i = 0; i < 64; i++) seed[i] = (uint8_t)(i * 37 + 11);
        rc = leanpdf_marks_save_build(me, seed, 32, fixed_date, 0, &sr, &err);
        CHECK(rc == LEANPDF_SAVE_ERR_NEED_SEED, "32 bytes are not enough: %d", rc);
        free(err); err = NULL;
        rc = leanpdf_marks_save_build(me, seed, 64, fixed_date, 0, &sr, &err);
        CHECK(rc == LEANPDF_SAVE_OK && memcmp(sr.bytes, aes, alen) == 0, "AES save: %d %s", rc, nz(err));
        CHECK(sr.flags == 0, "AES: no note (flags %u)", sr.flags);
        same_as_in_process(me, seed, 64, &sr, "AES save");
        leanpdf_marks *me2 = rc == 0 ? leanpdf_marks_create(sr.bytes, sr.size, &err) : NULL;
        CHECK(me2 && count_all(me2) == 1, "AES saved mark reads back");
        leanpdf_marks_release(me2);
        leanpdf_free_save_result(&sr);
        leanpdf_marks_release(me);
    }
    free(err); err = NULL;
    uint8_t *rc4 = read_all(argv[3], &rlen);
    leanpdf_marks *mr = leanpdf_marks_create(rc4, rlen, &err);
    CHECK(mr != NULL, "create RC4: %s", nz(err));
    if (mr) {
        uint8_t seed[64] = {1};
        CHECK(leanpdf_marks_add_highlight(mr, 0, LEANPDF_COLOR_PINK, &q, 1, NULL, &err) == 0, "hl");
        rc = leanpdf_marks_save_build(mr, seed, 64, fixed_date, 0, &sr, &err);
        CHECK(rc == LEANPDF_SAVE_OK && (sr.flags & LEANPDF_SAVE_NOTE_RC4) && sr.note_count == 1 &&
                  strstr(sr.notes[0], "RC4"),
              "RC4 written with a note: %d flags %u %s", rc, sr.flags, nz(err));
        same_as_in_process(mr, seed, 64, &sr, "RC4 save");
        leanpdf_free_save_result(&sr);
        leanpdf_marks_release(mr);
    }
    free(err); err = NULL;

    /* --- tools, bubble, pop-over parameters (task 11.3e1) ------------------------------- */
    leanpdf_tool_params tp;
    CHECK(leanpdf_marks_tool_params(&tp) == 0, "tool params");
    CHECK(tp.highlight_rgb[0][0] == 0xFF && tp.highlight_rgb[0][2] == 0x98 &&
              tp.highlight_rgb[4][1] == 0x4F && tp.editor_count == 6 && tp.editor_rgb[0][0] == 0,
          "palettes");
    CHECK(tp.font_min == 5 && tp.font_max == 100 && tp.font_default == 10 && tp.width_min == 1 &&
              tp.width_max == 20 && tp.opacity_step == 5 && tp.opacity_default == 100 &&
              tp.ft_pad == 2 && tp.line_factor == 1.35 && tp.note_size == 14,
          "sliders and metrics");
    leanpdf_tool_ui ui;
    int hlnow = -1;
    CHECK(leanpdf_marks_ui_step(NULL, LEANPDF_UI_INIT, 0, &ui, NULL) == 0 && ui.show_all &&
              !ui.tool && ui.ft_size == 10 && ui.ink_opacity == 100,
          "initial tool state");
    CHECK(leanpdf_marks_ui_step(&ui, LEANPDF_UI_TOOL_CLICK, 1, &ui, &hlnow) == 0 && hlnow == 1 &&
              !ui.tool,
          "Highlight button with a selection highlights");
    CHECK(leanpdf_marks_ui_step(&ui, LEANPDF_UI_TOOL_CLICK, 0, &ui, &hlnow) == 1 && hlnow == 0 &&
              ui.tool && ui.popover,
          "Highlight button without a selection: the tool and its pop-over");
    CHECK(leanpdf_marks_ui_step(&ui, LEANPDF_UI_SELECT_EDITOR, LEANPDF_EDITOR_DRAW, &ui, NULL) == 3 &&
              !ui.tool && ui.ed_pop,
          "Draw: the Highlight tool off");
    CHECK(leanpdf_marks_ui_step(&ui, LEANPDF_UI_ESCAPE, 0, &ui, NULL) == 3 && !ui.ed_pop,
          "Escape closes the pop-over, the mode stays");
    CHECK(leanpdf_marks_ui_step(&ui, LEANPDF_UI_SELECT_TOOL, 0, &ui, NULL) == 0 &&
              ui.editor == LEANPDF_EDITOR_NONE,
          "Select text");
    CHECK(leanpdf_marks_ui_step(&ui, 99, 0, &ui, NULL) == -1, "unknown op");
    CHECK(leanpdf_marks_bubble_kind(1, 1, 1) == LEANPDF_BUBBLE_FLOAT &&
              leanpdf_marks_bubble_kind(0, 1, 1) == LEANPDF_BUBBLE_EDIT &&
              leanpdf_marks_bubble_kind(0, 1, 0) == -1 && leanpdf_marks_bubble_kind(0, 0, 1) == -1,
          "bubble kinds");
    leanpdf_bubble_layout bl;
    CHECK(leanpdf_marks_bubble_layout(LEANPDF_BUBBLE_FLOAT, &bl) == 0 && bl.count == 2 &&
              bl.width == 67 && bl.height == 34 && bl.buttons[0].button == LEANPDF_BTN_HIGHLIGHT &&
              bl.buttons[0].cmd == 11 /* LEANPDF_CMD_HIGHLIGHT */ && bl.buttons[1].x0 == 36 &&
              strcmp(bl.buttons[1].tip, "Add comment") == 0,
          "float bubble layout");
    CHECK(leanpdf_marks_bubble_layout(LEANPDF_BUBBLE_EDIT, &bl) == 0 && bl.count == 3 &&
              bl.buttons[0].cmd == -1 && bl.buttons[2].button == LEANPDF_BTN_DELETE,
          "edit bubble layout");
    CHECK(leanpdf_marks_bubble_layout(9, &bl) == -1, "unknown bubble");
    leanpdf_box sels[2] = {{100, 100, 400, 120}, {100, 122, 300, 142}}, area = {0, 0, 1000, 800},
                placed;
    CHECK(leanpdf_marks_bubble_place(sels, 2, 112, 34, &area, &placed) == 1 && placed.llx == 188 &&
              placed.lly == 148 && placed.urx == 300 && placed.ury == 182,
          "bubble placed (Bubble.place #guard)");
    CHECK(leanpdf_marks_bubble_place(NULL, 0, 112, 34, &area, &placed) == 0, "no selection");
    CHECK(leanpdf_marks_escape_closes(LEANPDF_TRANSIENT_NOTE | LEANPDF_TRANSIENT_HL_POP) ==
                  LEANPDF_TRANSIENT_NOTE &&
              leanpdf_marks_escape_closes(0) == 0,
          "Escape closes the topmost transient");

    /* --- task 11.3e2: preview, ceiling, texts and dialog rules --------------------------- */
    {
        leanpdf_marks_bytes pv;
        CHECK(leanpdf_marks_preview(m, NULL, &pv, &err) == 0 && pv.size == 0,
              "a store without saved marks has no preview");
        CHECK(leanpdf_marks_output_ceiling() == (size_t)192 * 1024 * 1024, "output ceiling 192 MiB");
        leanpdf_save_result fake = {0};
        fake.marks_written = 0; fake.marks_total = 4;
        char *t = leanpdf_marks_saved_status("a.pdf", &fake);
        CHECK(t && strcmp(t, "saved a copy (no changed marks) to a.pdf; 4 marks in the file, the original bytes unchanged at its start") == 0,
              "copy status: %s", nz(t));
        free(t);
        leanpdf_xfdf_import ir = {0};
        ir.added = 3; ir.already_present = 1;
        t = leanpdf_marks_import_status("a.xfdf", &ir);
        CHECK(t && strcmp(t, "a.xfdf: 3 imported, 1 already present, 0 skipped") == 0, "import status: %s", nz(t));
        free(t);
        char *el[1] = {"ink"}, *re[1] = {"no page"};
        ir.skipped = 2; ir.skip_count = 1; ir.skip_elements = el; ir.skip_reasons = re;
        t = leanpdf_marks_import_status("a.xfdf", &ir);
        CHECK(t && strstr(t, "2 skipped (first skipped: <ink>: no page)"), "import status with a skip: %s", nz(t));
        free(t);
        t = leanpdf_marks_xfdf_target("/tmp/x/paper.pdf");
        CHECK(t && strcmp(t, "/tmp/x/paper.xfdf") == 0, "xfdf target: %s", nz(t));
        free(t);
        t = leanpdf_marks_replace_question("a.pdf");
        CHECK(t && strcmp(t, "a.pdf already exists. Replace it?") == 0, "replace question: %s", nz(t));
        free(t);
        t = leanpdf_marks_opened_overwrite_question("a.pdf");
        CHECK(t && strstr(t, "Overwrite the opened file a.pdf?"), "opened overwrite: %s", nz(t));
        free(t);
        leanpdf_dialog_buttons b;
        CHECK(leanpdf_marks_dialog_buttons(LEANPDF_DIALOG_UNSAVED, 1, &b) == 0 && b.count == 3 &&
                  strcmp(b.key[0], "dontsave") == 0 && strcmp(b.label[2], "Save") == 0,
              "unsaved buttons, aqua order");
        CHECK(leanpdf_marks_dialog_buttons(LEANPDF_DIALOG_OVERWRITE, 0, &b) == 0 && b.count == 3 &&
                  strcmp(b.key[0], "overwrite") == 0 && strcmp(b.label[1], "Save As\xe2\x80\xa6") == 0,
              "overwrite buttons, X11 order");
        CHECK(leanpdf_marks_dialog_buttons(LEANPDF_DIALOG_CHANGED, 1, &b) == 0 && b.count == 2 &&
                  strcmp(b.key[1], "saveas") == 0,
              "changed buttons");
        CHECK(leanpdf_marks_dialog_buttons(7, 1, &b) == -1 && b.count == 0, "unknown dialog");
        CHECK(leanpdf_marks_unsaved_answer("save") == LEANPDF_ANSWER_SAVE &&
                  leanpdf_marks_unsaved_answer("dontsave") == LEANPDF_ANSWER_DONT_SAVE &&
                  leanpdf_marks_unsaved_answer("cancel") == LEANPDF_ANSWER_CANCEL &&
                  leanpdf_marks_unsaved_answer(NULL) == LEANPDF_ANSWER_CANCEL,
              "unsaved answers");
        CHECK(leanpdf_marks_close_goes_on(0, LEANPDF_ANSWER_CANCEL, 0) == 1 &&
                  leanpdf_marks_close_goes_on(1, LEANPDF_ANSWER_DONT_SAVE, 0) == 1 &&
                  leanpdf_marks_close_goes_on(1, LEANPDF_ANSWER_SAVE, 1) == 1 &&
                  leanpdf_marks_close_goes_on(1, LEANPDF_ANSWER_SAVE, 0) == 0 &&
                  leanpdf_marks_close_goes_on(1, LEANPDF_ANSWER_CANCEL, 1) == 0,
              "close goes on (Save.closeGoesOn)");
        t = leanpdf_marks_dialog_dir("/d", 0, "/h");
        CHECK(t && strcmp(t, "/h") == 0, "dialog dir: %s", nz(t));
        free(t);
        t = leanpdf_marks_dialog_dir("/d", 1, NULL);
        CHECK(t && strcmp(t, "/d") == 0, "dialog dir usable: %s", nz(t));
        free(t);
        t = leanpdf_marks_tmp_name("a.pdf", 7);
        CHECK(t && strcmp(t, ".a.pdf.leanpdf-7.tmp") == 0, "tmp name: %s", nz(t));
        free(t);
        t = leanpdf_marks_one_line("a\n  b");
        CHECK(t && strcmp(t, "a b") == 0, "one line: %s", nz(t));
        free(t);
    }

    /* --- task 16.5: moving notes, the editor's modes, the icon --------------------------- */
    {
        leanpdf_note_glyph g;
        CHECK(leanpdf_marks_note_glyph(&g) == 0 && g.side == 14 && g.outline_width == 1 &&
                  g.line_width == 1.2 && g.ink_r == 59.0 / 255 && g.ink_b == 68.0 / 255 &&
                  g.fold_shade == 0.75,
              "note glyph numbers");
        CHECK(g.body && strcmp(g.body, "M 3 0.5 L 11 0.5 C 12.4 0.5 13.5 1.6 13.5 3 L 13.5 9.5 "
                                       "L 9.5 13.5 L 3 13.5 C 1.6 13.5 0.5 12.4 0.5 11 L 0.5 3 "
                                       "C 0.5 1.6 1.6 0.5 3 0.5 Z") == 0,
              "note glyph body: %s", nz(g.body));
        CHECK(g.fold && strcmp(g.fold, "M 9.5 13.5 L 9.5 9.5 L 13.5 9.5 Z") == 0 && g.lines &&
                  strcmp(g.lines, "M 3 7.5 L 8.5 7.5 M 3 4.5 L 11 4.5") == 0,
              "note glyph fold and lines");
        leanpdf_free_note_glyph(&g);
        CHECK(g.body == NULL && leanpdf_marks_note_glyph(NULL) == -1, "glyph freed");

        leanpdf_marks *n = leanpdf_marks_create(plain, plen, &err);
        CHECK(n != NULL, "create: %s", nz(err));
        uint64_t pn = 0, nh = 0, nc = 0;
        leanpdf_point at = {300, 400};
        CHECK(leanpdf_marks_add_note(n, 0, LEANPDF_COLOR_YELLOW, "moved", LEANPDF_ANCHOR_POINT, &at,
                                     NULL, 0, &pn, &err) == 0 &&
                  leanpdf_marks_add_highlight(n, 0, LEANPDF_COLOR_BLUE, &q, 1, &nh, &err) == 0 &&
                  leanpdf_marks_add_comment(n, nh, "c", &nc, &err) == 0,
              "notes to move: %s", nz(err));
        /* One drag: seal on the press, merged steps. */
        leanpdf_marks_get_state(n, &st);
        size_t d0 = st.undo_depth;
        leanpdf_marks_seal(n);
        CHECK(leanpdf_marks_move_note(n, pn, 5, -5, 1, &err) == 0 &&
                  leanpdf_marks_move_note(n, pn, 5, -5, 1, &err) == 0 &&
                  leanpdf_marks_move_note(n, pn, 5, -5, 1, &err) == 0,
              "drag steps: %s", nz(err));
        leanpdf_marks_get_state(n, &st);
        CHECK(st.undo_depth == d0 + 1, "one drag is one undo step (%zu -> %zu)", d0, st.undo_depth);
        leanpdf_marks_seal(n);
        /* The comment starts at the end of its text (D29): drag its upper-left corner to
           (206, 738). It keeps its own side, 4/5 of the text's height. */
        leanpdf_box home = icon_at_end(q);
        double side = home.urx - home.llx;
        CHECK(leanpdf_marks_move_note(n, nc, 206 - home.llx, 738 - home.ury, 1, &err) == 0,
              "move the comment: %s", nz(err));
        leanpdf_marks_get_state(n, &st);
        CHECK(st.undo_depth == d0 + 2, "a sealed press starts a new step");
        CHECK(leanpdf_marks_move_note(n, nh, 1, 1, 0, &err) == -1, "a highlight is not moved as a note");
        free(err); err = NULL;
        CHECK(leanpdf_marks_move_note(n, pn, 0.0 / 0.0, 1, 0, &err) == -1, "NaN refused");
        free(err); err = NULL;
        CHECK(leanpdf_marks_list(n, 0, &l, &err) == 0, "list");
        const leanpdf_mark *a = find(&l, pn), *c = find(&l, nc);
        CHECK(a && a->point.x == 315 && a->point.y == 385 && a->rect.llx == 315 && a->rect.ury == 385 &&
                  !a->icon_moved && !a->has_leader,
              "the point note moved by the drag: %g %g", a ? a->point.x : -1, a ? a->point.y : -1);
        CHECK(c && c->is_comment && c->quad_count == 1 && c->quads[0].llx == 100 && c->icon_moved &&
                  near(c->rect.llx, 206) && near(c->rect.ury, 738) && near(c->rect.urx, 206 + side) &&
                  near(c->rect.lly, 738 - side) && c->has_leader && c->leader_from.x == 166 &&
                  c->leader_from.y == 708 && near(c->leader_to.x, 206) &&
                  near(c->leader_to.y, 738 - side),
              "the comment's icon moved, its quads stay, its leader line");
        leanpdf_free_mark_list(&l);
        CHECK(leanpdf_marks_undo(n, &err) == 0 && leanpdf_marks_list(n, 0, &l, &err) == 0, "undo");
        c = find(&l, nc);
        CHECK(c && !c->icon_moved && c->has_leader && same_box(c->rect, home),
              "undo: the icon is back at the end of its text");
        leanpdf_free_mark_list(&l);
        CHECK(leanpdf_marks_redo(n, &err) == 0, "redo: %s", nz(err));

        /* The editor's modes (Note.step). */
        leanpdf_note_step ns;
        uint64_t mid = 0;
        CHECK(leanpdf_marks_note_mode(n, &mid) == LEANPDF_NOTE_MODE_CLOSED && mid == 0, "closed");
        CHECK(leanpdf_marks_note_event(n, LEANPDF_NOTE_EV_OPEN, pn, "", &ns, &err) == 0 &&
                  ns.mode == LEANPDF_NOTE_MODE_VIEW && ns.id == pn && ns.count == 2 &&
                  ns.effects[0].effect == LEANPDF_NOTE_FX_OPEN && ns.effects[0].id == pn &&
                  strcmp(ns.effects[0].text, "moved") == 0 && ns.effects[0].text_len == 5 &&
                  ns.effects[1].effect == LEANPDF_NOTE_FX_VIEW,
              "open: read-only first: %s", nz(err));
        leanpdf_free_note_step(&ns);
        CHECK(leanpdf_marks_note_event(n, LEANPDF_NOTE_EV_ENTER, 0, "x", &ns, &err) == 0 &&
                  ns.mode == LEANPDF_NOTE_MODE_VIEW && ns.count == 0,
              "Return in view does nothing");
        leanpdf_free_note_step(&ns);
        CHECK(leanpdf_marks_note_event(n, LEANPDF_NOTE_EV_DOUBLE_CLICK, 0, NULL, &ns, &err) == 0 &&
                  ns.mode == LEANPDF_NOTE_MODE_EDIT && ns.count == 1 &&
                  ns.effects[0].effect == LEANPDF_NOTE_FX_EDIT,
              "double click: edit");
        leanpdf_free_note_step(&ns);
        CHECK(leanpdf_marks_note_event(n, LEANPDF_NOTE_EV_NEWLINE, 0, NULL, &ns, &err) == 0 &&
                  ns.mode == LEANPDF_NOTE_MODE_EDIT && ns.count == 1 &&
                  ns.effects[0].effect == LEANPDF_NOTE_FX_NEWLINE,
              "Command-Return: a newline");
        leanpdf_free_note_step(&ns);
        CHECK(leanpdf_marks_note_event(n, LEANPDF_NOTE_EV_ENTER, 0, "moved\nagain", &ns, &err) == 0 &&
                  ns.mode == LEANPDF_NOTE_MODE_VIEW && ns.count == 2 &&
                  ns.effects[0].effect == LEANPDF_NOTE_FX_SAVE && ns.effects[0].id == pn &&
                  strcmp(ns.effects[0].text, "moved\nagain") == 0 &&
                  ns.effects[1].effect == LEANPDF_NOTE_FX_VIEW,
              "Return saves and goes back to view");
        leanpdf_free_note_step(&ns);
        CHECK(leanpdf_marks_set_text(n, pn, "moved\nagain", &err) == 0, "the save effect");
        CHECK(leanpdf_marks_note_mode(n, &mid) == LEANPDF_NOTE_MODE_VIEW && mid == pn, "mode kept");
        CHECK(leanpdf_marks_note_event(n, LEANPDF_NOTE_EV_CLICK_AWAY, 0, "moved\nagain", &ns, &err) == 0 &&
                  ns.mode == LEANPDF_NOTE_MODE_CLOSED && ns.count == 1 &&
                  ns.effects[0].effect == LEANPDF_NOTE_FX_CLOSE,
              "click-away in view closes");
        leanpdf_free_note_step(&ns);
        CHECK(leanpdf_marks_note_event(n, 12, 0, NULL, &ns, &err) == -1 && err, "unknown event");
        free(err); err = NULL;
        CHECK(leanpdf_marks_note_event(n, -1, 0, NULL, &ns, &err) == -1, "negative event");
        free(err); err = NULL;

        /* Save and reopen: the moved places survive (the C7 read-back). */
        rc = leanpdf_marks_save_build(n, NULL, 0, fixed_date, 0, &sr, &err);
        CHECK(rc == LEANPDF_SAVE_OK && sr.marks_total == 3, "save the moved notes: %d %s", rc, nz(err));
        leanpdf_marks *n2 = rc == LEANPDF_SAVE_OK ? leanpdf_marks_create(sr.bytes, sr.size, &err) : NULL;
        CHECK(n2 != NULL, "reopen: %s", nz(err));
        if (n2) {
            CHECK(leanpdf_marks_list(n2, 0, &l, &err) == 0 && l.count == 3, "reopened list");
            const leanpdf_mark *a2 = NULL, *c2 = NULL;
            for (size_t i = 0; i < l.count; i++) {
                if (l.marks[i].kind == LEANPDF_MARK_NOTE && l.marks[i].has_point) a2 = &l.marks[i];
                if (l.marks[i].kind == LEANPDF_MARK_NOTE && l.marks[i].is_comment) c2 = &l.marks[i];
            }
            CHECK(a2 && a2->point.x == 315 && a2->point.y == 385 && a2->state == LEANPDF_MARK_SAVED,
                  "the point note reopens at its new place");
            CHECK(c2 && c2->icon_moved && near(c2->rect.llx, 206) && near(c2->rect.ury, 738) &&
                      near(c2->rect.urx, 206 + side) && near(c2->rect.lly, 738 - side),
                  "the comment's icon reopens at its new place");
            leanpdf_free_mark_list(&l);
            leanpdf_marks_release(n2);
        }
        leanpdf_free_save_result(&sr);
        free(err); err = NULL;
        leanpdf_marks_release(n);
    }

    /* --- a saved drawing is never joined (task 28.2) -------------------------------------- */
    {
        leanpdf_marks *n = leanpdf_marks_create(plain, plen, &err);
        CHECK(n != NULL, "create: %s", nz(err));
        uint64_t di = 0;
        CHECK(leanpdf_marks_add_ink(n, 0, stroke, 3, 2, 80, 0x0000FF, &di, &err) == 0 &&
                  leanpdf_marks_ink_joins(n, di, 0, 2, 80, 0x0000FF) == 1,
              "an unsaved drawing is joined: %s", nz(err));
        rc = leanpdf_marks_save_build(n, NULL, 0, fixed_date, 0, &sr, &err);
        CHECK(rc == LEANPDF_SAVE_OK, "save the drawing: %d %s", rc, nz(err));
        leanpdf_marks *n2 = rc == LEANPDF_SAVE_OK ? leanpdf_marks_create(sr.bytes, sr.size, &err) : NULL;
        CHECK(n2 != NULL, "reopen: %s", nz(err));
        if (n2) {
            CHECK(leanpdf_marks_list(n2, 0, &l, &err) == 0, "list");
            const leanpdf_mark *d2 = find(&l, di);
            CHECK(d2 && d2->kind == LEANPDF_MARK_INK && d2->state == LEANPDF_MARK_SAVED &&
                      d2->size == 2 && d2->opacity == 80 && d2->b == 255,
                  "the drawing reopens as saved, with its settings");
            leanpdf_free_mark_list(&l);
            CHECK(leanpdf_marks_ink_joins(n2, di, 0, 2, 80, 0x0000FF) == 0,
                  "a saved drawing is not joined");
            leanpdf_marks_release(n2);
        }
        leanpdf_free_save_result(&sr);
        free(err); err = NULL;
        leanpdf_marks_release(n);
    }

    /* --- reference counting -------------------------------------------------------------- */
    leanpdf_marks_retain(m);
    leanpdf_marks_release(m);
    CHECK(count_all(m) == 3, "store alive after retain/release");
    uint64_t draft = 0;
    CHECK(leanpdf_marks_add_note(m, 0, LEANPDF_COLOR_YELLOW, "", anc, &outside,
                                 NULL, 0, &draft, &err) == 0, "add empty note");
    CHECK(leanpdf_marks_note_close(m, draft, LEANPDF_NOTE_CANCEL, "typed") == LEANPDF_NOTE_DELETE,
          "Cancel discards a typed draft");
    CHECK(leanpdf_marks_note_close(m, draft, LEANPDF_NOTE_AWAY, "typed") == LEANPDF_NOTE_SAVE,
          "clicking away saves a typed draft");
    CHECK(leanpdf_marks_note_close(m, draft, LEANPDF_NOTE_AWAY, " ") == LEANPDF_NOTE_DELETE,
          "clicking away removes an empty draft");
    leanpdf_marks_release(m);
    leanpdf_marks_release(NULL);

    /* The sentence the viewers show (Api.Error.openMessage), not the core's error text. */
    CHECK(leanpdf_marks_create((const uint8_t *)"not a pdf", 9, &err) == NULL && err &&
              strncmp(err, "This file ", 10) == 0,
          "garbage refused: %s", nz(err));
    free(err);

    shared_comment(plain, plen);
    full_page();
    over_full_page();
    async_saves(plain, plen, aes, alen, argv[4], argv[5]);

    free(plain); free(aes); free(rc4);
    printf("marks_test: %d checks, %d failures\n", checks, failures);
    return failures ? 1 : 0;
}
