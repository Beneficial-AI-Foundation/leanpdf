/*
 * leanpdf_core.h — the C API over leanpdf-core.
 *
 * v2 (task 11.3a1, the document layer over the worker; page geometry, task 11.3c1). The v1
 * calls of the 11.1 spike (leanpdf_open, the synchronous leanpdf_render, leanpdf_image_free)
 * were retired in task 11.3c1. Plain C: no Lean types leak through. Implemented in
 * leanpdf_core.c over the Lean exports of LeanPdf/Shell/Ffi.lean and LeanPdf/Shell/Ffi/ (Open, V2,
 * Flat, Sidebar); link
 * with libleanpdfffi.a (`lake build macosFfi`) and Lean's runtime libraries (SRC/NATIVE/macos/build.sh).
 * Design: SRC/DOC/macos-design.md §3 (decisions 2 and 4).
 *
 * ===== v2: documents over the confined worker =====
 *
 * Documents
 *   leanpdf_doc_open_file reads the file through the capped read (task 12.1: at most
 *   Limits.maxInputBytes + 1 bytes through a handle); leanpdf_doc_open_bytes takes a caller
 *   buffer (copied; the caller keeps its buffer). Neither parses the document in this process
 *   (task 29.12a): both start the document's worker session, one confined `worker` process per
 *   document, sent the bytes (never the path), and BLOCK until the worker has opened the document
 *   and answered with its facts (pages, sizes, labels, open settings, layers, attachments,
 *   protection, saved marks). Each of the two steps may take the deadline, so do not call them on a
 *   GUI's main thread. Every synchronous call below is answered from those facts.
 *   leanpdf_doc_open_file_async does the same open in the background and calls back like a request;
 *   leanpdf_open_cancel gives it up. Every document has its own worker, so an open that stalls
 *   delays no other.
 *   Errors of an open: the worker's sentence for a document it cannot open ("This file …"), or
 *   "cannot open: the document took too long (no answer within 20 s; its worker was stopped)" and
 *   "cannot open: the document worker stopped: …".
 *   leanpdf_doc_page_geom gives each page's CropBox as exact rationals and its /Rotate, in the
 *   leanpdf_page_geom of leanpdf_view.h (included here), ready for leanpdf_view_layout.
 *
 * The worker executable
 *   leanpdf_open_options.worker_path, else the path set by leanpdf_set_worker_path, else
 *   `worker` next to the host executable. Opening fails (error "no document worker at …")
 *   when the file does not exist.
 *
 * Reference counting
 *   An open returns a document with one reference. leanpdf_doc_retain adds one,
 *   leanpdf_doc_release drops one. The LAST release closes the document: queued requests are
 *   cancelled, a request in flight is stopped (its worker is killed), requests for the facts that
 *   have not started are cancelled — and release BLOCKS until every outstanding request's
 *   callback has been enqueued on its queue (it does not wait for the callbacks to run, so it
 *   may be called from a callback's own queue). Then the handle is freed. A callback never
 *   receives the document, so it may run after the document is gone.
 *
 * Requests (asynchronous)
 *   Every leanpdf_doc_<request> call returns a request id (> 0) and later calls its callback
 *   EXACTLY ONCE, on the caller's dispatch queue (dispatch_async_f), with
 *     LEANPDF_STATUS_OK        result non-NULL, owned by the callback: free it with the
 *                              matching leanpdf_free_* (or keep it);
 *     LEANPDF_STATUS_ERROR     `error` is the English message, result NULL;
 *     LEANPDF_STATUS_CANCELLED cancelled, superseded or the document closed; result NULL.
 *   `error` is borrowed: valid only during the callback (copy it to keep it). `context` is
 *   passed through untouched. A call with a NULL document, queue or callback returns 0 and
 *   never calls back.
 *
 *   Where they run: render, region render, page index, links, outline and an attachment's bytes
 *   go to the worker (priorities, cancel, deadline). Page labels, the attachments list and the
 *   layers panel come from the facts read at open, on a Lean task; their priority is ignored.
 *
 * Priorities (worker requests): 0 most urgent (the current page or spread, the outline),
 *   1 other visible pages and the prefetch, 2 thumbnails; oldest first among equals.
 *   leanpdf_doc_raise makes a queued request more urgent.
 *
 * Cancel: leanpdf_doc_cancel(doc, id). A queued request is dropped (CANCELLED); one in flight
 *   for more than 250 ms is stopped by killing its worker (CANCELLED; the next request starts
 *   a fresh worker). An id already delivered changes nothing.
 *
 * Worker crash or deadline: a request without an answer within the deadline, counted from before it
 *   is written to the worker
 *   (leanpdf_open_options.deadline_ms, default 20000) kills the worker and is delivered as
 *   LEANPDF_STATUS_ERROR "the document took too long (no answer within 20 s; its worker was
 *   stopped)"; a crashed worker gives "the document worker stopped: …". The next request
 *   spawns a fresh worker and sends the bytes again.
 *
 * Ownership of the structs
 *   Every result struct handed to a callback is heap-allocated and owned by the receiver,
 *   with all its arrays and strings: one leanpdf_free_<type> frees all of it (NULL allowed).
 *   Strings inside results are UTF-8, NUL-terminated (a NUL in document text becomes
 *   U+FFFD) and live as long as the struct. leanpdf_layers_state values written by
 *   leanpdf_layers_toggle live in caller storage; release their arrays with
 *   leanpdf_free_layers_state. Input pointers are borrowed for the duration of the call.
 *   Error strings from `char **error` out-parameters are malloc'd; release them with free().
 *
 * Coordinates: page space in points (PDF user space: origin at the lower left, y up), as
 *   doubles converted from the core's exact rationals (display only).
 *
 * Threads
 *   leanpdf_init runs once, on the main thread, before anything else. Any thread may then call
 *   the API: a thread that is not registered with the Lean runtime is registered on its first
 *   call and unregistered when it exits (leanpdf_thread_enter/exit remain optional).
 *   The worker session runs its own Lean task threads; completion is reported from one of them
 *   to the C shim (an @[extern] callback), which copies the result into the C structs and
 *   enqueues the caller's callback with dispatch_async_f. Callbacks therefore run outside Lean
 *   and may call the API again (e.g. submit the next request).
 *
 * Tests only
 *   leanpdf_open_options.test_stall_ms and .test_stall_on exist for SRC/NATIVE/macos/tests; an
 *   application never sets them. The in-process render and save the tests compare with are Lean
 *   exports the tests call themselves; nothing in leanpdf_*.c refers to them.
 */
