/*
 * leanpdf_view.h — C API v2, view and chrome logic (task 11.3a2; SRC/DOC/macos-design.md §3).
 *
 * The pure viewing rules and chrome tables of the Tk viewer, for the native macOS shell:
 * zoom (quantised steps, fit and automatic zoom, the per-page pixel cap), rotation, C2
 * re-anchoring, spreads and page layout, the zoom and view-mode drop-downs, the page field,
 * the toolbar (items, enabled and visible rules), the pointer cursor, the commands, the
 * menubar and overflow menu, and the key table. Every function calls the Lean function that
 * the Tk viewer uses (LeanPdf/Shell/FfiView.lean over App/View, App/Toolbar, App/Menu), so the
 * theorems and #guards there hold for these results. Plain C: no Lean types leak through.
 *
 * Initialisation
 *   - leanpdf_init (leanpdf_core.h) must run first; then leanpdf_view_init, once, on the
 *     same (main) thread. Both are idempotent. Other threads follow leanpdf_core.h's rules
 *     (leanpdf_thread_enter / leanpdf_thread_exit). Calls before leanpdf_view_init fail
 *     (-1, or 0 / an empty result for functions that return a value directly).
 *
 * Numbers
 *   - Rationals cross exactly as leanpdf_rat {num, den} with den > 0 (zooms, page units,
 *     scaling). An input with den <= 0 is rejected (-1); a result whose numerator or
 *     denominator does not fit 64 bits is reported as an error (-1). leanpdf_rat_to_double
 *     is for display only; never feed a rounded value back as a zoom.
 *   - Zoom is pixels per page unit (1 = 72 dpi at screen scale 1). `scaling` is the screen's
 *     pixels per point (an input, never a constant: 1 for a standard display, 2 for Retina in
 *     backing pixels, whatever the shell measures).
 *   - Rotations are degrees, 0/90/180/270 (other values are rounded down to a quarter turn,
 *     modulo 360). Pixel positions and sizes are whole pixels (uint64_t).
 *
 * Ownership
 *   - Structs filled by a call own their arrays and strings (malloc'd); release each with
 *     the one leanpdf_free_* function of its type (NULL allowed; the struct is zeroed).
 *   - Functions returning `char *` return a malloc'd UTF-8 string the caller free()s.
 *   - Input pointers are borrowed for the duration of the call.
 *
 * Return values: 0 success, -1 failure (bad input, not initialised, out of memory,
 * unrepresentable result) unless stated otherwise.
 *
 * Keys are neutral: a modifier mask (LEANPDF_MOD_*) and the key's X11/Tk keysym name
 * (`o`, `plus`, `bracketleft`, `Up`, `Prior`, `F9`, `Delete`; letters in lower case except
 * `R` with Shift), plus the name shown in labels. Translating them into AppKit key
 * equivalents is the shell's job.
 */
#ifndef LEANPDF_VIEW_H
#define LEANPDF_VIEW_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/** Initialise the view module (LeanPdf.Shell.FfiView). Requires leanpdf_init first.
    0 on success; idempotent. */
int leanpdf_view_init(void);

/* ---------------------------------------------------------------- numbers */

/** An exact rational num / den, den > 0. */
typedef struct { int64_t num; int64_t den; } leanpdf_rat;
/** A page box in page units (CropBox: lower-left, upper-right). */
typedef struct { leanpdf_rat llx, lly, urx, ury; } leanpdf_rat_box;
/** A point (screen pixels or page units, as the function says). */
typedef struct { leanpdf_rat x, y; } leanpdf_rat_point;

/** num / den as a double (display only). */
double leanpdf_rat_to_double(leanpdf_rat q);

/** The view constants (App/View, App/Toolbar, App/Budget, Core/Limits). */
typedef struct {
    uint32_t margin;          /* View.margin: pixels around the content */
    uint32_t page_gap;        /* View.pageGap: pixels between pages and spread halves */
    uint32_t min_pct;         /* View.minPct: smallest zoom step, percent */
    uint32_t max_pct;         /* View.maxPct: largest zoom step, percent */
    uint32_t auto_max_pct;    /* Toolbar.autoMaxPct: Automatic Zoom's ceiling, percent */
    uint64_t page_pixels;     /* Budget.ceilings.pagePixels: per-page pixel cap (capZoom) */
    uint32_t max_page_side;   /* Limits.maxPageSide: the renderer crops longer sides */
    uint64_t max_view_pixels; /* View.maxViewPixels */
} leanpdf_view_constants;

int leanpdf_view_get_constants(leanpdf_view_constants *out);

