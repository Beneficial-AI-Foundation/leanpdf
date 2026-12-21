/*
 * view_test.c — checks of the view/chrome C API (leanpdf_view.h, task 11.3a2) against values
 * the Lean side also checks (#guards in LeanPdf/Shell/App/View.lean, Toolbar.lean, Menu.lean
 * and LeanPdf/Shell/FfiView.lean). Prints one line per failed check and a summary; exit
 * status 0 when everything passed. Built and run by SRC/NATIVE/macos/tests/run_view.sh.
 */
#include "leanpdf_core.h"
#include "leanpdf_view.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int checks = 0, failures = 0;

#define CHECK(cond) do { checks++; if (!(cond)) { failures++; \
    fprintf(stderr, "FAIL %s:%d: %s\n", __FILE__, __LINE__, #cond); } } while (0)

static leanpdf_rat R(int64_t n, int64_t d) { leanpdf_rat q = { n, d }; return q; }
static int req(leanpdf_rat a, int64_t n, int64_t d) { return a.num == n && a.den == d; }
static leanpdf_rat_box box(int64_t w, int64_t h) {
    leanpdf_rat_box b = { R(0, 1), R(0, 1), R(w, 1), R(h, 1) };
    return b;
}

static void test_zoom(void) {
    leanpdf_rat z;
    /* View.lean: quant (4/3) = 85/64, quant 0 = 1/64. */
    CHECK(leanpdf_view_quant(R(4, 3), &z) == 0 && req(z, 85, 64));
    CHECK(leanpdf_view_quant(R(0, 1), &z) == 0 && req(z, 1, 64));
    CHECK(leanpdf_view_quant(R(1, 0), &z) == -1); /* den 0 rejected */
    /* The 10.11 collision at tk scaling 1.334 (View.lean #guards). */
    leanpdf_rat s = R(1334, 1000);
    CHECK(leanpdf_view_pct_zoom(125, s, &z) == 0 && req(z, 53, 32)); /* 106/64 */
    uint32_t pct = 0;
    CHECK(leanpdf_view_zoom_pct(R(106, 64), s, &pct) == 0 && pct == 124);
    CHECK(leanpdf_view_step_in(R(106, 64), s, &pct) == 1 && pct == 150);
    leanpdf_rat z150;
    CHECK(leanpdf_view_pct_zoom(150, s, &z150) == 0);
    CHECK(leanpdf_view_step_out(z150, s, &pct) == 1 && pct == 125);
    CHECK(leanpdf_view_step_in(R(1, 1), R(1, 1), &pct) == 1 && pct == 125);
    CHECK(leanpdf_view_step_out(R(1, 1), R(1, 1), &pct) == 1 && pct == 75);
    CHECK(leanpdf_view_step_in(R(9, 1), R(1, 1), &pct) == 0);
    CHECK(leanpdf_view_step_out(R(1, 64), R(1, 1), &pct) == 0);
    /* fitZoom #guards. */
    CHECK(leanpdf_view_fit_zoom(true, 216, 216, R(100, 1), R(200, 1), &z) == 0 && req(z, 2, 1));
    CHECK(leanpdf_view_fit_zoom(false, 216, 216, R(100, 1), R(200, 1), &z) == 0 && req(z, 1, 1));
    CHECK(leanpdf_view_fit_zoom(false, 100, 100, R(10000, 1), R(10000, 1), &z) == 0 &&
          req(z, 1, 16));
    /* capZoom #guards. */
    leanpdf_rat_box b100 = box(100, 100);
    bool lowered = true;
    CHECK(leanpdf_view_cap_zoom(10000, R(1, 1), 0, &b100, &z, &lowered) == 0 && req(z, 1, 1) &&
          !lowered);
    CHECK(leanpdf_view_cap_zoom(2500, R(1, 1), 0, &b100, &z, &lowered) == 0 && lowered);
    leanpdf_pixel_size px;
    CHECK(leanpdf_view_pixel_size(16384, z, 0, &b100, &px) == 0 &&
          px.width * px.height <= 2500 && px.width * px.height >= 2000);
    leanpdf_rat_box tall = box(100, 20000);
    CHECK(leanpdf_view_pixel_size(16384, R(1, 1), 0, &tall, &px) == 0 && px.cropped &&
          px.image_height == 16384 && px.height == 20000);
    uint32_t steps[32];
    size_t n = leanpdf_view_zoom_steps(steps, 32);
    CHECK(n == 13 && steps[0] == 25 && steps[12] == 800);
    leanpdf_view_constants c;
    CHECK(leanpdf_view_get_constants(&c) == 0 && c.margin == 8 && c.page_gap == 10 &&
          c.min_pct == 25 && c.max_pct == 800 && c.auto_max_pct == 125 &&
          c.page_pixels == 10485760 && c.max_page_side == 16384 &&
          c.max_view_pixels == (1u << 26));
}

static void test_rotation(void) {
    leanpdf_rat_box letter = box(612, 792);
    leanpdf_rotation_info ri;
    CHECK(leanpdf_view_rotation(270, &letter, &ri) == 0 && ri.cw == 0 && ri.ccw == 180 &&
          req(ri.width, 792, 1) && req(ri.height, 612, 1));
    CHECK(leanpdf_view_rotation(90, &letter, &ri) == 0 && ri.cw == 180 && ri.ccw == 0);
    /* View.lean: reanchor 1 .r0 2 .r90 Letter (306, 396) = (792, 612); (100, 50) → (200, 100). */
    leanpdf_rat_point q = { R(306, 1), R(396, 1) }, p;
    CHECK(leanpdf_view_reanchor(R(1, 1), 0, R(2, 1), 90, &letter, q, &p) == 0 &&
          req(p.x, 792, 1) && req(p.y, 612, 1));
    leanpdf_rat_point q2 = { R(100, 1), R(50, 1) };
    CHECK(leanpdf_view_reanchor(R(1, 1), 0, R(2, 1), 0, &letter, q2, &p) == 0 &&
          req(p.x, 200, 1) && req(p.y, 100, 1));
    /* reanchor_self: nothing changed, the point stays. */
    leanpdf_rat_point q3 = { R(7, 3), R(-5, 2) };
    CHECK(leanpdf_view_reanchor(R(85, 64), 180, R(85, 64), 180, &letter, q3, &p) == 0 &&
          req(p.x, 7, 3) && req(p.y, -5, 2));
}

static void test_spreads_layout(void) {
    /* View.lean: nextPage .odd 5 = [2, 2, 4, 4, 4]; prevPage .even = [0, 0, 0, 1, 1];
       spreads .even 5 = [[0], [1, 2], [3, 4]]. */
    const size_t next_odd[5] = { 2, 2, 4, 4, 4 }, prev_even[5] = { 0, 0, 0, 1, 1 };
    leanpdf_spread_info si;
    for (size_t pg = 0; pg < 5; pg++) {
        CHECK(leanpdf_view_spread(LEANPDF_SPREAD_ODD, 5, pg, &si) == 0 && si.next_page == next_odd[pg]);
        CHECK(leanpdf_view_spread(LEANPDF_SPREAD_EVEN, 5, pg, &si) == 0 && si.prev_page == prev_even[pg]);
    }
    CHECK(leanpdf_view_spread(LEANPDF_SPREAD_EVEN, 5, 2, &si) == 0 && si.spread == 1 &&
          si.spread_count == 3 && si.page_count == 2 && si.pages[0] == 1 && si.pages[1] == 2);
    CHECK(leanpdf_view_spread(LEANPDF_SPREAD_EVEN, 5, 0, &si) == 0 && si.page_count == 1 &&
          si.pages[0] == 0);

    /* Four 100 × 200 pages at 100 % in a 300 × 300 canvas, vertical (FfiView.lean #guard and
       View.lean's layoutRows / visiblePages / wantedPages / pageAt / topFor #guards). */
    leanpdf_page_geom pages[4];
    for (int i = 0; i < 4; i++) { pages[i].box = box(100, 200); pages[i].rotate = 0; }
    leanpdf_layout_params lp = { LEANPDF_SCROLL_VERTICAL, LEANPDF_SPREAD_NONE, 0,
                                 { LEANPDF_ZOOM_PERCENT, 100 }, R(1, 1), 300, 300, 0, false };
    leanpdf_layout l;
    CHECK(leanpdf_view_layout(pages, 4, &lp, &l) == 0);
    CHECK(l.count == 4 && req(l.base_zoom, 1, 1) && l.region_w == 300 && l.region_h == 846);
    const uint64_t ys[4] = { 8, 218, 428, 638 };
    for (size_t i = 0; i < l.count && i < 4; i++)
        CHECK(l.places[i].page == i && l.places[i].x == 100 && l.places[i].y == ys[i] &&
              l.places[i].w == 100 && l.places[i].h == 200 && req(l.places[i].zoom, 1, 1) &&
              !l.places[i].capped && !l.places[i].cropped);
    leanpdf_page_band band;
    CHECK(leanpdf_view_pages_in_band(&l, 0, 300, &band) == 0 && band.visible_count == 2 &&
          band.visible[0] == 0 && band.visible[1] == 1 && band.wanted_count == 3 &&
          band.wanted[2] == 2);
    leanpdf_free_page_band(&band);
    CHECK(leanpdf_view_pages_in_band(&l, 400, 600, &band) == 0 && band.visible_count == 2 &&
          band.visible[0] == 1 && band.wanted_count == 4);
    leanpdf_free_page_band(&band);
    leanpdf_page_hit hit;
    CHECK(leanpdf_view_page_at(&l, 150, 300, 300, &hit) == 1 && hit.page == 1);
    CHECK(leanpdf_view_page_at(&l, 0, 9999, 300, &hit) == 1 && hit.page == 3);
    CHECK(leanpdf_view_page_at(&l, 150, 430, 300, &hit) == 1 && hit.page == 2 &&
          hit.top == 420 && hit.bottom == 336);
    leanpdf_free_layout(&l);
    CHECK(l.places == NULL && l.count == 0);

    /* Page scroll mode, odd spreads: only the current spread (pages 2|3 of 5). */
    leanpdf_page_geom five[5];
    for (int i = 0; i < 5; i++) { five[i].box = box(100, 200); five[i].rotate = 0; }
    lp.scroll = LEANPDF_SCROLL_PAGE; lp.spread = LEANPDF_SPREAD_ODD; lp.page = 2;
    CHECK(leanpdf_view_layout(five, 5, &lp, &l) == 0 && l.count == 2 &&
          l.places[0].page == 2 && l.places[1].page == 3 && l.places[0].x < l.places[1].x);
    leanpdf_free_layout(&l);
    lp.rtl = true; /* right-to-left: the first page of the spread on the right */
    CHECK(leanpdf_view_layout(five, 5, &lp, &l) == 0 && l.count == 2 &&
          l.places[0].page == 2 && l.places[0].x > l.places[1].x);
    leanpdf_free_layout(&l);

    /* Automatic Zoom on a Letter page in a wide window: 125 % at 4/3 (Toolbar.lean #guard). */
    leanpdf_page_geom letter = { box(612, 792), 0 };
    leanpdf_layout_params la = { LEANPDF_SCROLL_VERTICAL, LEANPDF_SPREAD_NONE, 0,
                                 { LEANPDF_ZOOM_AUTO, 0 }, R(4, 3), 1900, 900, 0, false };
    leanpdf_rat z125;
    CHECK(leanpdf_view_pct_zoom(125, R(4, 3), &z125) == 0);
    CHECK(leanpdf_view_layout(&letter, 1, &la, &l) == 0 && l.count == 1 &&
          l.base_zoom.num == z125.num && l.base_zoom.den == z125.den &&
          l.places[0].rotation == 0);
    leanpdf_free_layout(&l);
    letter.rotate = 90; la.user_rotation = 90;
    CHECK(leanpdf_view_layout(&letter, 1, &la, &l) == 0 && l.count == 1 &&
          l.places[0].rotation == 180);
    leanpdf_free_layout(&l);
    CHECK(leanpdf_view_layout(NULL, 0, &la, &l) == 0 && l.count == 0);
    leanpdf_free_layout(&l);

    /* Deep zoom (task 16.13, issue #38; FfiView.lean #guards): a Letter page at 800 % on a 2x
       screen keeps the real zoom 16 (not capped), is tiled, is placed at its whole image
       (9792 x 12672, leanpdf_view_tiling's size) and carries leanpdf_view_tiling's backdrop
       zoom; at 100 % it is untiled and its backdrop zoom is its zoom. */
    leanpdf_page_geom up = { box(612, 792), 0 };
    leanpdf_layout_params ld = { LEANPDF_SCROLL_VERTICAL, LEANPDF_SPREAD_NONE, 0,
                                 { LEANPDF_ZOOM_PERCENT, 800 }, R(2, 1), 1400, 1800, 0, false };
    leanpdf_view_constants k;
    leanpdf_tiling tl;
    CHECK(leanpdf_view_get_constants(&k) == 0);
    CHECK(leanpdf_view_tiling(k.page_pixels, R(16, 1), 0, &up.box, &tl) == 0 && tl.tiled);
    CHECK(leanpdf_view_layout(&up, 1, &ld, &l) == 0 && l.count == 1 &&
          req(l.base_zoom, 16, 1) && req(l.places[0].zoom, 16, 1) && l.places[0].tiled &&
          !l.places[0].capped && !l.places[0].cropped && l.places[0].w == 9792 &&
          l.places[0].h == 12672 && l.places[0].w == tl.width && l.places[0].h == tl.height &&
          l.places[0].backdrop_zoom.num == tl.backdrop_zoom.num &&
          l.places[0].backdrop_zoom.den == tl.backdrop_zoom.den &&
          leanpdf_rat_to_double(l.places[0].backdrop_zoom) < 16 && l.region_h > 12672);
    leanpdf_free_layout(&l);
    /* Rotated a quarter turn: the place is the rotated image (12672 wide). */
    ld.user_rotation = 90;
    CHECK(leanpdf_view_layout(&up, 1, &ld, &l) == 0 && l.count == 1 && l.places[0].tiled &&
          l.places[0].w == 12672 && l.places[0].h == 9792 && l.places[0].rotation == 90);
    leanpdf_free_layout(&l);
    ld.user_rotation = 0;
    ld.zoom.pct = 100;
    CHECK(leanpdf_view_layout(&up, 1, &ld, &l) == 0 && l.count == 1 && !l.places[0].tiled &&
          req(l.places[0].zoom, 2, 1) && req(l.places[0].backdrop_zoom, 2, 1) &&
          l.places[0].w == 1224 && l.places[0].h == 1584);
    leanpdf_free_layout(&l);
    /* 300 % at 2x (zoom 6): 3672 x 4752 > 10 Mpx, tiled; the four pages of a vertical layout
       each keep the real zoom. */
    leanpdf_page_geom four[4];
    for (int i = 0; i < 4; i++) four[i] = up;
    ld.zoom.pct = 300;
    CHECK(leanpdf_view_layout(four, 4, &ld, &l) == 0 && l.count == 4);
    for (size_t i = 0; i < l.count; i++)
        CHECK(l.places[i].tiled && req(l.places[i].zoom, 6, 1) && l.places[i].w == 3672 &&
              l.places[i].h == 4752);
    leanpdf_free_layout(&l);
}

static void test_zoom_choices(void) {
    static const char *labels[] = { "Automatic Zoom", "Actual Size", "Page Fit", "Page Width",
        "50%", "75%", "100%", "125%", "150%", "200%", "300%", "400%" };
    leanpdf_zoom_presets zp;
    CHECK(leanpdf_view_zoom_presets(&zp) == 0 && zp.count == 12);
    for (size_t i = 0; i < zp.count && i < 12; i++) CHECK(strcmp(zp.items[i].label, labels[i]) == 0);
    if (zp.count == 12) {
        CHECK(zp.items[0].choice.kind == LEANPDF_ZOOM_AUTO && strcmp(zp.items[0].key, "auto") == 0);
        CHECK(zp.items[8].choice.kind == LEANPDF_ZOOM_PERCENT && zp.items[8].choice.pct == 150 &&
              strcmp(zp.items[8].key, "150") == 0);
    }
    leanpdf_free_zoom_presets(&zp);
    leanpdf_zoom_choice zc = { LEANPDF_ZOOM_PERCENT, 33 };
    char *lab = leanpdf_view_zoom_label(zc);
    CHECK(lab && strcmp(lab, "33%") == 0);
    free(lab);
    CHECK(leanpdf_view_zoom_parse("33", &zc) == 1 && zc.kind == LEANPDF_ZOOM_PERCENT && zc.pct == 33);
    CHECK(leanpdf_view_zoom_parse("page-fit", &zc) == 1 && zc.kind == LEANPDF_ZOOM_PAGE_FIT);
    CHECK(leanpdf_view_zoom_parse("5", &zc) == 0 && leanpdf_view_zoom_parse("9000", &zc) == 0 &&
          leanpdf_view_zoom_parse("x", &zc) == 0);
    /* ZoomChoice.auto.zoom 400 900 (4/3) 612 792 = fitZoom true 400 900 612 792. */
    leanpdf_zoom_choice autoz = { LEANPDF_ZOOM_AUTO, 0 };
    leanpdf_rat a, f;
    CHECK(leanpdf_view_zoom_with(autoz, 400, 900, R(4, 3), R(612, 1), R(792, 1), true, &a) == 0 &&
          leanpdf_view_fit_zoom(true, 400, 900, R(612, 1), R(792, 1), &f) == 0 &&
          a.num == f.num && a.den == f.den);

    leanpdf_view_choices vc;
    static const char *vlabels[] = { "Single Page", "Vertical Scrolling", "Two Pages",
                                     "Two Pages Scrolling" };
    CHECK(leanpdf_view_view_choices(&vc) == 0 && vc.count == 4);
    for (size_t i = 0; i < vc.count && i < 4; i++)
        CHECK(vc.items[i].choice == i && strcmp(vc.items[i].label, vlabels[i]) == 0);
    leanpdf_free_view_choices(&vc);
    CHECK(leanpdf_view_choice_of_modes(LEANPDF_SCROLL_VERTICAL, LEANPDF_SPREAD_NONE) == LEANPDF_VIEW_VERTICAL);
    CHECK(leanpdf_view_choice_of_modes(LEANPDF_SCROLL_PAGE, LEANPDF_SPREAD_EVEN) == LEANPDF_VIEW_TWO);
    uint32_t sc, sp;
    CHECK(leanpdf_view_choice_modes(LEANPDF_VIEW_TWO, LEANPDF_SPREAD_EVEN, &sc, &sp) == 0 &&
          sc == LEANPDF_SCROLL_PAGE && sp == LEANPDF_SPREAD_EVEN);
    CHECK(leanpdf_view_choice_modes(LEANPDF_VIEW_TWO, LEANPDF_SPREAD_NONE, &sc, &sp) == 0 &&
          sp == LEANPDF_SPREAD_ODD);

    /* Page field (Toolbar.lean #guards). */
    const char *roman[] = { "i", "ii", "1" };
    char *e = NULL, *o = NULL;
    CHECK(leanpdf_view_page_field(roman, 3, 1, 3, &e, &o) == 0 && strcmp(e, "ii") == 0 &&
          strcmp(o, "(2 of 3)") == 0);
    free(e); free(o);
    CHECK(leanpdf_view_page_field(NULL, 0, 4, 9, &e, &o) == 0 && strcmp(e, "5") == 0 &&
          strcmp(o, "of 9") == 0);
    free(e); free(o);
    size_t pg = 99;
    CHECK(leanpdf_view_page_entry(roman, 3, 3, 0, "II", &pg) == 1 && pg == 1);
    CHECK(leanpdf_view_page_entry(roman, 3, 3, 0, "1", &pg) == 1 && pg == 2);
    const char *nums[] = { "1", "2", "3" };
    CHECK(leanpdf_view_page_entry(nums, 3, 3, 1, "4", &pg) == 0 && pg == 1);
    CHECK(leanpdf_view_page_entry(nums, 3, 3, 0, " 2 ", &pg) == 1 && pg == 1);
}

static void test_chrome(void) {
    /* Command enum ↔ Lean constructor names. */
    static const char *names[LEANPDF_CMD_COUNT] = { "openFile", "save", "saveAs", "importXfdf",
        "exportXfdf", "close", "quit", "undo", "redo", "copy", "selectAll", "highlight",
        "addNote", "deleteMark", "hlTool", "showAll", "find", "outline", "zoomIn", "zoomOut",
        "actualSize", "fitPage", "fitWidth", "rotateCw", "rotateCcw", "scrollPage",
        "scrollVertical", "spreadNone", "spreadOdd", "spreadEven", "prevPage", "nextPage",
        "firstPage", "lastPage", "gotoPage", "back", "forward", "about" };
    leanpdf_commands cmds;
    CHECK(leanpdf_view_commands(&cmds) == 0 && cmds.count == LEANPDF_CMD_COUNT);
    for (size_t i = 0; i < cmds.count && i < LEANPDF_CMD_COUNT; i++)
        CHECK(cmds.items[i].id == i && strcmp(cmds.items[i].name, names[i]) == 0);
    if (cmds.count == LEANPDF_CMD_COUNT) {
        leanpdf_command *g = &cmds.items[LEANPDF_CMD_GOTO_PAGE];
        CHECK(g->accel.mods == (LEANPDF_MOD_COMMAND | LEANPDF_MOD_OPTION) &&
              strcmp(g->accel.key, "g") == 0);
        leanpdf_command *sb = &cmds.items[LEANPDF_CMD_OUTLINE];
        CHECK(sb->accel.mods == (LEANPDF_MOD_COMMAND | LEANPDF_MOD_CONTROL) &&
              strcmp(sb->accel.key, "s") == 0 && strcmp(sb->label, "Sidebar") == 0);
        CHECK(cmds.items[LEANPDF_CMD_SAVE_AS].accel.mods == (LEANPDF_MOD_COMMAND | LEANPDF_MOD_SHIFT));
        CHECK(cmds.items[LEANPDF_CMD_BACK].accel.mods == LEANPDF_MOD_COMMAND &&
              strcmp(cmds.items[LEANPDF_CMD_BACK].accel.key, "bracketleft") == 0);
        CHECK(cmds.items[LEANPDF_CMD_PREV_PAGE].accel.mods == 0 &&
              strcmp(cmds.items[LEANPDF_CMD_PREV_PAGE].accel.key, "Prior") == 0);
        CHECK(strcmp(cmds.items[LEANPDF_CMD_ABOUT].label, "About LeanPDF") == 0 &&
              strcmp(cmds.items[LEANPDF_CMD_ABOUT].accel.key, "") == 0);
    }
    leanpdf_free_commands(&cmds);
    CHECK(leanpdf_view_actions(&cmds) == 0 && cmds.count == LEANPDF_ACTION_COUNT &&
          strcmp(cmds.items[LEANPDF_ACTION_FIND_NEXT].name, "findNext") == 0 &&
          strcmp(cmds.items[LEANPDF_ACTION_FIND_PREV].label, "Find previous") == 0);
    leanpdf_free_commands(&cmds);
    char *app = leanpdf_view_app_name();
    CHECK(app && strcmp(app, "LeanPDF") == 0);
    free(app);
    /* About (task 19.8): the version and the credits' licence and links. */
    char *ver = leanpdf_view_app_version();
    CHECK(ver && strcmp(ver, "") != 0 && ver[0] >= '0' && ver[0] <= '9');
    free(ver);
    char *credits = leanpdf_view_about_detail();
    CHECK(credits && strstr(credits, "Licence: MIT") &&
          strstr(credits, "https://github.com/Beneficial-AI-Foundation/leanpdf") &&
          strstr(credits, "https://veriapps.org/apps/leanpdf"));
    free(credits);

    /* Menubar (Menu.lean: labels; locate .quit = (file, 9); locate .zoomIn = (view, 2)). */
    leanpdf_menu_table mt;
    CHECK(leanpdf_view_menubar(&mt) == 0 && mt.menu_count == 5);
    static const char *menus[] = { "File", "Edit", "View", "Go", "Help" };
    for (size_t i = 0; i < mt.menu_count && i < 5; i++) CHECK(strcmp(mt.menu_labels[i], menus[i]) == 0);
    size_t idx[5] = { 0 }, cmd_entries = 0;
    int quit_at = -1, zoomin_at = -1, colors = 0, radios = 0;
    for (size_t i = 0; i < mt.entry_count; i++) {
        leanpdf_menu_entry *e = &mt.entries[i];
        if (e->menu >= 5) { CHECK(e->menu < 5); continue; }
        if (e->cmd == LEANPDF_CMD_QUIT) { quit_at = (int)idx[e->menu]; CHECK(e->menu == 0); }
        if (e->cmd == LEANPDF_CMD_ZOOM_IN) { zoomin_at = (int)idx[e->menu]; CHECK(e->menu == 2); }
        if (e->kind == LEANPDF_ENTRY_COLORS) colors++;
        if (e->radio_group != LEANPDF_RADIO_NONE) radios++;
        if (e->cmd >= 0) cmd_entries++;
        idx[e->menu]++;
    }
    CHECK(quit_at == 9 && zoomin_at == 2 && colors == 1 && radios == 5);
    CHECK(cmd_entries == LEANPDF_CMD_COUNT); /* every command exactly once (Menu.lean #guard) */
    leanpdf_free_menu_table(&mt);
    CHECK(leanpdf_view_overflow_menu(&mt) == 0 && mt.menu_count == 1 &&
          strcmp(mt.menu_labels[0], "Tools") == 0 && mt.entry_count == 19 &&
          mt.entries[0].cmd == LEANPDF_CMD_OPEN_FILE && mt.entries[3].kind == LEANPDF_ENTRY_SEPARATOR);
    leanpdf_free_menu_table(&mt);

    /* Key table: ⌘G is Find next; ⌥⌘G Go to page; Ctrl+G (X11 column) Go to page too. */
    leanpdf_key_table kt;
    CHECK(leanpdf_view_keys(&kt) == 0 && kt.count > 0);
    int find_next = 0, goto_mac = 0, goto_x11 = 0;
    for (size_t i = 0; i < kt.count; i++) {
        leanpdf_key_binding *k = &kt.items[i];
        if (strcmp(k->key.key, "g") != 0) continue;
        if (!k->x11 && k->key.mods == LEANPDF_MOD_COMMAND && k->target_kind == 1 &&
            k->target == LEANPDF_ACTION_FIND_NEXT) find_next++;
        if (!k->x11 && k->key.mods == (LEANPDF_MOD_COMMAND | LEANPDF_MOD_OPTION) &&
            k->target_kind == 0 && k->target == LEANPDF_CMD_GOTO_PAGE) goto_mac++;
        if (k->x11 && k->key.mods == LEANPDF_MOD_CONTROL && k->target_kind == 0 &&
            k->target == LEANPDF_CMD_GOTO_PAGE) goto_x11++;
    }
    CHECK(find_next == 1 && goto_mac == 1 && goto_x11 == 1);
    leanpdf_free_key_table(&kt);

    /* Toolbar (Toolbar.lean #guards: 13 buttons; enabled sets). */
    leanpdf_toolbar tb;
    CHECK(leanpdf_view_toolbar(&tb) == 0);
    size_t buttons = 0;
    for (size_t i = 0; i < tb.count; i++) if (tb.items[i].kind == LEANPDF_ITEM_BUTTON) buttons++;
    CHECK(buttons == 13 && tb.count > 0 && strcmp(tb.items[0].id, "sidebar") == 0 &&
          tb.items[0].cmd == LEANPDF_CMD_OUTLINE && strcmp(tb.items[tb.count - 1].id, "more") == 0 &&
          tb.items[tb.count - 1].action == LEANPDF_ACT_MORE);
    for (size_t i = 0; i < tb.count; i++)
        if (strcmp(tb.items[i].id, "save") == 0)
            CHECK(strcmp(tb.items[i].tooltip, "Save (\xe2\x8c\x98S)") == 0); /* ⌘S */
    leanpdf_ctx none;
    memset(&none, 0, sizeof none);
    leanpdf_chrome_states st;
    CHECK(leanpdf_view_states(&none, &st) == 0 && st.item_count == tb.count);
    size_t en = 0;
    for (size_t i = 0; i < LEANPDF_CMD_COUNT; i++) en += st.command_enabled[i];
    CHECK(en == 3 && st.command_enabled[LEANPDF_CMD_OPEN_FILE] && st.command_enabled[LEANPDF_CMD_QUIT] &&
          st.command_enabled[LEANPDF_CMD_ABOUT]);
    char got[512] = "";
    for (size_t i = 0; i < st.item_count && i < tb.count; i++)
        if (tb.items[i].kind == LEANPDF_ITEM_BUTTON && st.item_enabled[i]) {
            strncat(got, tb.items[i].id, sizeof got - strlen(got) - 2); strcat(got, " ");
        }
    CHECK(strcmp(got, "more ") == 0);
    CHECK(!st.item_visible[0]); /* the sidebar toggle hides without a document */
    leanpdf_free_chrome_states(&st);
    leanpdf_ctx first = none;
    first.has_doc = true; first.page = 0; first.pages = 3; first.has_outline = true;
    CHECK(leanpdf_view_states(&first, &st) == 0);
    got[0] = 0;
    for (size_t i = 0; i < st.item_count && i < tb.count; i++)
        if (tb.items[i].kind == LEANPDF_ITEM_BUTTON && st.item_enabled[i]) {
            strncat(got, tb.items[i].id, sizeof got - strlen(got) - 2); strcat(got, " ");
        }
    CHECK(strcmp(got, "sidebar next zout zin select highlight comment text draw more ") == 0);
    CHECK(!st.command_enabled[LEANPDF_CMD_PREV_PAGE] && st.command_enabled[LEANPDF_CMD_NEXT_PAGE] &&
          !st.command_enabled[LEANPDF_CMD_SAVE]);
    leanpdf_free_chrome_states(&st);
    first.dirty = true;
    CHECK(leanpdf_view_states(&first, &st) == 0 && st.command_enabled[LEANPDF_CMD_SAVE]);
    leanpdf_free_chrome_states(&st);
    leanpdf_free_toolbar(&tb);

    /* Cursor table (Toolbar.lean #guards) and hit order. */
    CHECK(leanpdf_view_cursor_for(LEANPDF_MODE_SELECT, LEANPDF_HIT_TEXT) == LEANPDF_CURSOR_IBEAM);
    CHECK(leanpdf_view_cursor_for(LEANPDF_MODE_SELECT, LEANPDF_HIT_LINK) == LEANPDF_CURSOR_POINTING_HAND);
    CHECK(leanpdf_view_cursor_for(LEANPDF_MODE_SELECT, LEANPDF_HIT_EMPTY) == LEANPDF_CURSOR_ARROW);
    CHECK(leanpdf_view_cursor_for(LEANPDF_MODE_TEXT, LEANPDF_HIT_LINK) == LEANPDF_CURSOR_IBEAM);
    CHECK(leanpdf_view_cursor_for(LEANPDF_MODE_TEXT, LEANPDF_HIT_MARK) == LEANPDF_CURSOR_POINTING_HAND);
    for (uint32_t h = 0; h < 4; h++)
        CHECK(leanpdf_view_cursor_for(LEANPDF_MODE_DRAW, h) == LEANPDF_CURSOR_CROSSHAIR);
    CHECK(leanpdf_view_hit_of(true, true, true) == LEANPDF_HIT_MARK &&
          leanpdf_view_hit_of(false, true, true) == LEANPDF_HIT_LINK &&
          leanpdf_view_hit_of(false, false, true) == LEANPDF_HIT_TEXT &&
          leanpdf_view_hit_of(false, false, false) == LEANPDF_HIT_EMPTY);
    CHECK(leanpdf_view_mode_tool(LEANPDF_MODE_DRAW) == LEANPDF_TOOL_DRAW &&
          leanpdf_view_mode_tool(LEANPDF_MODE_HIGHLIGHT) == LEANPDF_TOOL_HIGHLIGHT);
}

/* Task 11.3c2: the wheel, page text, history and page-to-screen exports. */
static void test_viewing_parity(void) {
    /* View.wheelStep (FfiView.lean #guards): 100 px down from the top scrolls to 100. */
    leanpdf_wheel w0, w;
    memset(&w0, 0, sizeof w0);
    uint64_t pos = 0;
    CHECK(leanpdf_view_wheel_step(&w0, LEANPDF_WHEEL_PIXEL, -100, true, 1000, 0, 500, 1000, &w,
                                  &pos) == LEANPDF_WHEEL_SCROLL && pos == 100);
    /* At the bottom a 30 px push beyond the 25 px threshold turns the page (page mode only);
       the 5 px beyond the threshold are owed to the new page. */
    CHECK(leanpdf_view_wheel_step(&w0, LEANPDF_WHEEL_PIXEL, -30, true, 1000, 500, 500, 1000, &w,
                                  &pos) == LEANPDF_WHEEL_NEXT && req(w.acc, 5, 1));
    CHECK(leanpdf_view_wheel_step(&w0, LEANPDF_WHEEL_PIXEL, -30, false, 1000, 500, 500, 1000, &w,
                                  &pos) == LEANPDF_WHEEL_NONE);
    /* A push below the threshold accumulates, the next event turns (in place: out == w). */
    w = w0;
    CHECK(leanpdf_view_wheel_step(&w, LEANPDF_WHEEL_PIXEL, -20, true, 1000, 500, 500, 1000, &w,
                                  &pos) == LEANPDF_WHEEL_NONE && req(w.push, 20, 1));
    CHECK(leanpdf_view_wheel_step(&w, LEANPDF_WHEEL_PIXEL, -10, true, 1010, 500, 500, 1000, &w,
                                  &pos) == LEANPDF_WHEEL_NEXT);
    /* Up at the top: previous page; a line of a 500 px view is 50 px. */
    CHECK(leanpdf_view_wheel_step(&w0, LEANPDF_WHEEL_LINE, 1, true, 1000, 0, 500, 1000, &w,
                                  &pos) == LEANPDF_WHEEL_PREV);
    CHECK(leanpdf_view_wheel_step(&w0, LEANPDF_WHEEL_LINE, -1, true, 1000, 0, 500, 1000, &w,
                                  &pos) == LEANPDF_WHEEL_SCROLL && pos == 50);
    CHECK(leanpdf_view_wheel_step(&w0, 7, -1, true, 1000, 0, 500, 1000, &w, &pos) == -1);

    /* Links.pageText #guards. */
    const char *roman[] = { "i", "ii", "iii" };
    char *t = leanpdf_view_page_text(roman, 3, 2, 120);
    CHECK(t && strcmp(t, "page iii (3/120)") == 0);
    free(t);
    t = leanpdf_view_page_text(NULL, 0, 1, 2);
    CHECK(t && strcmp(t, "page 2/2") == 0);
    free(t);

    /* Links.History (theorem back_push): a jump from a, back from b returns to a, forward
       from a returns to b. */
    leanpdf_view_loc a = { 0, R(0, 1), R(1, 4) }, b = { 5, R(0, 1), R(1, 2) }, tgt;
    leanpdf_view_history h0, h1, h2, h3;
    memset(&h0, 0, sizeof h0);
    CHECK(leanpdf_view_history_step(LEANPDF_HISTORY_BACK, &h0, a, &h1, &tgt) == 0 &&
          h1.back_count == 0 && tgt.page == 0);
    leanpdf_free_view_history(&h1);
    CHECK(leanpdf_view_history_step(LEANPDF_HISTORY_PUSH, &h0, a, &h1, &tgt) == 1 &&
          h1.back_count == 1 && h1.fwd_count == 0 && h1.back[0].page == 0 &&
          req(h1.back[0].y, 1, 4));
    CHECK(leanpdf_view_history_step(LEANPDF_HISTORY_BACK, &h1, b, &h2, &tgt) == 1 &&
          tgt.page == 0 && req(tgt.y, 1, 4) && h2.back_count == 0 && h2.fwd_count == 1 &&
          h2.fwd[0].page == 5);
    CHECK(leanpdf_view_history_step(LEANPDF_HISTORY_FORWARD, &h2, tgt, &h3, &tgt) == 1 &&
          tgt.page == 5 && req(tgt.y, 1, 2) && h3.back_count == 1 && h3.fwd_count == 0);
    leanpdf_free_view_history(&h1);
    leanpdf_free_view_history(&h2);
    /* A new jump clears the forward stack; at most 100 entries are kept. */
    leanpdf_view_history big;
    memset(&big, 0, sizeof big);
    for (size_t i = 0; i < 120; i++) {
        leanpdf_view_loc l = { i, R(0, 1), R(0, 1) };
        leanpdf_view_history next;
        CHECK(leanpdf_view_history_step(LEANPDF_HISTORY_PUSH, &big, l, &next, NULL) == 1);
        leanpdf_free_view_history(&big);
        big = next;
    }
    CHECK(big.back_count == 100 && big.back[0].page == 119 && big.fwd_count == 0);
    leanpdf_free_view_history(&big);
    leanpdf_free_view_history(&h3);
    leanpdf_view_loc bad = { 0, R(0, 0), R(0, 1) };
    CHECK(leanpdf_view_history_step(LEANPDF_HISTORY_PUSH, &h0, bad, &h1, &tgt) == -1);

    /* Geom.toScreen (FfiView.lean #guards): the top-left corner of a 612 x 792 page is (0, 0);
       (100, 692) at zoom 3/2 is (150, 150); rotated a quarter turn the top-left of the page
       goes to the top-right of the image. */
    leanpdf_rat_box letter = box(612, 792);
    leanpdf_rat_point p = { R(0, 1), R(792, 1) }, q;
    CHECK(leanpdf_view_to_screen(R(1, 1), 0, &letter, p, &q) == 0 && req(q.x, 0, 1) &&
          req(q.y, 0, 1));
    leanpdf_rat_point p2 = { R(100, 1), R(692, 1) };
    CHECK(leanpdf_view_to_screen(R(3, 2), 0, &letter, p2, &q) == 0 && req(q.x, 150, 1) &&
          req(q.y, 150, 1));
    CHECK(leanpdf_view_to_screen(R(1, 1), 90, &letter, p, &q) == 0 && req(q.x, 792, 1) &&
          req(q.y, 0, 1));
    CHECK(leanpdf_view_to_screen(R(1, 0), 0, &letter, p, &q) == -1);
}

/* Deep zoom (task 16.10): View.lean's tile #guards and FfiView.lean's. */
static void test_tiles(void) {
    /* Tiling: a 100 x 100 box at zoom 1 is tiled below 10000 pixels; a Letter page at 800 %
       on a 2x screen (zoom 16) is 9792 x 12672 pixels, tiled at the 10 Mpx cap, and its
       backdrop zoom brings it under the cap. */
    leanpdf_rat_box b100 = box(100, 100), letter = box(612, 792);
    leanpdf_tiling tl;
    CHECK(leanpdf_view_tiling(10000, R(1, 1), 0, &b100, &tl) == 0 && !tl.tiled &&
          tl.width == 100 && tl.height == 100 && req(tl.backdrop_zoom, 1, 1) &&
          tl.tile_side == 512);
    CHECK(leanpdf_view_tiling(9999, R(1, 1), 0, &b100, &tl) == 0 && tl.tiled);
    CHECK(leanpdf_view_tiling(10485760, R(16, 1), 0, &letter, &tl) == 0 && tl.tiled &&
          tl.width == 9792 && tl.height == 12672);
    leanpdf_pixel_size px;
    CHECK(leanpdf_view_pixel_size(1u << 30, tl.backdrop_zoom, 0, &letter, &px) == 0 &&
          px.width * px.height <= 10485760 && leanpdf_rat_to_double(tl.backdrop_zoom) < 16);
    CHECK(leanpdf_view_tiling(10485760, R(2, 1), 90, &letter, &tl) == 0 && !tl.tiled &&
          tl.width == 1584 && tl.height == 1224);
    CHECK(leanpdf_view_tiling(10485760, R(1, 0), 0, &letter, &tl) == -1);

    leanpdf_tile t[64];
    /* A band outside the page, an empty band, side 0: no tile. */
    leanpdf_band left = { -600, 0, 500, 100 }, below = { 0, 700, 500, 100 },
                 empty = { 10, 10, 0, 100 };
    CHECK(leanpdf_view_tiles(1000, 700, left, 512, 1, t, 64) == 0);
    CHECK(leanpdf_view_tiles(1000, 700, below, 512, 1, t, 64) == 0);
    CHECK(leanpdf_view_tiles(1000, 700, empty, 512, 1, t, 64) == 0);
    leanpdf_band small = { 10, 10, 100, 100 };
    CHECK(leanpdf_view_tiles(1000, 700, small, 0, 1, t, 64) == 0);
    /* A band of exactly one tile; with the ring, its neighbours after it. */
    leanpdf_band one = { 0, 0, 512, 512 };
    CHECK(leanpdf_view_tiles(1000, 700, one, 512, 0, t, 64) == 1 && t[0].col == 0 &&
          t[0].row == 0 && t[0].x == 0 && t[0].y == 0 && t[0].w == 512 && t[0].h == 512);
    CHECK(leanpdf_view_tiles(1000, 700, one, 512, 1, t, 64) == 4 &&
          t[1].col == 1 && t[1].row == 0 && t[2].col == 0 && t[2].row == 1 &&
          t[3].col == 1 && t[3].row == 1);
    /* The last column and row are clipped. */
    leanpdf_band corner = { 600, 600, 10, 10 };
    CHECK(leanpdf_view_tiles(1000, 700, corner, 512, 0, t, 64) == 1 && t[0].col == 1 &&
          t[0].row == 1 && t[0].x == 512 && t[0].y == 512 && t[0].w == 488 && t[0].h == 188);
    /* The ring at a page corner stays inside the page (3000 x 3000, 6 x 6 tiles). */
    leanpdf_band br = { 2600, 2600, 300, 300 };
    const uint32_t brk[4][2] = { { 5, 5 }, { 4, 4 }, { 5, 4 }, { 4, 5 } };
    CHECK(leanpdf_view_tiles(3000, 3000, br, 512, 1, t, 64) == 4);
    for (int i = 0; i < 4; i++) CHECK(t[i].col == brk[i][0] && t[i].row == brk[i][1]);
    CHECK(t[0].w == 440 && t[0].h == 440);
    /* A short buffer: the count is still returned, only `max` tiles written. */
    t[1].col = 99;
    CHECK(leanpdf_view_tiles(3000, 3000, br, 512, 1, t, 1) == 4 && t[0].col == 5 &&
          t[1].col == 99);
    CHECK(leanpdf_view_tiles(3000, 3000, br, 512, 1, NULL, 0) == 4);
    CHECK(leanpdf_view_tiles(3000, 3000, br, 512, 1, NULL, 4) == -1);
    /* 1600 x 1000 view at 800 % on a 2x screen: 12 visible tiles (columns 9-12, rows 5-7)
       then 18 ring tiles, at most 7 * 5 = 35; every tile inside the page, no key twice,
       every pixel of the band in exactly one tile (sampled every 7 pixels). */
    leanpdf_band view = { 4992, 2992, 1600, 1000 };
    int64_t n = leanpdf_view_tiles(9792, 12672, view, 512, 1, t, 64);
    CHECK(n == 30);
    if (n == 30) {
        for (int i = 0; i < 12; i++)
            CHECK(t[i].col == 9 + (uint32_t)(i % 4) && t[i].row == 5 + (uint32_t)(i / 4));
        int ok = 1;
        for (int i = 0; i < 30; i++) {
            if (!(t[i].w > 0 && t[i].h > 0 && t[i].x + t[i].w <= 9792 &&
                  t[i].y + t[i].h <= 12672 && t[i].x == 512u * t[i].col &&
                  t[i].y == 512u * t[i].row)) ok = 0;
            for (int j = 0; j < i; j++)
                if (t[i].col == t[j].col && t[i].row == t[j].row) ok = 0;
        }
        CHECK(ok);
        int covered = 1;
        for (int64_t y = view.y; y < view.y + view.h; y += 7)
            for (int64_t x = view.x; x < view.x + view.w; x += 7) {
                int hits = 0;
                for (int i = 0; i < 30; i++)
                    if ((uint64_t)x >= t[i].x && (uint64_t)x < t[i].x + t[i].w &&
                        (uint64_t)y >= t[i].y && (uint64_t)y < t[i].y + t[i].h) hits++;
                if (hits != 1) covered = 0;
            }
        CHECK(covered);
    }
}

int main(void) {
    /* Before leanpdf_view_init every call fails cleanly. */
    leanpdf_rat z;
    CHECK(leanpdf_view_quant(R(1, 1), &z) == -1);
    if (leanpdf_init() != 0 || leanpdf_view_init() != 0 || leanpdf_view_init() != 0) {
        fprintf(stderr, "init failed\n");
        return 1;
    }
    test_zoom();
    test_rotation();
    test_spreads_layout();
    test_zoom_choices();
    test_chrome();
    test_viewing_parity();
    test_tiles();
    printf("view_test: %d checks, %d failures\n", checks, failures);
    return failures ? 1 : 0;
}
