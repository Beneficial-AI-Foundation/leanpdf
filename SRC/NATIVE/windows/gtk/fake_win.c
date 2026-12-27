/* Test only (task 30.17a): a stand-in for lean-gtk's Win32 shim (c/win/lgtk_win.c), so that the viewer for
   Windows can be linked and run on a system without Win32. SRC/NATIVE/windows/gtk/fake.sh builds it.

   It has the functions of c/win/lgtk_win.h with their checks of the arguments: a window that nobody sees, whose
   picture is kept as the shim keeps it (whole rows replaced, a new size needs all of them), and a clipboard of
   one text. It tells the size of the window at 144 dots per inch, that it is shown and that it has the focus;
   that a screen reader asks for the tree (FAKE_READER=1) and that a file was dropped (FAKE_DROP=1); and after
   FAKE_CLOSE_MS milliseconds that the user wants to close it. At the end it writes the picture to FAKE_PICTURE
   (PPM). What this program must not call yet (names of files, dialogs) counts as a fault, and faults make the
   close fail. It says nothing about Win32. */
#include "lgtk_win.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

enum { INVALID = 87, BUSY = 170, NO_WINDOW = 1400, NO_MEMORY = 8, UNSUPPORTED = 50, DPI = 144 };

static int fake_open, fake_told, fake_faults, fake_frames, fake_trees;
static uint32_t fake_w, fake_h, fake_pw, fake_ph, fake_editor;
static uint64_t fake_close_at, fake_revision;
static uint8_t *fake_picture, *fake_text;
static size_t fake_length;

static int fault(const char *what) {
    ++fake_faults;
    fprintf(stderr, "fake window: FAULT: %s\n", what);
    return INVALID;
}
static int wants(const char *name) {
    const char *v = getenv(name);
    return v && strcmp(v, "1") == 0;
}

uint64_t lgtk_win_now(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (uint64_t)t.tv_sec * 1000000000u + (uint64_t)t.tv_nsec;
}

int lgtk_win_open(uint32_t w, uint32_t h, const char *title, size_t length) {
    if (!lgtk_win_frame_size(w, h) || length > LGTK_WIN_TITLE_BYTES || strlen(title) != length)
        return fault("the arguments of open");
    if (fake_open) return BUSY;
    fake_open = 1;
    fake_told = 0;
    fake_w = w * DPI / 96;
    fake_h = h * DPI / 96;
    const char *ms = getenv("FAKE_CLOSE_MS");
    fake_close_at = ms ? lgtk_win_now() + strtoull(ms, NULL, 10) * 1000000u : 0;
    fprintf(stderr, "fake window: open %u x %u\n", w, h);
    return 0;
}

int lgtk_win_close(void) {
    if (!fake_open) return NO_WINDOW;
    const char *path = getenv("FAKE_PICTURE");
    FILE *f = path && fake_picture ? fopen(path, "wb") : NULL;
    if (f) {
        fprintf(f, "P6\n%u %u\n255\n", fake_pw, fake_ph);
        for (size_t i = 0; i < (size_t)fake_pw * fake_ph; ++i) {
            const uint8_t *p = fake_picture + 4 * i;
            fwrite((uint8_t[3]){p[2], p[1], p[0]}, 1, 3, f);
        }
        fclose(f);
    }
    free(fake_picture);
    fake_picture = NULL;
    fake_pw = fake_ph = 0;
    fake_open = 0;
    fprintf(stderr, "fake window: closed after %d frames and %d trees, %d faults\n", fake_frames, fake_trees,
            fake_faults);
    return fake_faults ? INVALID : 0;
}

int lgtk_win_room(uint32_t *w, uint32_t *h) { *w = 1440; *h = 800; return 0; }

int lgtk_win_configure(const char *title, size_t length, uint32_t min_w, uint32_t min_h, uint32_t max_w,
                       uint32_t max_h, int full) {
    if (length > LGTK_WIN_TITLE_BYTES || strlen(title) != length || min_w > LGTK_WIN_SIDE ||
        min_h > LGTK_WIN_SIDE || max_w > LGTK_WIN_SIDE || max_h > LGTK_WIN_SIDE)
        return fault("the arguments of configure");
    if (!fake_open) return NO_WINDOW;
    fprintf(stderr, "fake window: title \"%s\"%s\n", title, full ? ", full screen" : "");
    return 0;
}

/* The records of the start, in order. */
static int tell(lgtk_win_event *event) {
    for (;;) switch (fake_told++) {
    case 0:
        *event = (lgtk_win_event){.tag = 1, .x = (int32_t)fake_w, .y = (int32_t)fake_h, .dpi = DPI};
        return 1;
    case 1: *event = (lgtk_win_event){.tag = 5}; return 1;
    case 2: *event = (lgtk_win_event){.tag = 2}; return 1;
    case 3:
        if (!wants("FAKE_READER")) break;
        *event = (lgtk_win_event){.tag = 20, .code = 1};
        return 1;
    case 4:
        if (!wants("FAKE_DROP")) break;
        *event = (lgtk_win_event){.tag = 16, .code = 1, .x = 300, .y = 300};
        return 1;
    default: fake_told = 5; return 0;
    }
}