/** The zoom steps in percent (View.zoomSteps): copies at most `cap` into `out` (may be
    NULL when cap is 0) and returns the number of steps (0 when not initialised). */
size_t leanpdf_view_zoom_steps(uint32_t *out, size_t cap);

/* ---------------------------------------------------------------- zoom */

/** View.quant: rounds down to a multiple of 1/64, at least 1/64. */
int leanpdf_view_quant(leanpdf_rat z, leanpdf_rat *out);
/** View.pctZoom: the (quantised) zoom of a percentage at screen scale `scaling`. */
int leanpdf_view_pct_zoom(uint32_t pct, leanpdf_rat scaling, leanpdf_rat *out);
/** View.zoomPct: the percentage shown for zoom `z`, rounded to the nearest integer. */
int leanpdf_view_zoom_pct(leanpdf_rat z, leanpdf_rat scaling, uint32_t *pct);
/** View.stepInZ / stepOutZ (Zoom In / Out on the effective, quantised zoom `z`; task 10.12):
    1 with `*pct` the step to go to, 0 at the end of the range (leave the zoom alone), -1 on
    error. The result's zoom is strictly larger (smaller) than `z` (theorems stepInZ_gt,
    stepOutZ_lt). */
int leanpdf_view_step_in(leanpdf_rat z, leanpdf_rat scaling, uint32_t *pct);
int leanpdf_view_step_out(leanpdf_rat z, leanpdf_rat scaling, uint32_t *pct);
/** View.fitZoom: the zoom fitting a pw × ph box (page units) into a cw × ch canvas less the
    margin (width only when `width_only`), quantised and kept in [1/16, 8]. */
int leanpdf_view_fit_zoom(bool width_only, uint32_t cw, uint32_t ch, leanpdf_rat pw,
                          leanpdf_rat ph, leanpdf_rat *out);
/** View.capZoom: `z` lowered so the page image has at most `max_pixels` pixels;
    `*lowered` says whether it was. The Tk viewer uses constants.page_pixels. */
int leanpdf_view_cap_zoom(uint64_t max_pixels, leanpdf_rat z, uint32_t rotation,
                          const leanpdf_rat_box *box, leanpdf_rat *out, bool *lowered);

/** Pixel sizes of a page box at a zoom. */
typedef struct {
    uint64_t width, height;             /* View.pixelSize: ceil of the screen size */
    uint64_t image_width, image_height; /* Clip.pageSize: as rendered, sides capped at `side` */
    bool cropped;                       /* View.cropped: a side exceeds `side` */
} leanpdf_pixel_size;

/** Pixel sizes at zoom `z`; `side` is the renderer's side cap (constants.max_page_side). */
int leanpdf_view_pixel_size(uint32_t side, leanpdf_rat z, uint32_t rotation,
                            const leanpdf_rat_box *box, leanpdf_pixel_size *out);

/* ---------------------------------------------------------------- deep zoom: tiles (16.10) */

/* A page whose whole image at the layout zoom exceeds the pixel cap (constants.page_pixels)
   is *tiled* (issue #38): it is laid out at the real zoom, its capped image (backdrop_zoom)
   may be drawn scaled up under it, and its visible part is rendered in tiles of the grid
   below. Coordinates are page-image pixels: the pixels of the page's whole, uncropped image at
   the layout zoom and rotation, origin at its top-left corner (already rotated; the same
   space as leanpdf_view_reanchor's points and the core's region render). */

/** Whether and how a page is tiled at zoom `z`. */
typedef struct {
    bool tiled;                /* View.tiled: width * height > max_pixels */
    uint64_t width, height;    /* View.pageImageSize: the uncropped page-image size */
    leanpdf_rat backdrop_zoom; /* View.backdropZoom: capZoom's zoom (z itself when untiled) */
    uint32_t tile_side;        /* View.tileSide: 512 */
} leanpdf_tiling;

/** View.tiled / pageImageSize / backdropZoom at `max_pixels` (pass constants.page_pixels). */
int leanpdf_view_tiling(uint64_t max_pixels, leanpdf_rat z, uint32_t rotation,
                        const leanpdf_rat_box *box, leanpdf_tiling *out);

/** The visible part of a page in page-image pixels; may extend past the page or miss it.
    From a viewport (vx, vy, vw, vh) in the scroll region and the page's place (x, y) laid out
    at the real zoom: { vx - x, vy - y, vw, vh } (View.pageBand), in backing pixels on a 2x
    screen when the zoom is in backing pixels. */
