/* Test only (tasks 30.16a, 30.16b): a stand-in for lean-gtk's AppKit shim (c/macos/lgtk_appkit.m), so that the viewer
   for macOS can be linked and run on a system without AppKit. SRC/NATIVE/macos/gtk/fake.sh builds it.

   It has the functions of c/macos/lgtk_appkit.h with their checks of the arguments: a window that nobody sees,
   surfaces in ordinary memory (lean-gtk's own scripts/macos-fixtures/SurfaceFake.h, which also counts the calls
   that Mac.Surfaces promises not to make), a clipboard of one text, menus, panels and files that nobody sees
   either. It tells the size of the window, that it is there and that it has the focus, and after FAKE_CLOSE_MS
   milliseconds that the user wants to close it; 20 seconds later it ends the program with 9. It
   writes to the error output what the program asks for: titles, panels, full screen, shapes of the pointer that are not the arrow.

   FAKE_PLAY is what a user does, steps with '|' between them, one every FAKE_STEP_MS milliseconds (700):
     escape         the key
     key C          Command and a letter            menu TITLE   the row whose title begins so, with the mouse
     drop PATH      a file is dropped               opened PATH  a file is opened from the Finder; several with ';'
     start PATH     the same, as the first step only: the app was started with it, and it is told before the first frame
     panel PATH     the user will choose this in the next panel; without a path he cancels it
     think          from now on he leaves a panel open, until the next step `panel`
     green          the green button: full screen on or off
     about          About in the application menu   pinch N      a pinch with a magnification of N/65536
     dark, light    the system gets this appearance
     wait
   FAKE_WATCH: the names for VoiceOver that have this text are written too, each once.
   When the appearance is asked for, it is dark with FAKE_LOOK=dark, and light otherwise. At the end the middle of the
   lowest row but one of the picture is written, which is the background of the status line. It says nothing about AppKit. */
#include "SurfaceFake.h"
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <time.h>
#include <unistd.h>

int lgtk_appkit_client_main(int argc, char **argv);

static uint32_t fake_w, fake_h;
static int fake_told;
static uint64_t fake_close_at, fake_end_at;
static uint8_t *fake_text;
static size_t fake_length;

/* Records that wait to be told. */
static lgtk_mac_event fake_queue[64];
static unsigned fake_first, fake_waiting;
static int fake_full, fake_ax_told, fake_menu_told, fake_follows;
static char fake_script[4096], *fake_step;
static uint64_t fake_step_at;
/* The files that were told last, and what the user will choose. */
static char fake_files[2048], fake_choice[1024];
static uint32_t fake_files_serial;
static uint64_t fake_panel;
static uint32_t fake_panel_op;
static int fake_panel_polls, fake_thinks;
/* The rows of the menus. */
static struct { char title[128]; uint32_t tag; int enabled; } fake_items[512];
static size_t fake_row_count;
static uint64_t fake_revision;

static void fake_name(const char *path, uint32_t kind);

static void fake_tell(lgtk_mac_event e) {
    if (fake_waiting < 64) fake_queue[(fake_first + fake_waiting++) % 64] = e;
}

uint64_t lgtk_mac_now(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (uint64_t)t.tv_sec * 1000000000u + (uint64_t)t.tv_nsec;
}

static atomic_int fake_rung; /* lgtk_mac_wake was called, and no wait has ended for it yet. */

int lgtk_mac_open(uint32_t w, uint32_t h, const uint8_t *title, size_t size, int about) {
    if (!lgtk_mac_frame_size(w, h) || size > LGTK_MAC_TITLE_BYTES || (size && !title)) return EINVAL;
    if (fake_open) return EBUSY;
    fake_open = 1;
    fake_held = 1;
    fake_told = 0;
    fake_w = w;
    fake_h = h;
    const char *ms = getenv("FAKE_CLOSE_MS");
    fake_close_at = ms ? lgtk_mac_now() + strtoull(ms, NULL, 10) * 1000000u : 0;
    const char *play = getenv("FAKE_PLAY");
    snprintf(fake_script, sizeof fake_script, "%s", play ? play : "");
    fake_step = *fake_script ? fake_script : NULL;
    fake_step_at = 0;
    fake_waiting = 0;
    if (fake_step && !strncmp(fake_step, "start ", 6)) {
        char *paths = fake_step + 6, *end = strchr(paths, '|');
        if (end) *end = 0;
        fake_step = end ? end + 1 : NULL;
        fprintf(stderr, "fake window: started with %s\n", paths);
        fake_name(paths, 2);
    }
    fake_full = 0;
    fake_panel = 0;
    fprintf(stderr, "fake window: open %u x %u%s\n", w, h, about ? ", About is told" : "");
    return 0;
}

