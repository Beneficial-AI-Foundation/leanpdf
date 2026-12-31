/* Test only (tasks 30.17a to 30.17c): a stand-in for lean-gtk's Win32 shim (c/win/lgtk_win.c) and for our file_win.c, so that the viewer for
   Windows can be linked and run on a system without Win32. SRC/NATIVE/windows/gtk/fake.sh builds it.

   It has the functions of c/win/lgtk_win.h with their checks of the arguments: a window that nobody sees, whose
   picture is kept as the shim keeps it (whole rows replaced, a new size needs all of them), and a clipboard of
   one text. The screen has room for 1440 by 800, or what FAKE_ROOM says (WxH; another word: it cannot be told). It tells the size of the window at 144 dots per inch, that it is shown and that it has the focus;
   that a screen reader asks for the tree (FAKE_READER=1); one second later that files were dropped on the bar at the top (FAKE_DROP, their
   names in the form of Windows with `|` between them); and after FAKE_CLOSE_MS milliseconds that the user wants to
   close it. The settings of the user are light, or dark with FAKE_LOOK=dark, or those of a dark contrast theme with
   FAKE_LOOK=contrast; FAKE_LOOK_LATER, with the same words, is what they become after half a second.
   Each dialog that is asked for ends at once: with the next name of FAKE_DIALOG (a list like FAKE_DROP), or
   without a choice when there is none. With FAKE_ARM64=1 the program is x64 code on an ARM64 machine, and with FAKE_SILENT=1
   it was started without an output. At the end it writes the picture to FAKE_PICTURE (PPM). What this program must
   not call, and names that nobody chose or dropped, count as faults, and faults make the close fail. It says nothing
   about Win32. */
#include "lgtk_win.h"
#include <errno.h>
#include <lean/lean.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <stdatomic.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

enum { INVALID = 87, BUSY = 170, NO_WINDOW = 1400, NO_MEMORY = 8, UNSUPPORTED = 50, DPI = 144 };

static int fake_open, fake_told, fake_faults, fake_frames, fake_trees;
static uint32_t fake_w, fake_h, fake_pw, fake_ph, fake_editor;
static uint64_t fake_close_at, fake_revision;
static uint8_t *fake_picture, *fake_text;
static size_t fake_length, fake_choice_length;
static uint64_t fake_drop_at;
static int fake_dropped;
static uint32_t fake_dialog; /* Its record is due. */
static uint8_t *fake_choice;
static const char *fake_answers;
static uint64_t fake_look_at;

static atomic_int fake_there, fake_rung; /* There is a window; it was woken, and no wait has ended for it yet. */

static int fault(const char *what) {
    ++fake_faults;
    fprintf(stderr, "fake window: FAULT: %s\n", what);
    return INVALID;
}
static int wants(const char *name) {
    const char *v = getenv(name);
    return v && strcmp(v, "1") == 0;
}

/* Bits: dark programs, contrast theme, no animations, window darker than text. The text size is 100 percent. */
static lgtk_win_event look(const char *name) {
    const char *v = getenv(name);
    uint32_t code = !v ? 0 : !strcmp(v, "dark") ? 9 : !strcmp(v, "contrast") ? 10 : 0;
    return (lgtk_win_event){.tag = 18, .code = code, .lines = 100};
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
    atomic_store(&fake_there, 1);
    fake_told = 0;
    fake_w = w * DPI / 96;
    fake_h = h * DPI / 96;
    const char *ms = getenv("FAKE_CLOSE_MS");
    fake_drop_at = getenv("FAKE_DROP") ? lgtk_win_now() + 1000000000u : 0;
    fake_look_at = getenv("FAKE_LOOK_LATER") ? lgtk_win_now() + 500000000u : 0;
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
    atomic_store(&fake_there, 0);
    atomic_store(&fake_rung, 0);
    fprintf(stderr, "fake window: closed after %d frames and %d trees, %d faults\n", fake_frames, fake_trees,
            fake_faults);
    return fake_faults ? INVALID : 0;
}

int lgtk_win_room(uint32_t *w, uint32_t *h) {
    const char *v = getenv("FAKE_ROOM");
    if (sscanf(v ? v : "1440x800", "%ux%u", w, h) != 2) return 31;
    fprintf(stderr, "fake window: there is room for %u x %u\n", *w, *h);
    return 0;
}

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
    default: fake_told = 4; return 0;
    }
}