typedef struct { int64_t x, y, w, h; } leanpdf_band;

/** One tile: grid column and row, and its rectangle in page-image pixels (the last column
    and row are clipped to the page, so w and h may be below the side). */
typedef struct { uint32_t col, row; uint64_t x, y, w, h; } leanpdf_tile;

/** View.tilesFor: the grid tiles (side `side`, anchored at (0, 0)) of a width x height page
    image meeting `band`, clipped to the page, then a ring `ring` tiles wide around them
    (1 in both shells). Order: the visible tiles row-major, then the ring row-major. Fills
    `out` with at most `max` tiles (out may be NULL when max is 0) and returns the number of
    tiles (which may exceed max: call again with a larger buffer), or -1 on error. Lean's
    theorems: every tile lies in the page with positive area (tilesFor_inside), the tiles cover
    band ∩ page (tilesFor_covers) and are pairwise disjoint (tilesFor_disjoint), and there are
    at most (ceil(w/side) + 1 + 2 ring) * (ceil(h/side) + 1 + 2 ring) of them
    (tilesFor_length_le). A band that misses the page, or side 0, gives 0 tiles. */
int64_t leanpdf_view_tiles(uint64_t width, uint64_t height, leanpdf_band band, uint32_t side,
                           uint32_t ring, leanpdf_tile *out, size_t max);

/* ---------------------------------------------------------------- rotation, anchoring */

/** Rotation steps and the displayed size of a box. */
typedef struct {
    uint32_t cw;              /* View.rotCw: degrees after a quarter turn clockwise */
    uint32_t ccw;             /* View.rotCcw: after a quarter turn counter-clockwise */
    leanpdf_rat width, height; /* View.boxSize: displayed size in page units */
} leanpdf_rotation_info;

int leanpdf_view_rotation(uint32_t rotation, const leanpdf_rat_box *box, leanpdf_rotation_info *out);

/** View.reanchor (C2): the screen position, in the view (z2, rot2), of the page point shown
    at `q` (screen pixels relative to the page image's top-left) in the view (z, rot). With
    nothing changed it is `q` (theorem reanchor_self). Zoom about the pointer: scroll so that
    the result lies under the pointer again. */
int leanpdf_view_reanchor(leanpdf_rat z, uint32_t rot, leanpdf_rat z2, uint32_t rot2,
                          const leanpdf_rat_box *box, leanpdf_rat_point q, leanpdf_rat_point *out);

/* ---------------------------------------------------------------- view modes, spreads */

/** View.ScrollMode. */
typedef enum { LEANPDF_SCROLL_PAGE = 0, LEANPDF_SCROLL_VERTICAL = 1 } leanpdf_scroll_mode;
/** View.SpreadMode. */
typedef enum {
    LEANPDF_SPREAD_NONE = 0, LEANPDF_SPREAD_ODD = 1, LEANPDF_SPREAD_EVEN = 2
} leanpdf_spread_mode;

/** The spread of a page and the pages Next / Previous go to. */
typedef struct {
    size_t spread;       /* View.spreadOf */
    size_t spread_count; /* View.spreadCount */
    size_t next_page;    /* View.nextPage (the page itself at the end) */
    size_t prev_page;    /* View.prevPage (the page itself in the first spread) */
    size_t page_count;   /* pages in this spread (View.spreadPages), 1 or 2 (0: no such page) */
    size_t pages[2];     /* those pages, left to right before right-to-left mirroring */
} leanpdf_spread_info;

int leanpdf_view_spread(uint32_t spread, size_t n, size_t page, leanpdf_spread_info *out);

/* ---------------------------------------------------------------- zoom choices */

/** Toolbar.ZoomChoice kinds. */
typedef enum {
    LEANPDF_ZOOM_AUTO = 0, LEANPDF_ZOOM_ACTUAL = 1, LEANPDF_ZOOM_PAGE_FIT = 2,
    LEANPDF_ZOOM_PAGE_WIDTH = 3, LEANPDF_ZOOM_PERCENT = 4
} leanpdf_zoom_kind;

/** A zoom choice: `pct` is used by LEANPDF_ZOOM_PERCENT only. */
typedef struct { uint32_t kind; uint32_t pct; } leanpdf_zoom_choice;

/** One entry of the zoom drop-down. */
typedef struct { leanpdf_zoom_choice choice; char *label; char *key; } leanpdf_zoom_preset;
/** The zoom drop-down, top to bottom (Toolbar.ZoomChoice.presets). */
typedef struct { leanpdf_zoom_preset *items; size_t count; } leanpdf_zoom_presets;

