/*
 * all_headers.c — the four C API v2 headers in one translation unit (task 11.3a5).
 * Compiled by run_all.sh with -Wall -Wextra -Werror: a clash between the headers (a type,
 * enum constant or function declared twice with different meaning) fails the build. It
 * touches one name from each header so that every one is actually parsed and used.
 */
#include "leanpdf_core.h"
#include "leanpdf_view.h"
#include "leanpdf_marks.h"
#include "leanpdf_select.h"

int main(void) {
    leanpdf_box core_box = {0, 0, 1, 1};                 /* core: doubles */
    leanpdf_rat_box view_box = {{0, 1}, {0, 1}, {1, 1}, {1, 1}}; /* view: rationals */
    leanpdf_marks_bytes mbytes = {0, 0};                 /* marks: data only */
    leanpdf_bytes cbytes = {0, 0};                       /* core: struct + data */
    leanpdf_select_range range = {0, 0};
    leanpdf_view_action action = LEANPDF_ACTION_FIND_NEXT;
    leanpdf_action_kind kind = LEANPDF_ACTION_GOTO;
    (void)view_box; (void)mbytes; (void)cbytes; (void)range;
    return (int)core_box.llx + (int)action + (int)kind + LEANPDF_MARK_INK + LEANPDF_STATUS_OK;
}
