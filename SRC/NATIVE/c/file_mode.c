/*
 * file_mode.c - the rights of a file, for the lean-gtk viewer (trusted, hand-written, unverified;
 * task 30.14b, ledger Decision D30).
 *
 * Lean's IO can set the mode of a file but not read it, and it cannot ask whether this process may
 * write a path without opening it. The Tk viewer asks Tcl for both (`Run/Tk.lean`: `file attributes
 * -permissions`, `file writable`). These two functions do what Tcl does there, with the same calls:
 *
 *   - leanpdf_file_copy_mode: stat of the first path (a symbolic link is followed), chmod of the
 *     second one with the twelve bits 07777, so also set-user-ID, set-group-ID and the sticky bit.
 *     Any failure is an error: the atomic write that calls it then removes its temporary file and
 *     leaves the target as it was. Owner and group are not copied, as in the Tk viewer.
 *   - leanpdf_file_writable: access(path, W_OK) == 0. A failure of any kind is "no".
 *
 * A path that contains a NUL byte is an error in both; it is never cut at the NUL.
 *
 * No network, no process, no contents of a file. Linked only into the programs of the lean-gtk
 * viewer (`fileMode` in lakefile.lean), bound in SRC/LEAN/CODE/LeanPdf/Shell/Run/FileMode.lean.
 * Windows (task 30.17a): refusals, so that the test program links there. The viewer for Windows does
 * not call these functions (`Run/DisplayWin.lean`); its rights of a file are task 30.17b.
 *
 * Lean calling conventions (Lean 4.36): the IO world token is erased, the result is an IO result
 * object, `@&` arguments are borrowed.
 */
#include "leanpdf_assert.h"
#include <lean/lean.h>

#ifdef _WIN32

static lean_obj_res not_built(void) {
    return lean_io_result_mk_error(lean_mk_io_user_error(
        lean_mk_string("the rights of a file: not built yet on Windows (task 30.17b)")));
}
LEAN_EXPORT lean_obj_res leanpdf_file_copy_mode(b_lean_obj_arg target, b_lean_obj_arg tmp) {
    (void)target; (void)tmp;
    return not_built();
}
LEAN_EXPORT lean_obj_res leanpdf_file_writable(b_lean_obj_arg path) {
    (void)path;
    return not_built();
}

#else

#include <errno.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static lean_obj_res failure(const char *what, const char *why) {
    char text[256];
    snprintf(text, sizeof text, "%s: %s", what, why);
    return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string(text)));
}

/* Whether the bytes of the string (its size counts the final zero) hold a NUL before the end. */
static int has_nul(b_lean_obj_arg s) {
    return strlen(lean_string_cstr(s)) + 1 != lean_string_size(s);
}

/* copyMode : (target tmp : @& String) -> IO Unit */
LEAN_EXPORT lean_obj_res leanpdf_file_copy_mode(b_lean_obj_arg target, b_lean_obj_arg tmp) {
    struct stat st;
    if (has_nul(target) || has_nul(tmp))
        return failure("the permissions were not copied", "a file name contains a NUL byte");
    if (stat(lean_string_cstr(target), &st) != 0)
        return failure("the permissions of the file could not be read", strerror(errno));
    if (chmod(lean_string_cstr(tmp), st.st_mode & 07777) != 0)
        return failure("the permissions of the file could not be copied", strerror(errno));
    return lean_io_result_mk_ok(lean_box(0));
}

/* writable : (path : @& String) -> IO Bool */
LEAN_EXPORT lean_obj_res leanpdf_file_writable(b_lean_obj_arg path) {
    if (has_nul(path))
        return failure("the path was not looked at", "a file name contains a NUL byte");
    return lean_io_result_mk_ok(lean_box(access(lean_string_cstr(path), W_OK) == 0));
}

#endif