int leanpdf_view_zoom_presets(leanpdf_zoom_presets *out);
void leanpdf_free_zoom_presets(leanpdf_zoom_presets *p);

/** ZoomChoice.label (e.g. "Automatic Zoom", "33%"); NULL on failure. */
char *leanpdf_view_zoom_label(leanpdf_zoom_choice c);
/** ZoomChoice.ofKey ("auto", "page-fit", "150", …): 1 found, 0 not a choice, -1 error. */
int leanpdf_view_zoom_parse(const char *key, leanpdf_zoom_choice *out);
/** ZoomChoice.zoomWith: the zoom of choice `c` for a pw × ph box in a cw × ch canvas;
    Automatic Zoom is page width when `portrait`, page fit otherwise, at most auto_max_pct. */
int leanpdf_view_zoom_with(leanpdf_zoom_choice c, uint32_t cw, uint32_t ch, leanpdf_rat scaling,
                           leanpdf_rat pw, leanpdf_rat ph, bool portrait, leanpdf_rat *out);

/* ---------------------------------------------------------------- layout */

/** A page's geometry: its CropBox and /Rotate (degrees). */
typedef struct { leanpdf_rat_box box; uint32_t rotate; } leanpdf_page_geom;

/** Layout parameters (the Tk viewer's state). */
typedef struct {
    uint32_t scroll;        /* leanpdf_scroll_mode */
    uint32_t spread;        /* leanpdf_spread_mode */
    uint32_t user_rotation; /* degrees, added to every page's /Rotate */
    leanpdf_zoom_choice zoom;
    leanpdf_rat scaling;    /* screen pixels per point */
    uint32_t canvas_w, canvas_h;
    size_t page;            /* current page: its size picks the zoom; its spread is shown in
                               the page scroll mode */
    bool rtl;               /* /Direction /R2L: spreads mirrored */
} leanpdf_layout_params;

/** A laid-out page: its rectangle in the scroll region (pixels) and render parameters.
    Since task 16.13 (issue #38) every page is laid out at the real zoom: a page whose image
    exceeds the pixel cap (constants.page_pixels) is `tiled`; its place is its whole,
    uncropped page image (leanpdf_view_tiling's width x height), its visible part is rendered
    in tiles at `zoom` (leanpdf_view_tiles, leanpdf_doc_render_region), and its whole image at
    `backdrop_zoom` (at most page_pixels pixels) may be drawn scaled up under the tiles. */
typedef struct {
    size_t page;
    uint64_t x, y, w, h;
    leanpdf_rat zoom;  /* the page's zoom (the base zoom; the tiles' zoom on a tiled page) */
    uint32_t rotation; /* render with this rotation (page /Rotate + user rotation), degrees */
    bool capped;       /* always false since 16.13 (the zoom is never lowered; see `tiled`) */
    bool cropped;      /* the renderer crops this page (never a tiled page) */
    bool tiled;        /* View.tiled at constants.page_pixels: drawn from tiles (16.13) */
    leanpdf_rat backdrop_zoom; /* View.backdropZoom: the whole-page render's zoom (16.13);
                                  `zoom` itself when the page is not tiled */
} leanpdf_place;

/** A layout: places in page order (only the shown spread in the page scroll mode). */
typedef struct {
    leanpdf_rat base_zoom;       /* the zoom choice's zoom for the current page */
    uint64_t region_w, region_h; /* the scroll region (at least the canvas) */
    leanpdf_place *places;
    size_t count;
} leanpdf_layout;

/** Lays out `n` pages as the Tk viewer does (Viewer.computeLayout over View.layoutRows,
    ZoomChoice.zoomWith, Clip.pageSize, View.mirrorPlace), at the real zoom: tiled pages
    (View.tiled, View.pageImageSize, View.backdropZoom) instead of View.capZoom (16.13). */
int leanpdf_view_layout(const leanpdf_page_geom *pages, size_t n,
                        const leanpdf_layout_params *params, leanpdf_layout *out);
void leanpdf_free_layout(leanpdf_layout *l);

/** The pages meeting a view band [top, bottom) of the scroll region. */
typedef struct {
    size_t *visible; size_t visible_count; /* View.visiblePages */
    size_t *wanted;  size_t wanted_count;  /* View.wantedPages: visible plus one each side */
} leanpdf_page_band;

int leanpdf_view_pages_in_band(const leanpdf_layout *l, uint64_t top, uint64_t bottom,
                               leanpdf_page_band *out);
void leanpdf_free_page_band(leanpdf_page_band *b);