int lgtk_win_next(lgtk_win_event *event, uint64_t ns, int *found) {
    *found = 0;
    if (!fake_open) return NO_WINDOW;
    if ((*found = tell(event))) return 0;
    uint64_t begin = lgtk_win_now();
    for (;;) {
        uint64_t now = lgtk_win_now();
        if (fake_dialog) {
            *event = (lgtk_win_event){.tag = 17, .code = fake_dialog, .x = fake_choice ? 1 : 2};
            fake_dialog = 0;
            *found = 1;
            return 0;
        }
        if (fake_look_at && now >= fake_look_at) {
            fake_look_at = 0;
            *event = look("FAKE_LOOK_LATER");
            *found = 1;
            return 0;
        }
        if (fake_drop_at && now >= fake_drop_at) {
            fake_drop_at = 0;
            fake_dropped = 1;
            *event = (lgtk_win_event){.tag = 16, .code = 1, .x = 300, .y = 60};
            *found = 1;
            return 0;
        }
        if (fake_close_at && now >= fake_close_at) {
            fake_close_at = 0;
            *event = (lgtk_win_event){.tag = 4};
            *found = 1;
            return 0;
        }
        if (atomic_exchange(&fake_rung, 0) || (ns != LGTK_WIN_FOREVER && now - begin >= ns)) return 0;
        nanosleep(&(struct timespec){0, 1000000}, NULL);
    }
}

/* As in lgtk_win.c: kept until a wait has ended for it, but only while there is a window. */
void lgtk_win_wake(void) { if (atomic_load(&fake_there)) atomic_store(&fake_rung, 1); }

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

/* The first name of a list with `|` between the names, in UTF-16 with room for a zero; *list goes on after it. */
static uint8_t *first_name(const char **list, size_t *length) {
    size_t n = strcspn(*list, "|"), at = 0;
    const uint8_t *p = (const uint8_t *)*list, *end = p + n;
    uint8_t *out = calloc(n + 1, 2);
    while (out && p < end) {
        uint32_t c = *p++;
        int more = c < 0x80 ? 0 : c < 0xe0 ? 1 : c < 0xf0 ? 2 : 3;
        c &= more ? 0x3fu >> more : 0x7fu;
        while (more-- && p < end) c = c << 6 | (*p++ & 0x3fu);
        uint32_t units[2] = {c, 0};
        int count = 1;
        if (c >= 0x10000) {
            units[0] = 0xd800 + (c - 0x10000) / 1024;
            units[1] = 0xdc00 + (c - 0x10000) % 1024;
            count = 2;
        }
        for (int i = 0; i < count; ++i) {
            out[at++] = (uint8_t)units[i];
            out[at++] = (uint8_t)(units[i] >> 8);
        }
    }
    *list += n + ((*list)[n] == '|');
    *length = at;
    return out;
}

int lgtk_win_files(uint32_t serial, uint8_t **out, size_t *length) {
    *out = NULL;
    *length = 0;
    if (!fake_open) return NO_WINDOW;
    if (serial != 1 || !fake_dropped) return fault("the names of files that nobody dropped");
    fake_dropped = 0;
    const char *list = getenv("FAKE_DROP");
    if (!(*out = calloc(strlen(list) + 2, 2))) return NO_MEMORY;
    while (*list) {
        size_t n;
        uint8_t *name = first_name(&list, &n);
        if (!name) return NO_MEMORY;
        memcpy(*out + *length, name, n);
        *length += n + 2;
        free(name);
    }
    return 0;
}

int lgtk_win_dialog(uint32_t serial, uint32_t mode, const char *title, size_t length, const char *types,
                    const char *extension, uint64_t deadline) {
    if (!fake_open) return NO_WINDOW;
    if (!serial || mode > 2 || length > LGTK_WIN_TITLE_BYTES || strlen(title) != length || fake_dialog || fake_choice)
        return fault("the arguments of a dialog, or a second one");
    fprintf(stderr, "fake window: dialog %u of the kind %u \"%s\", %s, %s%s\n", serial, mode, title, types, extension,
            lgtk_win_now() > deadline ? ", too late" : "");
    if (!fake_answers) fake_answers = getenv("FAKE_DIALOG");
    fake_dialog = serial;
    if (fake_answers && *fake_answers && !(fake_choice = first_name(&fake_answers, &fake_choice_length)))
        return NO_MEMORY;
    return 0;
}

