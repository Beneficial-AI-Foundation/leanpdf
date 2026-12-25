/*
 * leanpdf_assert_generated.h — bounds asserts that lean.h lacks (Phase 29, task 29.14a).
 *
 * For the assertions build only (SRC/TOOLS/asserts.sh, `lake -Kasserts=1`), passed with `-include`.
 * No file includes it, and no shipped build uses it.
 *
 * lean.h (Lean 4.36) asserts the bounds behind a proof-carrying read, `a[i]'h`, of an `Array` or a
 * `ByteArray`, but not behind the writes, nor behind any access to a `FloatArray`: these compute
 * the address and use it. Here each of them gets a wrapper that asserts first and then calls
 * the original. The macros come after lean.h, so its own functions keep calling the originals, and
 * those that do (`lean_array_set`, `lean_array_swap`, `lean_byte_array_set`, ...) test the index.
 *
 *   Array       set lean_array_fset, uset lean_array_uset, swap lean_array_fswap, and
 *               lean_array_uswap (no function of Lean's library compiles to it today)
 *   ByteArray   set lean_byte_array_fset, uset lean_byte_array_uset
 *   FloatArray  get lean_float_array_fget, uget lean_float_array_uget, set lean_float_array_fset,
 *               uset lean_float_array_uset
 *
 * An index that is a `Nat` must also be a small one: lean_unbox of a big one gives an address part.
 *
 * Still without an assert in lean.h and here: the reads of a `String` at a proved position
 * (lean_string_utf8_get_fast, lean_string_utf8_next_fast, lean_string_get_byte_fast,
 * lean_string_uget_byte_fast). Lean's own library is prebuilt: an access compiled into it, or made
 * through a closure (`arr.set` passed as a function), does not come through here.
 *
 * LEANPDF_GENERATED_C marks the C that Lean generates. The flags of the assertions build also
 * reach our own C, whose feature macros must come before the first system header, so without the mark
 * this file is leanpdf_assert.h alone.
 */
#ifndef LEANPDF_ASSERT_GENERATED_H
#define LEANPDF_ASSERT_GENERATED_H

#include "leanpdf_assert.h" /* before lean.h */

#ifdef LEANPDF_GENERATED_C
#ifdef NDEBUG
#error "leanpdf_assert_generated.h: NDEBUG is defined, so no assert is live"
#endif

/* In every object that was compiled with this file, whatever the optimiser did: where the code itself
 * compares the index with the size just before a write (JPEG2000/MQKernel), the compiler proves the
 * assert below and drops it. SRC/TOOLS/asserts.sh looks for this text. */
__attribute__((used)) static const char leanpdf_assert_generated_mark[] =
    "leanpdf_assert_generated: writes are asserted";
#include <lean/lean.h>

static inline lean_object *leanpdf_array_uset(lean_obj_arg a, size_t i, lean_obj_arg v) {
  assert(i < lean_array_size(a));
  return lean_array_uset(a, i, v);
}
static inline lean_object *leanpdf_array_fset(lean_obj_arg a, b_lean_obj_arg i, lean_obj_arg v) {
  assert(lean_is_scalar(i) && lean_unbox(i) < lean_array_size(a));
  return lean_array_fset(a, i, v);
}
static inline lean_object *leanpdf_array_uswap(lean_obj_arg a, size_t i, size_t j) {
  assert(i < lean_array_size(a) && j < lean_array_size(a));
  return lean_array_uswap(a, i, j);
}
static inline lean_object *leanpdf_array_fswap(lean_obj_arg a, b_lean_obj_arg i, b_lean_obj_arg j) {
  assert(lean_is_scalar(i) && lean_unbox(i) < lean_array_size(a));
  assert(lean_is_scalar(j) && lean_unbox(j) < lean_array_size(a));
  return lean_array_fswap(a, i, j);
}

static inline lean_object *leanpdf_byte_array_uset(lean_obj_arg a, size_t i, uint8_t v) {
  assert(i < lean_sarray_size(a));
  return lean_byte_array_uset(a, i, v);
}
static inline lean_obj_res leanpdf_byte_array_fset(lean_obj_arg a, b_lean_obj_arg i, uint8_t v) {
  assert(lean_is_scalar(i) && lean_unbox(i) < lean_sarray_size(a));
  return lean_byte_array_fset(a, i, v);
}

static inline double leanpdf_float_array_uget(b_lean_obj_arg a, size_t i) {
  assert(i < lean_sarray_size(a));
  return lean_float_array_uget(a, i);
}
static inline double leanpdf_float_array_fget(b_lean_obj_arg a, b_lean_obj_arg i) {
  assert(lean_is_scalar(i) && lean_unbox(i) < lean_sarray_size(a));
  return lean_float_array_fget(a, i);
}
static inline lean_obj_res leanpdf_float_array_uset(lean_obj_arg a, size_t i, double v) {
  assert(i < lean_sarray_size(a));
  return lean_float_array_uset(a, i, v);
}
static inline lean_obj_res leanpdf_float_array_fset(lean_obj_arg a, b_lean_obj_arg i, double v) {
  assert(lean_is_scalar(i) && lean_unbox(i) < lean_sarray_size(a));
  return lean_float_array_fset(a, i, v);
}

#define lean_array_uset leanpdf_array_uset
#define lean_array_fset leanpdf_array_fset
#define lean_array_uswap leanpdf_array_uswap
#define lean_array_fswap leanpdf_array_fswap
#define lean_byte_array_uset leanpdf_byte_array_uset
#define lean_byte_array_fset leanpdf_byte_array_fset
#define lean_float_array_uget leanpdf_float_array_uget
#define lean_float_array_fget leanpdf_float_array_fget
#define lean_float_array_uset leanpdf_float_array_uset
#define lean_float_array_fset leanpdf_float_array_fset
#endif /* LEANPDF_GENERATED_C */

#endif /* LEANPDF_ASSERT_GENERATED_H */