/** The page at a point and the scroll positions that show it. */
typedef struct {
    size_t page;
    uint64_t top;    /* View.topFor: scroll top showing the page from its top */
    uint64_t bottom; /* View.bottomFor: scroll top showing the page down to its bottom */
} leanpdf_page_hit;

/** View.pageAt: the page containing scroll-region point (x, y), else the nearest one.
    1 found, 0 no pages, -1 error. `view_h` is the view height (for `bottom`). */
int leanpdf_view_page_at(const leanpdf_layout *l, uint64_t x, uint64_t y, uint64_t view_h,
                         leanpdf_page_hit *out);

/* ---------------------------------------------------------------- view-mode drop-down */

/** Toolbar.ViewChoice. */
typedef enum {
    LEANPDF_VIEW_SINGLE = 0, LEANPDF_VIEW_VERTICAL = 1, LEANPDF_VIEW_TWO = 2,
    LEANPDF_VIEW_TWO_SCROLL = 3
} leanpdf_view_choice;

/** One entry: the choice, the modes it sets (from spread mode none), label, key (also the
    Tk icon name suffix). */
typedef struct {
    uint32_t choice; uint32_t scroll; uint32_t spread; char *label; char *key;
} leanpdf_view_choice_item;
typedef struct { leanpdf_view_choice_item *items; size_t count; } leanpdf_view_choices;

int leanpdf_view_view_choices(leanpdf_view_choices *out);
void leanpdf_free_view_choices(leanpdf_view_choices *c);

/** ViewChoice.ofModes: the entry the modes show (checked in the drop-down). */
uint32_t leanpdf_view_choice_of_modes(uint32_t scroll, uint32_t spread);
/** ViewChoice.modes: the modes choosing `choice` sets when the spread mode is `spread_now`
    (a two-page choice keeps Even Spreads). */
int leanpdf_view_choice_modes(uint32_t choice, uint32_t spread_now, uint32_t *scroll,
                              uint32_t *spread);

/* ---------------------------------------------------------------- page field */

/** Toolbar.entryText / ofText: the page field's text and the label after it ("of N" or
    "(k of N)" with page labels). `labels` holds `nlabels` page labels (may be 0). */
int leanpdf_view_page_field(const char *const *labels, size_t nlabels, size_t page, size_t pages,
                            char **entry_text, char **of_text);
/** Toolbar.pageEntry: Enter in the page field. 1 valid (`*page` the page to show), 0 invalid
    (`*page` = current: revert the field), -1 error. */
int leanpdf_view_page_entry(const char *const *labels, size_t nlabels, size_t pages,
                            size_t current, const char *input, size_t *page);

/* ---------------------------------------------------------------- commands */

/** Menu.Cmd, in Menu.Cmd.all order. */
typedef enum {
    LEANPDF_CMD_OPEN_FILE, LEANPDF_CMD_SAVE, LEANPDF_CMD_SAVE_AS, LEANPDF_CMD_IMPORT_XFDF,
    LEANPDF_CMD_EXPORT_XFDF, LEANPDF_CMD_CLOSE, LEANPDF_CMD_QUIT, LEANPDF_CMD_UNDO,
    LEANPDF_CMD_REDO, LEANPDF_CMD_COPY, LEANPDF_CMD_SELECT_ALL, LEANPDF_CMD_HIGHLIGHT,
    LEANPDF_CMD_ADD_NOTE, LEANPDF_CMD_DELETE_MARK, LEANPDF_CMD_HL_TOOL, LEANPDF_CMD_SHOW_ALL,
    LEANPDF_CMD_FIND, LEANPDF_CMD_OUTLINE, LEANPDF_CMD_ZOOM_IN, LEANPDF_CMD_ZOOM_OUT,
    LEANPDF_CMD_ACTUAL_SIZE, LEANPDF_CMD_FIT_PAGE, LEANPDF_CMD_FIT_WIDTH, LEANPDF_CMD_ROTATE_CW,
    LEANPDF_CMD_ROTATE_CCW, LEANPDF_CMD_SCROLL_PAGE, LEANPDF_CMD_SCROLL_VERTICAL,
    LEANPDF_CMD_SPREAD_NONE, LEANPDF_CMD_SPREAD_ODD, LEANPDF_CMD_SPREAD_EVEN,
    LEANPDF_CMD_PREV_PAGE, LEANPDF_CMD_NEXT_PAGE, LEANPDF_CMD_FIRST_PAGE, LEANPDF_CMD_LAST_PAGE,
    LEANPDF_CMD_GOTO_PAGE, LEANPDF_CMD_BACK, LEANPDF_CMD_FORWARD, LEANPDF_CMD_ABOUT,
    LEANPDF_CMD_COUNT
} leanpdf_cmd;