int lgtk_mac_close(void) {
    if (!fake_open) return EINVAL;
    if (fake_layer && fake_layer->h > 1) {
        /* A surface has blue first, an image red. */
        const uint8_t *p = fake_layer->bytes + (fake_layer->h - 2) * fake_layer->stride + fake_layer->w / 2 * 4;
        int r = fake_layer->image ? 0 : 2;
        fprintf(stderr, "fake window: the lowest row is %02x%02x%02x\n", p[r], p[1], p[2 - r]);
    }
    fake_reset();
    fake_open = 0;
    fprintf(stderr, "fake window: closed after %d frames, %d of them surfaces, %d faults\n",
            fake_images + fake_shows, fake_shows, fake_faults);
    return fake_faults ? EPROTO : 0;
}

int lgtk_mac_room(uint32_t *w, uint32_t *h) { *w = 1440; *h = 800; return 0; }

int lgtk_mac_configure(const uint8_t *title, size_t size, uint32_t min_w, uint32_t min_h,
                       uint32_t max_w, uint32_t max_h) {
    if (size > LGTK_MAC_TITLE_BYTES || (size && !title) || min_w > LGTK_MAC_SIDE || min_h > LGTK_MAC_SIDE ||
        max_w > LGTK_MAC_SIDE || max_h > LGTK_MAC_SIDE) return EINVAL;
    if (!fake_open) return ENOTCONN;
    fprintf(stderr, "fake window: title \"%.*s\"\n", (int)size, (const char *)title);
    return 0;
}

static uint64_t fake_step_time(void) {
    const char *ms = getenv("FAKE_STEP_MS");
    return (ms ? strtoull(ms, NULL, 10) : 700) * 1000000u;
}

/* The files get a new number, and their names wait as URLs, one in each line, with %XX for what a URL does not have as
   it is: AppKit does so with spaces, percent signs and letters that are not ASCII. */
static void fake_name(const char *path, uint32_t kind) {
    char *out = fake_files + snprintf(fake_files, sizeof fake_files, "file://");
    for (; *path && out < fake_files + sizeof fake_files - 12; ++path)
        out += *path == ';' ? sprintf(out, "\nfile://")
             : *path <= ' ' || *path == '%' || *path > '~' ? sprintf(out, "%%%02X", (unsigned char)*path)
             : sprintf(out, "%c", *path);
    sprintf(out, "\n");
    fake_tell((lgtk_mac_event){.tag = LGTK_MAC_FILES, .code = ++fake_files_serial, .repeat = kind,
        .x = kind == 1 ? (int32_t)(fake_w * 32) : 0, .y = kind == 1 ? (int32_t)(fake_h * 32) : 0});
}

/* The appearance: dark or not, and texts of the usual size. */
static void fake_look(int dark) {
    fake_tell((lgtk_mac_event){.tag = LGTK_MAC_APPEARANCE, .code = (uint32_t)dark, .modifiers = 64});
}