int lgtk_win_chosen(uint8_t **out, size_t *length) {
    *out = NULL;
    *length = 0;
    if (!fake_open) return NO_WINDOW;
    if (fake_dialog || !fake_choice) return fault("the answer of a dialog that did not end with a choice");
    *out = fake_choice;
    *length = fake_choice_length;
    fake_choice = NULL;
    return 0;
}

/* file_win.c: a folder with the name `C:` in the current folder is the drive. */
static lean_obj_res code(uint32_t e) { return lean_io_result_mk_ok(lean_box_uint32(e)); }
static lean_obj_res except(unsigned tag, lean_obj_res value) {
    lean_object *r = lean_alloc_ctor(tag, 1, 0);
    lean_ctor_set(r, 0, value);
    return lean_io_result_mk_ok(r);
}
lean_obj_res leanpdf_win_real_path(b_lean_obj_arg path) {
    char here[PATH_MAX], there[PATH_MAX], name[PATH_MAX + 8];
    if (!getcwd(here, sizeof here)) return except(0, lean_box_uint32(1));
    if (!realpath(lean_string_cstr(path), there))
        return except(0, lean_box_uint32(errno == ENOENT || errno == ENOTDIR ? 2 : 5));
    size_t n = strlen(here);
    if (strncmp(there, here, n) != 0 || strncmp(there + n, "/C:", 3) != 0) return except(0, lean_box_uint32(65536 + 1));
    snprintf(name, sizeof name, "\\\\?\\%s%s", there + n + 1, there[n + 3] ? "" : "/");
    for (char *p = name; *p; ++p)
        if (*p == '/') *p = '\\';
    return except(1, lean_mk_string(name));
}
lean_obj_res leanpdf_win_writable(b_lean_obj_arg path) {
    return lean_io_result_mk_ok(lean_box(access(lean_string_cstr(path), W_OK) == 0));
}
lean_obj_res leanpdf_win_replace(b_lean_obj_arg tmp, b_lean_obj_arg target) {
    fprintf(stderr, "fake window: %s takes its place\n", lean_string_cstr(target));
    return code(rename(lean_string_cstr(tmp), lean_string_cstr(target)) ? 5 : 0);
}
lean_obj_res leanpdf_win_copy_rights(b_lean_obj_arg target, b_lean_obj_arg tmp) {
    struct stat s;
    if (stat(lean_string_cstr(target), &s)) return code(2);
    return code(chmod(lean_string_cstr(tmp), s.st_mode & 07777) ? 5 : 0);
}
lean_obj_res leanpdf_win_shell_open(b_lean_obj_arg address) {
    fprintf(stderr, "fake window: the browser gets %s\n", lean_string_cstr(address));
    return code(33);
}

lean_obj_res leanpdf_win_x64_on_arm64(void) { return lean_io_result_mk_ok(lean_box(wants("FAKE_ARM64"))); }
lean_obj_res leanpdf_win_silent(uint8_t error) { return lean_io_result_mk_ok(lean_box(wants("FAKE_SILENT"))); }
lean_obj_res leanpdf_win_say(b_lean_obj_arg text, uint8_t error, uint8_t box) {
    fprintf(stderr, "fake window: %s%s: %s", box ? "a box" : "no box", error ? " with a warning" : "", lean_string_cstr(text));
    return lean_io_result_mk_ok(lean_box(0));
}

int lgtk_win_appearance(lgtk_win_event *event) {
    if (!event) return fault("the place for the settings");
    *event = look("FAKE_LOOK");
    fprintf(stderr, "fake window: the settings of the user are asked for\n");
    return 0;
}
/* The table of the shim has 11 shapes. */
int lgtk_win_pointer(uint32_t shape) {
    if (!fake_open) return NO_WINDOW;
    if (shape > 10) return fault("a shape of the pointer that there is not");
    fprintf(stderr, "fake window: the pointer gets the shape %u\n", shape);
    return 0;
}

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