/** Menu.Action (keys that are not menu commands), in Menu.Action.all order. */
typedef enum { LEANPDF_ACTION_FIND_NEXT, LEANPDF_ACTION_FIND_PREV, LEANPDF_ACTION_COUNT } leanpdf_view_action;

/** Modifier mask bits. */
enum {
    LEANPDF_MOD_COMMAND = 1, LEANPDF_MOD_SHIFT = 2, LEANPDF_MOD_OPTION = 4,
    LEANPDF_MOD_CONTROL = 8
};

/** A key: modifiers, keysym ("" = no key), the name shown in labels. */
typedef struct { uint32_t mods; char *key; char *shown; } leanpdf_key;

/** A command (or action): its enum value, constructor name ("openFile"), label, and its
    macOS accelerator (Cmd.keyOn .aqua; none for actions). */
typedef struct { uint32_t id; char *name; char *label; leanpdf_key accel; } leanpdf_command;
typedef struct { leanpdf_command *items; size_t count; } leanpdf_commands;

/** The commands, in leanpdf_cmd order. */
int leanpdf_view_commands(leanpdf_commands *out);
/** The key actions, in leanpdf_view_action order (label = Action.name). */
int leanpdf_view_actions(leanpdf_commands *out);
void leanpdf_free_commands(leanpdf_commands *c);

/** Menu.appName ("LeanPDF"), Menu.aboutCredits (the About panel's credits: the line about the
 *  app, the licence, the source and store links) and Menu.appVersion (the app's one version
 *  string, task 19.8); NULL on failure. */
char *leanpdf_view_app_name(void);
char *leanpdf_view_about_detail(void);
char *leanpdf_view_app_version(void);

/* ---------------------------------------------------------------- menus */

/** Menu entry kinds. */
typedef enum {
    LEANPDF_ENTRY_COMMAND = 0, LEANPDF_ENTRY_CHECK = 1, /* a check item (Sidebar, tools) */
    LEANPDF_ENTRY_COLORS = 2,                          /* the highlight-colour submenu */
    LEANPDF_ENTRY_SEPARATOR = 3
} leanpdf_entry_kind;

/** Radio groups (the view-mode entries: checked while the mode is on). */
typedef enum { LEANPDF_RADIO_NONE = 0, LEANPDF_RADIO_SCROLL = 1, LEANPDF_RADIO_SPREAD = 2 } leanpdf_radio;

/** A menu entry: its menu (index into menu_labels), kind, command (-1 none), macOS
    accelerator, radio group and value (the mode's key: "page", "vertical", "none", "odd",
    "even"), label. */
typedef struct {
    uint32_t menu; uint32_t kind; int32_t cmd; leanpdf_key accel;
    uint32_t radio_group; char *radio_value; char *label;
} leanpdf_menu_entry;

/** Menus and their entries, top to bottom. */
typedef struct {
    char **menu_labels; size_t menu_count;
    leanpdf_menu_entry *entries; size_t entry_count;
} leanpdf_menu_table;

/** The menubar (Menu.menubar): File, Edit, View, Go, Help. */
int leanpdf_view_menubar(leanpdf_menu_table *out);
/** The toolbar's overflow menu (Toolbar.overflow): one menu, labelled as the overflow
    button's tooltip. */
int leanpdf_view_overflow_menu(leanpdf_menu_table *out);
void leanpdf_free_menu_table(leanpdf_menu_table *t);

/** One key binding of the main window (Menu.keyTable .aqua, row by row): what it runs
    (target_kind 0 command, 1 action), the key, and whether it is from the X11 column (Ctrl
    keys the Tk viewer keeps on macOS) or the macOS column. */
typedef struct { uint32_t target_kind; uint32_t target; leanpdf_key key; bool x11; } leanpdf_key_binding;
typedef struct { leanpdf_key_binding *items; size_t count; } leanpdf_key_table;

int leanpdf_view_keys(leanpdf_key_table *out);
void leanpdf_free_key_table(leanpdf_key_table *t);

/* ---------------------------------------------------------------- toolbar */

/** Toolbar.Tool, in toolbar order. */
typedef enum {
    LEANPDF_TOOL_SELECT, LEANPDF_TOOL_HIGHLIGHT, LEANPDF_TOOL_COMMENT, LEANPDF_TOOL_TEXT,
    LEANPDF_TOOL_DRAW, LEANPDF_TOOL_IMAGE, LEANPDF_TOOL_PRINT, LEANPDF_TOOL_COUNT
} leanpdf_tool;