/* One step of FAKE_PLAY. */
static void fake_do(char *step) {
    char *more = strchr(step, ' ');
    if (more) *more++ = 0; else more = step + strlen(step);
    int32_t x = (int32_t)(fake_w * 32), y = (int32_t)(fake_h * 32);
    fprintf(stderr, "fake window: plays %s %s\n", step, more);
    if (!strcmp(step, "key")) {
        lgtk_mac_event e = {.tag = LGTK_MAC_KEY_DOWN, .code = *more == 'o' ? 31 : *more == 's' ? 1 : 0,
                            .modifiers = 0x100000, .text_size = 1};
        e.text[0] = (uint8_t)*more;
        fake_tell(e);
    } else if (!strcmp(step, "escape")) {
        fake_tell((lgtk_mac_event){.tag = LGTK_MAC_KEY_DOWN, .code = 53, .text_size = 1, .text = {0x1b}});
        fake_tell((lgtk_mac_event){.tag = LGTK_MAC_KEY_UP, .code = 53});
    } else if (!strcmp(step, "menu")) {
        size_t i = 0;
        while (i < fake_row_count && strncmp(fake_items[i].title, more, strlen(more))) ++i;
        if (i == fake_row_count || !fake_items[i].enabled) {
            fprintf(stderr, "fake window: %s row \"%s\"\n", i == fake_row_count ? "no" : "a disabled", more);
            return;
        }
        fake_tell((lgtk_mac_event){.tag = LGTK_MAC_MENU, .code = fake_items[i].tag, .x = LGTK_CAUSE_MOUSE,
            .modifiers = (uint32_t)fake_revision, .repeat = (uint32_t)(fake_revision >> 32)});
    } else if (!strcmp(step, "drop")) {
        fake_tell((lgtk_mac_event){.tag = LGTK_MAC_DRAG, .code = 1, .x = x, .y = y});
        fake_name(more, 1);
    } else if (!strcmp(step, "opened")) fake_name(more, 2);
    else if (!strcmp(step, "panel")) {
        fake_thinks = 0;
        snprintf(fake_choice, sizeof fake_choice, "%s", more);
    } else if (!strcmp(step, "think")) fake_thinks = 1;
    else if (!strcmp(step, "green")) {
        fake_full = !fake_full;
        fake_tell((lgtk_mac_event){.tag = LGTK_MAC_FULLSCREEN, .code = (uint32_t)fake_full});
    } else if (!strcmp(step, "about")) fake_tell((lgtk_mac_event){.tag = LGTK_MAC_ABOUT});
    else if (!strcmp(step, "pinch")) {
        fake_tell((lgtk_mac_event){.tag = LGTK_MAC_ENTER, .x = x, .y = y});
        /* NSEventPhaseBegan, NSEventPhaseChanged, NSEventPhaseEnded. */
        fake_tell((lgtk_mac_event){.tag = LGTK_MAC_MAGNIFY, .code = 1, .x = x, .y = y});
        fake_tell((lgtk_mac_event){.tag = LGTK_MAC_MAGNIFY, .code = 4, .x = x, .y = y, .dx = atoi(more)});
        fake_tell((lgtk_mac_event){.tag = LGTK_MAC_MAGNIFY, .code = 8, .x = x, .y = y});
    } else if (!strcmp(step, "dark") || !strcmp(step, "light")) {
        if (fake_follows) fake_look(!strcmp(step, "dark"));
        else fprintf(stderr, "fake window: nobody asked for the appearance\n");
    } else if (strcmp(step, "wait")) fprintf(stderr, "fake window: does not know this step\n");
}

int lgtk_mac_next(lgtk_mac_event *event, uint32_t ms) {
    if (!fake_open) return ENOTCONN;
    switch (fake_told) {
    case 0:
        *event = (lgtk_mac_event){.tag = LGTK_MAC_GEOMETRY, .x = (int32_t)(fake_w * 64),
                                  .y = (int32_t)(fake_h * 64), .scale64 = 128};
        ++fake_told;
        return 0;
    case 1: *event = (lgtk_mac_event){.tag = LGTK_MAC_MAPPED}; ++fake_told; return 0;
    case 2: *event = (lgtk_mac_event){.tag = LGTK_MAC_FOCUS}; ++fake_told; return 0;
    }
    uint64_t end = lgtk_mac_now() + (uint64_t)ms * 1000000u;
    for (;;) {
        uint64_t now = lgtk_mac_now();
        if (!fake_step_at) fake_step_at = now + fake_step_time();
        if (fake_step && now >= fake_step_at && !fake_waiting) {
            char *step = fake_step, *end = strchr(step, '|');
            if (end) *end = 0;
            fake_step = end ? end + 1 : NULL;
            fake_step_at = now + fake_step_time();
            fake_do(step);
        }
        if (fake_waiting) {
            *event = fake_queue[fake_first];
            fake_first = (fake_first + 1) % 64;
            --fake_waiting;
            return 0;
        }
        if (fake_end_at && now >= fake_end_at) {
            fprintf(stderr, "fake window: the program does not close it\n");
            _exit(9);
        }
        if (fake_close_at && now >= fake_close_at) {
            fake_close_at = 0;
            fake_end_at = now + 20000000000u;
            *event = (lgtk_mac_event){.tag = LGTK_MAC_CLOSE_REQUEST};
            return 0;
        }
        if (atomic_exchange(&fake_rung, 0) || (ms != UINT32_MAX && now >= end)) return EAGAIN;
        nanosleep(&(struct timespec){0, 1000000}, NULL);
    }
}