int lgtk_win_next(lgtk_win_event *event, uint64_t ns, int *found) {
    *found = 0;
    if (!fake_open) return NO_WINDOW;
    if ((*found = tell(event))) return 0;
    uint64_t begin = lgtk_win_now();
    for (;;) {
        uint64_t now = lgtk_win_now();
        if (fake_close_at && now >= fake_close_at) {
            fake_close_at = 0;
            *event = (lgtk_win_event){.tag = 4};
            *found = 1;
            return 0;
        }
        if (ns != LGTK_WIN_FOREVER && now - begin >= ns) return 0;
        nanosleep(&(struct timespec){0, 1000000}, NULL);
    }
}

void lgtk_win_wake(void) {}

int lgtk_win_present(uint32_t w, uint32_t h, uint32_t row, const uint8_t *rows, size_t length) {
    size_t size = lgtk_win_frame_size(w, h), stride = (size_t)w * 4;
    if (!fake_open) return NO_WINDOW;
    if (!size || length % stride || row > h || length / stride > h - row) return fault("the rows of a frame");
    if (w != fake_pw || h != fake_ph) {
        if (row || length != size) return fault("a picture of a new size without all of its rows");
        uint8_t *fresh = realloc(fake_picture, size);
        if (!fresh) return NO_MEMORY;
        fake_picture = fresh;
        fake_pw = w;
        fake_ph = h;
    }
    if (length) memcpy(fake_picture + row * stride, rows, length);
    ++fake_frames;
    return 0;
}

int lgtk_win_readback(uint32_t w, uint32_t h, uint8_t *out, size_t length) {
    if (!fake_open || !fake_picture) return NO_WINDOW;
    if (w != fake_pw || h != fake_ph || length != lgtk_win_frame_size(w, h)) return fault("the size of a readback");
    memcpy(out, fake_picture, length);
    return 0;
}

int lgtk_win_copy(const uint8_t *units, size_t length, uint64_t deadline, int *done) {
    *done = 0;
    if (!fake_open) return NO_WINDOW;
    if (length % 2 || length > LGTK_WIN_TEXT_BYTES) return fault("the text of a copy");
    if (lgtk_win_now() > deadline) return 0;
    uint8_t *text = malloc(length + 1);
    if (!text) return NO_MEMORY;
    if (length) memcpy(text, units, length);
    free(fake_text);
    fake_text = text;
    fake_length = length;
    *done = 1;
    return 0;
}

int lgtk_win_paste(size_t most, uint8_t **out, size_t *length) {
    *out = NULL;
    *length = 0;
    if (!fake_open) return NO_WINDOW;
    if (most > LGTK_WIN_TEXT_BYTES) return fault("the size of a paste");
    if (!fake_text) return 0;
    *length = fake_length > most ? most + 2 : fake_length;
    *out = malloc(*length + 1);
    if (!*out) return NO_MEMORY;
    memcpy(*out, fake_text, *length);
    return 0;
}

int lgtk_win_files(uint32_t serial, uint8_t **out, size_t *length) {
    (void)serial; (void)out; (void)length;
    return fault("the names of dropped files were asked for");
}
int lgtk_win_dialog(uint32_t serial, uint32_t mode, const char *title, size_t length, const char *types,
                    const char *extension, uint64_t deadline) {
    (void)serial; (void)mode; (void)title; (void)length; (void)types; (void)extension; (void)deadline;
    return fault("a dialog was asked for");
}
int lgtk_win_chosen(uint8_t **out, size_t *length) {
    (void)out; (void)length;
    return fault("the answer of a dialog was asked for");
}
int lgtk_win_appearance(lgtk_win_event *event) {
    (void)event;
    return fault("the settings of the user were asked for");
}
int lgtk_win_pointer(uint32_t shape) { (void)shape; return fault("a shape of the pointer was asked for"); }

int lgtk_win_ime(uint32_t serial, int32_t x0, int32_t y0, int32_t x1, int32_t y1) {
    if (!fake_open) return NO_WINDOW;
    if (serial && (x1 < x0 || y1 < y0)) return fault("the place of a caret");
    if (serial != fake_editor) {
        if (serial) fprintf(stderr, "fake window: input method on for editor %u at %d, %d\n", serial, x0, y0);
        else fprintf(stderr, "fake window: input method off\n");
    }
    fake_editor = serial;
    return 0;
}

int lgtk_win_publish(uint64_t revision, const lgtk_uia_row *rows, size_t count) {
    if (!fake_open) return NO_WINDOW;
    if (revision <= fake_revision) return fault("the number of a tree");
    size_t due = count ? 1 : 0;
    for (size_t i = 0; i < count; ++i) {
        if (!due) return fault("a tree with more than one root");
        due += rows[i].fields.children;
        --due;
        if (!rows[i].label || !rows[i].value) return fault("a view without its texts");
    }
    if (due) return fault("a tree with too few views");
    if (!fake_trees++) fprintf(stderr, "fake window: a tree of %zu views\n", count);
    fake_revision = revision;
    return 0;
}

int lgtk_win_request(uint8_t **out, size_t *length) {
    *out = NULL;
    *length = 0;
    return fake_open ? 0 : NO_WINDOW;
}
