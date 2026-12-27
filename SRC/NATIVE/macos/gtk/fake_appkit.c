/* Test only (task 30.16a): a stand-in for lean-gtk's AppKit shim (c/macos/lgtk_appkit.m), so that the viewer
   for macOS can be linked and run on a system without AppKit. SRC/NATIVE/macos/gtk/fake.sh builds it.

   It has the functions of c/macos/lgtk_appkit.h with their checks of the arguments: a window that nobody sees,
   surfaces in ordinary memory (lean-gtk's own scripts/macos-fixtures/SurfaceFake.h, which also counts the calls
   that Mac.Surfaces promises not to make), and a clipboard of one text. It tells the size of the window, that
   it is there and that it has the focus, and after FAKE_CLOSE_MS milliseconds that the user wants to close it.
   What it does not have fails with ENOTSUP. It says nothing about AppKit. */
#include "SurfaceFake.h"
#include <pthread.h>
#include <stdio.h>
#include <time.h>

int lgtk_appkit_client_main(int argc, char **argv);

static uint32_t fake_w, fake_h;
static int fake_told;
static uint64_t fake_close_at;
static uint8_t *fake_text;
static size_t fake_length;

uint64_t lgtk_mac_now(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (uint64_t)t.tv_sec * 1000000000u + (uint64_t)t.tv_nsec;
}

int lgtk_mac_open(uint32_t w, uint32_t h, const uint8_t *title, size_t size, int about) {
    (void)about;
    if (!lgtk_mac_frame_size(w, h) || size > LGTK_MAC_TITLE_BYTES || (size && !title)) return EINVAL;
    if (fake_open) return EBUSY;
    fake_open = 1;
    fake_held = 1;
    fake_told = 0;
    fake_w = w;
    fake_h = h;
    const char *ms = getenv("FAKE_CLOSE_MS");
    fake_close_at = ms ? lgtk_mac_now() + strtoull(ms, NULL, 10) * 1000000u : 0;
    fprintf(stderr, "fake window: open %u x %u\n", w, h);
    return 0;
}

int lgtk_mac_close(void) {
    if (!fake_open) return EINVAL;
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
        if (fake_close_at && now >= fake_close_at) {
            fake_close_at = 0;
            *event = (lgtk_mac_event){.tag = LGTK_MAC_CLOSE_REQUEST};
            return 0;
        }
        if (ms != UINT32_MAX && now >= end) return EAGAIN;
        nanosleep(&(struct timespec){0, 1000000}, NULL);
    }
}

int lgtk_mac_record(lgtk_mac_event *event, uint32_t ms, uint8_t **action, size_t *size) {
    *action = NULL;
    *size = 0;
    return lgtk_mac_next(event, ms);
}

void lgtk_mac_wake(void) {}

int lgtk_mac_transfer(uint32_t op, uint64_t serial, uint64_t expiry, const uint8_t *data, size_t length,
                      uint32_t cap, uint8_t **out, size_t *size) {
    if (!serial || (length && !data) || op < LGTK_READ || op > LGTK_FILES || cap > LGTK_TRANSFER_CAP ||
        length > LGTK_TRANSFER_CAP - 32 || (op == LGTK_REVOKE ? cap != 0 : cap < 32)) return EINVAL;
    *out = NULL;
    *size = 0;
    if (!fake_open) return ENOTCONN;
    if (op != LGTK_READ && op != LGTK_WRITE) return ENOTSUP;
    lgtk_mac_reply reply = {0x3142504c, op, 4, 0, serial, 0};
    if (op == LGTK_WRITE) {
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
    if (reply.length) memcpy(*out + sizeof(reply), fake_text, reply.length);
    return 0;
}

int lgtk_mac_service(uint64_t revision, const lgtk_mac_group *groups, size_t count) {
    (void)revision; (void)groups; (void)count;
    return fake_open ? ENOTSUP : ENOTCONN;
}
int lgtk_mac_ax(uint64_t revision, const lgtk_ax_row *rows, size_t count) {
    (void)revision; (void)rows; (void)count;
    return fake_open ? ENOTSUP : ENOTCONN;
}
int lgtk_mac_drag_answer(int takes) { (void)takes; return ENOTSUP; }
int lgtk_mac_fullscreen(int on) { (void)on; return ENOTSUP; }
int lgtk_mac_pointer(uint32_t shape) { (void)shape; return ENOTSUP; }
int lgtk_mac_ime(uint32_t editor, int32_t x0, int32_t y0, int32_t x1, int32_t y1) {
    (void)editor; (void)x0; (void)y0; (void)x1; (void)y1;
    return ENOTSUP;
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