int lgtk_mac_record(lgtk_mac_event *event, uint32_t ms, uint8_t **action, size_t *size) {
    *action = NULL;
    *size = 0;
    return lgtk_mac_next(event, ms);
}

/* As in lgtk_appkit.m: kept until a wait has ended for it, also without a window. */
void lgtk_mac_wake(void) { atomic_store(&fake_rung, 1); }

int lgtk_mac_transfer(uint32_t op, uint64_t serial, uint64_t expiry, const uint8_t *data, size_t length,
                      uint32_t cap, uint8_t **out, size_t *size) {
    if (!serial || (length && !data) || op < LGTK_READ || op > LGTK_FILES || cap > LGTK_TRANSFER_CAP ||
        length > LGTK_TRANSFER_CAP - 32 || (op == LGTK_REVOKE ? cap != 0 : cap < 32)) return EINVAL;
    *out = NULL;
    *size = 0;
    if (!fake_open) return ENOTCONN;
    lgtk_mac_reply reply = {0x3142504c, op, 4, 0, serial, 0};
    const void *text = fake_text;
    if (op == LGTK_REVOKE) {
        if (serial == fake_panel) fake_panel = 0;
        return 0;
    }
    if (op == LGTK_OPEN || op == LGTK_SAVE || op == LGTK_DIRECTORY) {
        reply.magic = 0x314e504c;
        reply.operation = op - 2;
        if (!fake_panel && lgtk_mac_now() <= expiry) {
            const uint8_t *type = memchr(data, 0, length);
            fprintf(stderr, "fake window: panel to %s \"%.*s\", type \"%.*s\"\n", op == LGTK_SAVE ? "save" : "open",
                    (int)(type ? type - data : (long)length), (const char *)data,
                    type ? (int)(data + length - type - 1) : 0, type ? (const char *)type + 1 : "");
            fake_panel = serial;
            fake_panel_op = op - 2;
            fake_panel_polls = 0;
            return 0;
        }
    } else if (op == LGTK_POLL) {
        reply.magic = 0x314e504c;
        reply.operation = fake_panel_op;
        if (serial == fake_panel) {
            /* The user thinks for a while. */
            if (fake_thinks || ++fake_panel_polls < 5) return 0;
            fake_panel = 0;
            text = fake_choice;
            reply.length = (uint32_t)strlen(fake_choice);
            reply.status = *fake_choice ? 2 : 3;
        }
    } else if (op == LGTK_FILES) {
        reply.magic = 0x3146504c;
        reply.operation = 1;
        if (serial == fake_files_serial && *fake_files) {
            text = fake_files;
            reply.length = (uint32_t)strlen(fake_files);
            reply.status = 2;
        }
    } else if (op == LGTK_WRITE) {
        if (lgtk_mac_now() <= expiry) {
            uint8_t *text = malloc(length + 1);
            if (!text) return ENOMEM;
            if (length) memcpy(text, data, length);
            free(fake_text);
            fake_text = text;
            fake_length = length;
            reply.status = 2;
        }
    } else if (fake_text && fake_length <= cap - 32) {
        reply.status = 2;
        reply.length = (uint32_t)fake_length;
    }
    *size = sizeof(reply) + reply.length;
    *out = malloc(*size);
    if (!*out) return ENOMEM;
    memcpy(*out, &reply, sizeof(reply));
    if (reply.length) memcpy(*out + sizeof(reply), text, reply.length);
    if (op == LGTK_FILES) *fake_files = 0;
    return 0;
}