/** Toolbar item kinds. */
typedef enum {
    LEANPDF_ITEM_BUTTON = 0, LEANPDF_ITEM_SEPARATOR = 1, LEANPDF_ITEM_PAGE_FIELD = 2,
    LEANPDF_ITEM_ZOOM_BOX = 3, LEANPDF_ITEM_VIEW_BOX = 4
} leanpdf_item_kind;

/** Button actions. */
typedef enum {
    LEANPDF_ACT_NONE = -1, LEANPDF_ACT_COMMAND = 0, LEANPDF_ACT_TOOL = 1, LEANPDF_ACT_MORE = 2
} leanpdf_act;

/** A toolbar item: group (0 left, 1 centre, 2 right), kind, action (buttons), command or
    tool (-1 when not that action), id (the Tk path without ".bar."; "page", "zoom", "view"
    for the controls), Tk icon name, tooltip (with ⌘ glyphs). */
typedef struct {
    uint32_t group; uint32_t kind; int32_t action; int32_t cmd; int32_t tool;
    char *id; char *icon; char *tooltip;
} leanpdf_toolbar_item;
typedef struct { leanpdf_toolbar_item *items; size_t count; } leanpdf_toolbar;

/** The toolbar, left to right (Toolbar.layout). */
int leanpdf_view_toolbar(leanpdf_toolbar *out);
void leanpdf_free_toolbar(leanpdf_toolbar *t);

/** What the enabled rules look at (Menu.Ctx). */
typedef struct {
    bool has_doc; size_t page; size_t pages; bool has_sel; bool has_outline; bool has_mark;
    bool can_back; bool can_forward; bool dirty; bool can_undo; bool can_redo;
    bool on_first; bool on_last;
} leanpdf_ctx;

/** Enabled states: per command (Cmd.enabled; menus and overflow entries use their command's),
    per toolbar item (Button.enabled / Button.visible; non-buttons enabled and visible). */
typedef struct {
    bool command_enabled[LEANPDF_CMD_COUNT];
    bool *item_enabled; bool *item_visible; size_t item_count; /* leanpdf_view_toolbar order */
} leanpdf_chrome_states;

int leanpdf_view_states(const leanpdf_ctx *ctx, leanpdf_chrome_states *out);
void leanpdf_free_chrome_states(leanpdf_chrome_states *s);

/* ---------------------------------------------------------------- pointer */

/** Toolbar.Mode: the active tool. */
typedef enum {
    LEANPDF_MODE_SELECT = 0, LEANPDF_MODE_HIGHLIGHT = 1, LEANPDF_MODE_TEXT = 2, LEANPDF_MODE_DRAW = 3
} leanpdf_tool_mode;
/** Toolbar.Hit: what lies under the pointer. */
typedef enum { LEANPDF_HIT_TEXT = 0, LEANPDF_HIT_LINK = 1, LEANPDF_HIT_MARK = 2, LEANPDF_HIT_EMPTY = 3 } leanpdf_hit;
/** Cursors (Toolbar.cursorFor's Tk names: "" arrow, xterm, hand2, crosshair). */
typedef enum {
    LEANPDF_CURSOR_ARROW = 0, LEANPDF_CURSOR_IBEAM = 1, LEANPDF_CURSOR_POINTING_HAND = 2,
    LEANPDF_CURSOR_CROSSHAIR = 3
} leanpdf_cursor;

/** Toolbar.hitOf: the hit when the pointer is over a mark, a link, text (any of them). */
uint32_t leanpdf_view_hit_of(bool mark, bool link, bool text);
/** Toolbar.cursorFor: the page cursor for a mode over a hit. */
uint32_t leanpdf_view_cursor_for(uint32_t mode, uint32_t hit);
/** Toolbar.Mode.tool: the tool whose button shows pressed in a mode. */
uint32_t leanpdf_view_mode_tool(uint32_t mode);

/* ---------------------------------------------------------------- wheel (task 11.3c2) */

/** View.WheelKind: what a wheel delta counts. */
typedef enum {
    LEANPDF_WHEEL_NOTCH = 0, /* 1/120 notches */
    LEANPDF_WHEEL_LINE = 1,  /* whole lines (one notch is about one line) */
    LEANPDF_WHEEL_PIXEL = 2  /* pixels (trackpads, precise deltas) */
} leanpdf_wheel_kind;