#ifndef LEANPDF_CORE_H
#define LEANPDF_CORE_H

#include <stddef.h>
#include <stdbool.h>
#include <stdint.h>
#include <dispatch/dispatch.h>

#include "leanpdf_view.h" /* leanpdf_rat_box, leanpdf_page_geom */

#ifdef __cplusplus
extern "C" {
#endif

/* ----------------------------------------------------------------- common */

/** A rendered page: `height` rows of `stride` bytes, each pixel R, G, B, A (A = 255;
    white background), rows from the top. `partial`: the page or window was drawn partly, because
    its render work limit was reached (task 29.6): the pixels are what was painted until then.
    That is a result (LEANPDF_STATUS_OK), not an error; show the image with a message that says
    so, and do not ask for it again: the same request stops at the same place. */
typedef struct {
    uint8_t *rgba;
    size_t width;
    size_t height;
    size_t stride;
    bool partial;
} leanpdf_image;

/** Initialise the Lean runtime and the core's modules. 0 on success. Idempotent. */
int leanpdf_init(void);

/** Register / unregister the calling (non-main) thread with the Lean runtime. Optional
    (threads are registered on their first call). */
void leanpdf_thread_enter(void);
void leanpdf_thread_exit(void);

/* ----------------------------------------------------------------- v2: documents */

/** A document over the worker (opaque, reference counted). */
typedef struct leanpdf_document leanpdf_document;

/** A request id; 0 means "not submitted". */
typedef uint64_t leanpdf_request_id;

/** How a request ended. */
typedef enum {
    LEANPDF_STATUS_OK = 0,
    LEANPDF_STATUS_ERROR = 1,
    LEANPDF_STATUS_CANCELLED = 2
} leanpdf_status;

/** Worker priorities (lower is more urgent). */
enum {
    LEANPDF_PRIO_CURRENT = 0,
    LEANPDF_PRIO_VISIBLE = 1,
    LEANPDF_PRIO_THUMBNAIL = 2
};

/** Options of an open (NULL options: all defaults). */
typedef struct {
    /** The worker executable; NULL: leanpdf_set_worker_path's, else `worker` next to the
        host executable. */
    const char *worker_path;
    /** Request deadline in ms; 0: 20000. */
    uint32_t deadline_ms;
    /** Nonzero: strict mode, the repair path never runs (task 12.1). */
    int strict;
    /** TESTS ONLY: the worker sleeps this many ms before each request `test_stall_on` names
        (0: off). */
    uint32_t test_stall_ms;
    /** TESTS ONLY: the requests the stall applies to, comma-separated: "openDoc", "docFacts",
        "saveBuild", "strictCheck", "preview", "render", "renderRegion". NULL or "": the renders. */
    const char *test_stall_on;
} leanpdf_open_options;

/** Set the default worker executable for later opens (copied; NULL clears). 0 on success. */
int leanpdf_set_worker_path(const char *path);

/** Open the PDF at `path` (UTF-8) through the capped read. NULL on failure, `*error` set. Blocks (see
    the header comment). */
leanpdf_document *leanpdf_doc_open_file(const char *path, const leanpdf_open_options *opts,
                                        char **error);

/** Open a PDF from `len` bytes at `bytes` (copied). NULL on failure, `*error` set. Blocks (see the
    header comment). */
leanpdf_document *leanpdf_doc_open_bytes(const uint8_t *bytes, size_t len,
                                         const leanpdf_open_options *opts, char **error);

/** How leanpdf_doc_open_file_async ends: OK with `doc` (one reference, owned by the callback), ERROR
    with `error` (borrowed), or CANCELLED. */
typedef void (*leanpdf_open_fn)(void *context, leanpdf_request_id id, leanpdf_status status,
                                const char *error, leanpdf_document *doc);

/** leanpdf_doc_open_file in the background (task 29.12a): returns at once with a request id and calls
    `fn` exactly once on `queue`. `path`, `opts` and its strings are copied. 0, and no callback, for a
    NULL path, queue or callback or when out of memory. */
leanpdf_request_id leanpdf_doc_open_file_async(const char *path, const leanpdf_open_options *opts,
                                               dispatch_queue_t queue, leanpdf_open_fn fn,
                                               void *context);

/** Give up the open `id`, for example because the user opened another file. Never waits: its worker
    is killed and its callback gets CANCELLED. Called on the (serial) queue of the callback before the
    callback has run, it guarantees that the callback gets CANCELLED and no document. Nothing happens
    after the callback, or for another id. */
void leanpdf_open_cancel(leanpdf_request_id id);

/** Add a reference; returns `doc`. NULL is allowed. */
leanpdf_document *leanpdf_doc_retain(leanpdf_document *doc);

/** Drop a reference; the last one closes the document (see the header comment: cancels and
    drains pending requests, blocks until their callbacks are enqueued). NULL is allowed. */
void leanpdf_doc_release(leanpdf_document *doc);

/** Number of pages (synchronous). */
size_t leanpdf_doc_page_count(const leanpdf_document *doc);

/** Displayed size of page `page` (0-based) in points (CropBox, /Rotate applied; synchronous).
    0 on success, -1 when `page` is out of range. */
int leanpdf_doc_page_size(const leanpdf_document *doc, size_t page, double *width,
                          double *height);

/** The geometry of page `page` (0-based) for leanpdf_view_layout (synchronous, read at open):
    `out->box` is the effective CropBox in page units as exact rationals (den > 0), the box the
    renderer draws; `out->rotate` the effective /Rotate in degrees (0, 90, 180, 270). Pass the
    user's extra rotation separately (leanpdf_layout_params.user_rotation, and to
    leanpdf_doc_render as quarter turns). 0 on success; -1 when `doc` or `out` is NULL, `page`
    is out of range, or a coordinate does not fit 64 bits (`*out` zeroed). */
int leanpdf_doc_page_geom(const leanpdf_document *doc, size_t page, leanpdf_page_geom *out);

/** Nonzero when the file opened only through the repair path. */
int leanpdf_doc_is_repaired(const leanpdf_document *doc);

/** Nonzero when the file is encrypted (opened with the empty user password). */
int leanpdf_doc_is_encrypted(const leanpdf_document *doc);

/* ----------------------------------------------------------------- v2: open settings */

/** /PageMode and /NonFullScreenPageMode values (Core.Doc.OpenSettings.PageMode). */
typedef enum {
    LEANPDF_PAGE_MODE_UNSET = -1, /* the document sets none */
    LEANPDF_PAGE_MODE_USE_NONE = 0, LEANPDF_PAGE_MODE_USE_OUTLINES = 1,
    LEANPDF_PAGE_MODE_USE_THUMBS = 2, LEANPDF_PAGE_MODE_FULL_SCREEN = 3,
    LEANPDF_PAGE_MODE_USE_OC = 4, LEANPDF_PAGE_MODE_USE_ATTACHMENTS = 5
} leanpdf_page_mode;

/** The document's open settings (task 9.r8; Core.Doc.OpenSettings.read), as the Tk viewer
    applies them on every open (Viewer.applyOpenSettings; the view first resets to vertical
    scrolling, no spreads, left to right, Automatic Zoom, page 1). */
typedef struct {
    bool has_layout;      /* /PageLayout given: `scroll` and `spread` are its view modes
                             (View.modesOf); else they are the default (vertical, none) */
    uint32_t scroll;      /* leanpdf_scroll_mode */
    uint32_t spread;      /* leanpdf_spread_mode */
    bool rtl;             /* /ViewerPreferences /Direction /R2L: spreads mirrored */
    int32_t page_mode;    /* leanpdf_page_mode (/PageMode; UNSET when absent) */
    bool has_dest;        /* /OpenAction is a destination (or a GoTo) on a page of the file */
    size_t dest_page;     /* its page (0-based) */
    bool has_left, has_top; /* its left / top in page units, when it gives them */
    leanpdf_rat left, top;
    leanpdf_zoom_choice zoom; /* the zoom to open at (Toolbar.zoomChoiceOf from Automatic
                                 Zoom; Automatic Zoom without a destination) */
    bool hide_toolbar, hide_menubar, hide_window_ui, fit_window, center_window,
        display_doc_title;
    int32_t non_full_screen_mode; /* /NonFullScreenPageMode (leanpdf_page_mode) */
    char *title;          /* the window title (/DisplayDocTitle with a non-blank /Title), else
                             NULL */
    char **notes;         /* what was not honoured (Issue.message: an ignored JavaScript or URI
                             open action, an unresolved destination, a bad value, …) */
    size_t note_count;
} leanpdf_open_settings;

/** The open settings of `doc` (synchronous, from the facts read at open). 0 on success (free with leanpdf_free_open_settings), -1 on failure (`*out`
    zeroed). */
int leanpdf_doc_open_settings(const leanpdf_document *doc, leanpdf_open_settings *out);
void leanpdf_free_open_settings(leanpdf_open_settings *s);

/* ----------------------------------------------------------------- v2: result structs */

/** A page-space box (points, y up). */
typedef struct { double llx, lly, urx, ury; } leanpdf_box;

/** An optional content group (object number, generation). */
typedef struct { uint64_t num, gen; } leanpdf_oc_key;

/** A layers state: the document's groups and those that are OFF. Input to renders and the
    page index (NULL: the document's default state). */
typedef struct {
    leanpdf_oc_key *known;
    size_t known_count;
    leanpdf_oc_key *off;
    size_t off_count;
} leanpdf_layers_state;

/** One cell of a page's selection and search index (the Tk viewer's `Select.Cell`). */
typedef struct {
    const char *text;   /**< the glyph's text in reading order ("" for an overprinted duplicate) */
    const char *sep;    /**< the separator the layout puts before it ("", " " or "\n") */
    leanpdf_box box;    /**< page-space box */
    size_t line;        /**< index of its line (into `line_dirs`) */
    int hidden;         /**< nonzero: the page does not paint it (Tr 3 / Tr 7) */
} leanpdf_cell;

/** A page's selection and search index (the worker's `pageIndex` answer). */
typedef struct {
    leanpdf_cell *cells;
    size_t cell_count;
    uint32_t *line_dirs;   /**< per line: baseline direction in quarter turns (0–3) */
    size_t line_count;
    char *strings_;        /**< internal: the string storage */
} leanpdf_page_index;

/** What activating a link or an outline item does. */
typedef enum {
    LEANPDF_ACTION_GOTO = 0,        /**< page, optional left/top */
    LEANPDF_ACTION_URI = 1,         /**< text: the address as shown (percent-encoded) */
    LEANPDF_ACTION_BAD_PAGE = 2,    /**< a destination whose page is not in the document */
    LEANPDF_ACTION_UNRESOLVED = 3,  /**< text: a named destination that was not found */
    LEANPDF_ACTION_OTHER = 4,       /**< text: another action type (never followed) */
    LEANPDF_ACTION_NONE = 5
} leanpdf_action_kind;

/** An action. */
typedef struct {
    leanpdf_action_kind kind;
    size_t page;          /**< GOTO: 0-based page */
    int has_left;         /**< GOTO: `left` is given (page-space x of the left edge) */
    double left;
    int has_top;          /**< GOTO: `top` is given (page-space y of the top edge) */
    double top;
    const char *text;     /**< URI / UNRESOLVED / OTHER; "" otherwise */
} leanpdf_action;

/** A link of a page (the Tk viewer's `Links.Link`). */
typedef struct { leanpdf_box box; leanpdf_action action; } leanpdf_link;

/** A page's links. */
typedef struct {
    leanpdf_link *links;
    size_t count;
    char *strings_;
} leanpdf_link_list;

/** An outline row (preorder; each depth at most one more than the previous row's). */
typedef struct {
    const char *title;
    size_t depth;
    int is_open;          /**< starts expanded (/Count > 0) */
    leanpdf_action action;
} leanpdf_outline_item;

/** The outline. */
typedef struct {
    leanpdf_outline_item *items;
    size_t count;
    char *strings_;
} leanpdf_outline;

/** Page labels, one per page ("" where the document gives the page no label). */
typedef struct {
    const char **labels;
    size_t count;
    char *strings_;
} leanpdf_label_list;

/** One attachment (Core.Doc.Attachments; nothing is decoded to list it). */
typedef struct {
    const char *name;          /**< display name */
    const char *file_name;     /**< default file name for saving */
    const char *description;   /**< NULL when absent */
    int has_size;
    uint64_t size;             /**< the listed size (/Params /Size, /DL, or stored unfiltered) */
    const char *mime;          /**< NULL when absent */
    const char *created;       /**< NULL when absent (PDF date string) */
    const char *modified;      /**< NULL when absent */
    int has_page;
    size_t page;               /**< page of its (first) file attachment annotation */
    int in_tree;               /**< from the /EmbeddedFiles name tree */
    int problem;               /**< 0 none; 1 not embedded; 2 bad /EF; 3 not a stream */
    const char *problem_text;  /**< "" when problem == 0 */
    /* task 11.3d2: what the attachments panel shows before decoding anything */
    const char *size_text;     /**< the size column (Attach.sizeColumn: "1.5 KB", "?", "—") */
    const char *tooltip;       /**< the row's tooltip (Attach.tooltip; "" when nothing to say) */
    int has_stream;            /**< it has an embedded file stream */
} leanpdf_attachment;

/** A file attachment annotation's icon. */
typedef struct {
    size_t page;
    leanpdf_box rect;
    size_t entry;              /**< index into `items` */
} leanpdf_attachment_icon;

/** The document's attachments. */
typedef struct {
    leanpdf_attachment *items;
    size_t count;
    leanpdf_attachment_icon *icons;
    size_t icon_count;
    int truncated;             /**< entries beyond the cap were dropped */
    size_t warnings;           /**< problems skipped */
    char *strings_;
} leanpdf_attachment_list;

/** Bytes (an attachment's decoded content). */
typedef struct {
    uint8_t *data;
    size_t len;
} leanpdf_bytes;

/** A copy of the bytes the document was opened from (the capped read's, or the buffer given to
    leanpdf_doc_open_bytes). NULL when `doc` is NULL or out of memory; free with
    leanpdf_free_bytes. */
leanpdf_bytes *leanpdf_doc_bytes(const leanpdf_document *doc);

/** How many bytes that is (0 for NULL), without the copy: the changed-on-disk check
    (leanpdf_marks_disk_state) reads at most one byte more. */
size_t leanpdf_doc_byte_count(const leanpdf_document *doc);

/** A row of the layers panel (the Tk viewer's `Sidebar.layerRows`). */
typedef struct {
    size_t depth;
    const char *label;
    int has_group;          /**< 0 for a heading */
    leanpdf_oc_key group;
    int italic;             /**< the "Additional Layers" heading */
    int locked;             /**< the checkbox is disabled */
    int on;                 /**< checked in `initial` */
} leanpdf_layer_row;

/** The layers panel and the document's default state (no optional content: no rows, an
    empty state). */
typedef struct {
    leanpdf_layer_row *rows;
    size_t count;
    leanpdf_layers_state initial;
    char *strings_;
} leanpdf_layers;

/* ----------------------------------------------------------------- v2: callbacks */

typedef void (*leanpdf_render_fn)(void *context, leanpdf_request_id id, leanpdf_status status,
                                  const char *error, leanpdf_image *image);
typedef void (*leanpdf_page_index_fn)(void *context, leanpdf_request_id id,
                                      leanpdf_status status, const char *error,
                                      leanpdf_page_index *index);
typedef void (*leanpdf_links_fn)(void *context, leanpdf_request_id id, leanpdf_status status,
                                 const char *error, leanpdf_link_list *links);
typedef void (*leanpdf_outline_fn)(void *context, leanpdf_request_id id, leanpdf_status status,
                                   const char *error, leanpdf_outline *outline);
typedef void (*leanpdf_labels_fn)(void *context, leanpdf_request_id id, leanpdf_status status,
                                  const char *error, leanpdf_label_list *labels);
typedef void (*leanpdf_attachments_fn)(void *context, leanpdf_request_id id,
                                       leanpdf_status status, const char *error,
                                       leanpdf_attachment_list *attachments);
typedef void (*leanpdf_bytes_fn)(void *context, leanpdf_request_id id, leanpdf_status status,
                                 const char *error, leanpdf_bytes *bytes);
typedef void (*leanpdf_layers_fn)(void *context, leanpdf_request_id id, leanpdf_status status,
                                  const char *error, leanpdf_layers *layers);

/* ----------------------------------------------------------------- v2: requests */

/** Render `page` at `zoom_num / zoom_den` pixels per point with an extra clockwise
    `rotation` (quarter turns, 0–3) under `layers` (NULL: the default state). Worker. */
leanpdf_request_id leanpdf_doc_render(leanpdf_document *doc, size_t page, uint32_t zoom_num,
                                      uint32_t zoom_den, unsigned rotation,
                                      const leanpdf_layers_state *layers, int priority,
                                      dispatch_queue_t queue, leanpdf_render_fn fn,
                                      void *context);

/** Render the window (x, y, w, h) of `page` at `zoom_num / zoom_den` pixels per point with an
    extra clockwise `rotation` (quarter turns, 0–3) under `layers` (NULL: the default state).
    Worker (task 16.11, issue #38: deep zoom by tiles).

    Coordinates are page-image pixels: the pixels of the page's whole, uncropped image at that
    zoom and rotation, origin at its top-left corner — the space of leanpdf_view_tiling and
    leanpdf_view_tiles (leanpdf_view.h). Pass the zoom and rotation the tiling was computed
    for, and a tile's x, y, w, h as they are: the image delivered is exactly that tile, w x h
    pixels, equal to the same crop of leanpdf_doc_render's whole page (no 16384-pixel side
    cap applies to a window; the core's suite region-render checks the equality).

    It answers through the same leanpdf_render_fn as leanpdf_doc_render, with the same
    priorities, leanpdf_doc_cancel, leanpdf_doc_raise and deadline. The worker keeps the last
    prepared page (page, zoom, rotation, layers), so the tiles of one view are prepared once;
    submit a view's tiles together and cancel those that leave it. Errors
    (LEANPDF_STATUS_ERROR): an empty window or one of more than 2^20 pixels (four 512 x 512
    tiles) is refused without being queued; a window past the page image, a bad page, zoom or
    rotation is refused by the worker. */
leanpdf_request_id leanpdf_doc_render_region(leanpdf_document *doc, size_t page,
                                             uint32_t zoom_num, uint32_t zoom_den,
                                             unsigned rotation, uint64_t x, uint64_t y,
                                             uint64_t w, uint64_t h,
                                             const leanpdf_layers_state *layers, int priority,
                                             dispatch_queue_t queue, leanpdf_render_fn fn,
                                             void *context);

/** The selection and search index of `page` under `layers` (NULL: default). Worker. */
leanpdf_request_id leanpdf_doc_page_index(leanpdf_document *doc, size_t page,
                                          const leanpdf_layers_state *layers, int priority,
                                          dispatch_queue_t queue, leanpdf_page_index_fn fn,
                                          void *context);

/** The links of `page`. Worker. */
leanpdf_request_id leanpdf_doc_links(leanpdf_document *doc, size_t page, int priority,
                                     dispatch_queue_t queue, leanpdf_links_fn fn,
                                     void *context);

/** The outline. Worker. */
leanpdf_request_id leanpdf_doc_outline(leanpdf_document *doc, int priority,
                                       dispatch_queue_t queue, leanpdf_outline_fn fn,
                                       void *context);

/** The page labels. From the facts read at open. */
leanpdf_request_id leanpdf_doc_page_labels(leanpdf_document *doc, dispatch_queue_t queue,
                                           leanpdf_labels_fn fn, void *context);

/** The attachments (listed, none decoded). From the facts read at open. */
leanpdf_request_id leanpdf_doc_attachments(leanpdf_document *doc, dispatch_queue_t queue,
                                           leanpdf_attachments_fn fn, void *context);

/** The decoded bytes of attachment `index` (of leanpdf_doc_attachments' list). Worker. */
leanpdf_request_id leanpdf_doc_attachment_bytes(leanpdf_document *doc, size_t index,
                                                dispatch_queue_t queue, leanpdf_bytes_fn fn,
                                                void *context);

/** The layers panel (optional content groups) and the default layers state. From
    the facts read at open. */
leanpdf_request_id leanpdf_doc_layers(leanpdf_document *doc, dispatch_queue_t queue,
                                      leanpdf_layers_fn fn, void *context);

/** Cancel request `id` (see the header comment). */
void leanpdf_doc_cancel(leanpdf_document *doc, leanpdf_request_id id);

/** Make queued worker request `id` more urgent (`priority` below its current one). */
void leanpdf_doc_raise(leanpdf_document *doc, leanpdf_request_id id, int priority);

/** Toggle row `row` of the layers panel in state `current` (NULL: the default state), with
    the panel's rules (radio-button groups, locked groups unchanged, headings inert). Writes
    the new state to `*out` (caller storage; free with leanpdf_free_layers_state).
    Synchronous. 0 on success, -1 on failure (`*error` set, `*out` zeroed). */
int leanpdf_layers_toggle(leanpdf_document *doc, const leanpdf_layers_state *current,
                          size_t row, leanpdf_layers_state *out, char **error);

/* ----------------------------------------------------------------- v2: the sidebar (11.3d2) */

/* The sidebar's rules (App.Sidebar, App.Attach, Viewer.identityLine; LeanPdf/Shell/Ffi/Sidebar.lean).
 * Pure and synchronous, any thread after leanpdf_init. */

/** A sidebar panel (Sidebar.panels order). */
typedef enum {
    LEANPDF_PANEL_THUMBNAILS = 0, LEANPDF_PANEL_OUTLINE = 1, LEANPDF_PANEL_ATTACHMENTS = 2,
    LEANPDF_PANEL_LAYERS = 3, LEANPDF_PANEL_NONE = 4 /* the sidebar stays closed */
} leanpdf_panel;

/** What a document has (Sidebar.Content). */
typedef struct {
    bool has_outline;
    bool has_attachments;
    bool has_layers;
} leanpdf_sidebar_content;

/** The panel the sidebar opens with on load (Sidebar.onLoad) for `page_mode`
    (leanpdf_page_mode, UNSET for none); LEANPDF_PANEL_NONE: closed. */
leanpdf_panel leanpdf_sidebar_on_load(int32_t page_mode, leanpdf_sidebar_content c);

/** Whether `panel`'s switcher button shows (Sidebar.Panel.available, Sidebar.buttons). */
bool leanpdf_sidebar_available(leanpdf_panel panel, leanpdf_sidebar_content c);

/** The panel the sidebar toggle opens (Sidebar.pick): `last` while available, else the outline,
    else the thumbnails. */
leanpdf_panel leanpdf_sidebar_pick(leanpdf_panel last, leanpdf_sidebar_content c);

/** The thumbnail constants (Sidebar.thumbW, thumbTop, thumbLabelH, thumbGap, thumbMargin,
    thumbBudget), in pixels at 1x and counts. */
typedef struct {
    uint32_t width, top, label_h, gap, margin, budget;
} leanpdf_thumb_constants;
int leanpdf_sidebar_constants(leanpdf_thumb_constants *out);

/** A page's thumbnail (the Tk viewer's pageSizeRot / Sidebar.thumbSize / thumbZoom): its size
    in pixels at 1x (`width` x `height`) and the zoom that renders it (pixels per point at 1x,
    thumbW / the rotated page width, `zoom_num / zoom_den`), with the user's extra rotation in
    quarter turns (0-3). 0 on success, -1 for a page out of range or a bad rotation (`*out`
    zeroed). */
typedef struct {
    uint32_t width, height;
    uint64_t zoom_num, zoom_den;
} leanpdf_thumb;
int leanpdf_doc_thumb(const leanpdf_document *doc, size_t page, unsigned rotation,
                      leanpdf_thumb *out);

/** The scale at which a thumbnail image of `w` x `h` pixels is rendered: 0 full, 1 half,
    2 quarter, 3 eighth zoom (task 12.3b's rule: thumbBudget such images fit the 32 MiB
    thumbnail reserve). */
unsigned leanpdf_sidebar_thumb_scale(size_t w, size_t h);

/** The thumbnails laid out top to bottom (Sidebar.thumbLayout) from their `heights` (each
    `width` wide; pixels at 1x): `ys` (caller storage for `n`) receives each image's top, `*total`
    the panel's height. 0 on success. */
int leanpdf_sidebar_thumb_layout(const uint32_t *heights, size_t n, uint32_t width, uint64_t *ys,
                                 uint64_t *total);

/** The thumbnails to render for the visible band [top, bottom) of a panel laid out by
    Sidebar.thumbLayout from `heights` (each `width` wide; pixels at 1x): Sidebar.thumbsWanted
    with thumbMargin, nearest the band's middle first. `*out` is malloc'd (free()), NULL when
    empty. 0 on success. */
int leanpdf_sidebar_thumbs_wanted(const uint32_t *heights, size_t n, uint32_t width,
                                  uint64_t top, uint64_t bottom, size_t **out, size_t *count);

/** The thumbnails to drop (Sidebar.thumbEvict with thumbBudget) of `held` given `wanted` and
    the centre page, farthest first. `*out` malloc'd (free()), NULL when empty. 0 on success. */
int leanpdf_sidebar_thumb_evict(const size_t *held, size_t nheld, const size_t *wanted,
                                size_t nwanted, size_t center, size_t **out, size_t *count);

/** A row of an outline tree (Sidebar.rows, Sidebar.initialOpen). */
typedef struct {
    int64_t parent;       /**< the parent row, -1 for none */
    bool has_kids;        /**< it has children (a disclosure triangle) */
    bool open;            /**< it starts expanded */
} leanpdf_tree_row;

/** The tree of `n` entries given by their depths (each at most one more than the previous
    row's) and whether each starts open; `out` is caller storage for `n` rows. 0 on success. */
int leanpdf_sidebar_tree(const size_t *depths, const bool *open, size_t n,
                         leanpdf_tree_row *out);

/** Why `name` cannot take a saved attachment (Attach.targetProblem: a folder, the opened
    document, a read-only file, a folder that is not writable); NULL when it can. malloc'd. */
char *leanpdf_attachment_target_problem(const char *name, bool is_dir, bool exists,
                                        bool file_writable, bool dir_writable, bool opened);

/** The size column of an attachment after it was decoded for saving (Attach.sizeColumn with
    the outcome: its decoded size when `ok`, "error" otherwise; the listed size first).
    malloc'd. */
char *leanpdf_attachment_size_after(const leanpdf_attachment *a, bool ok, uint64_t decoded);

/** What an outline item's action does, in words (Links.describe with the page labels and the
    page count): the status text of an item that is not followed. malloc'd. */
char *leanpdf_action_describe(const leanpdf_action *a, const char *const *labels, size_t nlabels,
                              size_t pages);

/** The trusted identity line (task 12.5, Viewer.identityLine): "LeanPDF is showing NAME (PATH)
    - this line is drawn by LeanPDF, never by the document", with controls and bidi overrides
    blanked; `path` NULL: no document. Never the document's /Title. malloc'd. */
char *leanpdf_identity_line(const char *path, bool in_memory);

/* ----------------------------------------------------------------- v2: frees */

/** Free a rendered image delivered to a callback (buffer and struct). NULL is allowed. */
void leanpdf_free_image(leanpdf_image *image);
void leanpdf_free_page_index(leanpdf_page_index *index);
void leanpdf_free_links(leanpdf_link_list *links);
void leanpdf_free_outline(leanpdf_outline *outline);
void leanpdf_free_labels(leanpdf_label_list *labels);
void leanpdf_free_attachments(leanpdf_attachment_list *attachments);
void leanpdf_free_bytes(leanpdf_bytes *bytes);
void leanpdf_free_layers(leanpdf_layers *layers);
/** Free the arrays of a layers state in caller storage and zero it. NULL is allowed. */
void leanpdf_free_layers_state(leanpdf_layers_state *state);

#ifdef __cplusplus
}
#endif

#endif /* LEANPDF_CORE_H */