int lgtk_mac_service(uint64_t revision, const lgtk_mac_group *groups, size_t count) {
    if (count && (!groups || !revision)) return EINVAL;
    if (!fake_open) return ENOTCONN;
    if (!revision) {
        const char *look = getenv("FAKE_LOOK");
        if (count || fake_follows++) return EINVAL;
        fprintf(stderr, "fake window: the appearance is asked for\n");
        fake_look(look && !strcmp(look, "dark"));
        return 0;
    }
    fake_revision = revision;
    fake_row_count = 0;
    for (size_t i = 0; i < count; ++i)
        for (size_t j = 0; j < groups[i].count && fake_row_count < 512; ++j) {
            snprintf(fake_items[fake_row_count].title, sizeof fake_items[0].title, "%s", groups[i].items[j].title);
            fake_items[fake_row_count].tag = groups[i].items[j].tag;
            fake_items[fake_row_count++].enabled = groups[i].items[j].enabled;
        }
    if (!fake_menu_told++) fprintf(stderr, "fake window: %zu menus with %zu rows\n", count, fake_row_count);
    return 0;
}

int lgtk_mac_ax(uint64_t revision, const lgtk_ax_row *rows, size_t count) {
    if (!revision || (count && !rows)) return EINVAL;
    if (!fake_open) return ENOTCONN;
    if (!fake_ax_told++) fprintf(stderr, "fake window: %zu names for VoiceOver\n", count);
    static char seen[16384];
    size_t used = strlen(seen);
    const char *watch = getenv("FAKE_WATCH");
    for (size_t i = 0; watch && i < count; ++i)
        if (rows[i].label && strstr(rows[i].label, watch) && !strstr(seen, rows[i].label) &&
            used + strlen(rows[i].label) + 2 < sizeof seen) {
            used += (size_t)snprintf(seen + used, sizeof seen - used, "%s\n", rows[i].label);
            fprintf(stderr, "fake window: name \"%s\"\n", rows[i].label);
        }
    return 0;
}

int lgtk_mac_drag_answer(int takes) {
    fprintf(stderr, "fake window: the place takes %s\n", takes ? "files" : "no files");
    return fake_open ? 0 : ENOTCONN;
}

int lgtk_mac_fullscreen(int on) {
    if (!fake_open) return ENOTCONN;
    if (on == fake_full) return EALREADY;
    fake_full = on;
    fprintf(stderr, "fake window: full screen %s\n", on ? "on" : "off");
    fake_tell((lgtk_mac_event){.tag = LGTK_MAC_FULLSCREEN, .code = (uint32_t)on});
    return 0;
}

int lgtk_mac_pointer(uint32_t shape) {
    if (shape >= LGTK_MAC_SHAPES) return EINVAL;
    if (!fake_open) return ENOTCONN;
    if (shape) fprintf(stderr, "fake window: pointer %u\n", shape);
    return 0;
}

int lgtk_mac_ime(uint32_t editor, int32_t x0, int32_t y0, int32_t x1, int32_t y1) {
    (void)editor;
    if (x0 > x1 || y0 > y1) return EINVAL;
    return fake_open ? 0 : ENOTCONN;
}

static int fake_argc, fake_status;
static char **fake_argv;

static void *fake_client(void *unused) {
    (void)unused;
    fake_status = lgtk_appkit_client_main(fake_argc, fake_argv);
    return NULL;
}

/* As the shim: the program's own main runs on a second thread with a stack of 64 MB. */
int main(int argc, char **argv) {
    pthread_attr_t attr;
    pthread_t client;
    fake_argc = argc;
    fake_argv = argv;
    if (pthread_attr_init(&attr) || pthread_attr_setstacksize(&attr, 64u << 20) ||
        pthread_create(&client, &attr, fake_client, NULL) || pthread_join(client, NULL)) return EXIT_FAILURE;
    return fake_status;
}