/** View.WheelAct: what a wheel event does. */
typedef enum {
    LEANPDF_WHEEL_NONE = 0,   /* nothing yet (sub-pixel movement, a push below the threshold) */
    LEANPDF_WHEEL_SCROLL = 1, /* scroll so that the view's top (left) edge is at `*pos` */
    LEANPDF_WHEEL_NEXT = 2,   /* turn to the top of the next page (spread) */
    LEANPDF_WHEEL_PREV = 3    /* turn to the bottom of the previous page (spread) */
} leanpdf_wheel_act;

/** View.Wheel: one axis's wheel state between events. A zeroed struct is the initial state
    (a rational {0, 0} counts as 0). Keep one per axis. */
typedef struct { leanpdf_rat acc; leanpdf_rat push; uint64_t last_ms; } leanpdf_wheel;

/** One wheel event, as the Tk viewer's wheel handler: View.wheelStep with the movement of
    View.wheelPixels and the threshold of View.wheelThreshold. `delta` is signed as Tk's %D
    (positive: up / left): lines or notches, or pixels for LEANPDF_WHEEL_PIXEL. `cross` is
    true for the vertical axis in the page scroll mode (only then can a page turn).
    `now_ms` is a monotonic clock; `top`, `view` and `region` are the axis's scroll position,
    view size and scroll-region size in pixels. Writes the new state to `*out` (may alias `w`)
    and, for LEANPDF_WHEEL_SCROLL, the position to `*pos`. Returns the leanpdf_wheel_act, or
    -1 on bad input. At either end of the document the shell drops `out->acc` after a turn
    that went nowhere (the Tk viewer does). */
int leanpdf_view_wheel_step(const leanpdf_wheel *w, uint32_t kind, int64_t delta, bool cross,
                            uint64_t now_ms, uint64_t top, uint64_t view, uint64_t region,
                            leanpdf_wheel *out, uint64_t *pos);

/* ---------------------------------------------------------------- page text (task 11.3c2) */

/** Links.pageText: the page as the window title and subtitle show it, "page k/n", or
    "page L (k/n)" with page labels ("page iii (3/120)"). `labels` as for
    leanpdf_view_page_field. Malloc'd; NULL on failure. */
char *leanpdf_view_page_text(const char *const *labels, size_t nlabels, size_t page,
                             size_t pages);

/* ---------------------------------------------------------------- history (task 11.3c2) */

/** Links.Loc: a place in the document, page and scroll fractions (top-left of the view over
    the scroll region's size, exact rationals in [0, 1]). */
typedef struct { size_t page; leanpdf_rat x, y; } leanpdf_view_loc;

/** Links.History: the back and forward stacks, nearest first (at most 100 each). A zeroed
    struct is the empty history. Filled structs own their arrays (leanpdf_free_view_history). */
typedef struct {
    leanpdf_view_loc *back; size_t back_count;
    leanpdf_view_loc *fwd; size_t fwd_count;
} leanpdf_view_history;

/** History operations. */
typedef enum {
    LEANPDF_HISTORY_PUSH = 0,   /* History.push: a jump from `cur` (links, outline, page field) */
    LEANPDF_HISTORY_BACK = 1,   /* History.goBack from `cur` */
    LEANPDF_HISTORY_FORWARD = 2 /* History.goForward from `cur` */
} leanpdf_history_op;

/** Applies `op` to history `h` at the current place `cur` (theorem History.back_push: Back
    after a jump returns to where it started). 1: done, `*out` the new history and `*target`
    where to go (`cur` for PUSH); 0: nothing to go back / forward to (`*out` a copy of `h`,
    `*target` = cur); -1 on error (`*out` zeroed). `out` must not alias `h`; free the old one
    after the call. */
int leanpdf_view_history_step(uint32_t op, const leanpdf_view_history *h, leanpdf_view_loc cur,
                              leanpdf_view_history *out, leanpdf_view_loc *target);
void leanpdf_free_view_history(leanpdf_view_history *h);

/* ---------------------------------------------------------------- page → screen (11.3c2) */

/** Geom.toScreen (C2): where page point `p` (page units) is shown at zoom `z` and rotation
    `rot` (degrees) of `box`, in pixels from the page image's top-left. The shell scrolls
    there to show a destination (left / top) as the Tk viewer does. */
int leanpdf_view_to_screen(leanpdf_rat z, uint32_t rot, const leanpdf_rat_box *box,
                           leanpdf_rat_point p, leanpdf_rat_point *out);

#ifdef __cplusplus
}
#endif

#endif /* LEANPDF_VIEW_H */
