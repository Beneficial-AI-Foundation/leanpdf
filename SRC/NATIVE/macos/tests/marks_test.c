/*
 * marks_test.c — tests of the C API v2 for marks, Save and XFDF (task 11.3a3,
 * SRC/NATIVE/macos/leanpdf_marks.h). Built and run by SRC/NATIVE/macos/tests/run_marks.sh:
 *
 *   marks_test PLAIN.pdf AES.pdf RC4.pdf OUTDIR
 *
 * Writes OUTDIR/saved.pdf (the first save, for an external `qpdf --check`) and
 * OUTDIR/export.xfdf. Exit status 0 when every check passes. Never opens a window.
 */
#include "../leanpdf_marks.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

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

int main(int argc, char **argv) {
    if (argc != 5) {
        fprintf(stderr, "usage: %s PLAIN.pdf AES.pdf RC4.pdf OUTDIR\n", argv[0]);
        return 2;
    }
    char path[4096];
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
        rc = leanpdf_marks_save_build(m2, NULL, 0, NULL, 0, &sr2, &err);
        CHECK(rc == LEANPDF_SAVE_OK, "save after delete: %d %s", rc, nz(err));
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
    CHECK(x.size > 0 && strstr((const char *)x.data, "<highlight") != NULL, "export has a highlight");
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

    CHECK(leanpdf_marks_create((const uint8_t *)"not a pdf", 9, &err) == NULL && err,
          "garbage refused");
    free(err);

    free(plain); free(aes); free(rc4);
    printf("marks_test: %d checks, %d failures\n", checks, failures);
    return failures ? 1 : 0;
}
