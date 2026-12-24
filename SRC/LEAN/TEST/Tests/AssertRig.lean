/-!
# Self-test of the assertions build (tasks 13.10, 29.14, 29.14a)

Plan.md §4 S1 (memory safety), §7. `SRC/TOOLS/asserts.sh` builds the generated C without
`NDEBUG`, so that the asserts of `lean.h` are live. One of them, `assert(i < size)`, sits behind
every proof-carrying read `a[i]'h` of an array or a byte array, whose proof the compiler erases. The
writes, and every access to a `FloatArray`, get theirs from
`SRC/NATIVE/c/leanpdf_assert_generated.h`. This executable performs one such access out of range,
with a **forged** proof. In the assertions build it must abort with
`LEAN ASSERTION VIOLATION`; the script fails when it does not. In the normal build the same read
returns whatever lies behind the array, or crashes, and a write damages it.

Usage: `assert-rig MODE`, where `MODE` is one of
* `control`: every kind of access in range; prints `control ok`, exit 0. It shows that the rig does
  not abort for another reason;
* `array`: reads an `Array Nat` out of range (`lean_array_fget`);
* `bytes`: reads a `ByteArray` out of range (`lean_byte_array_fget`);
* `array-set`, `array-uset`, `array-swap`, `array-uswap`: write an `Array Nat` out of range
  (`lean_array_fset`, `lean_array_uset`, `lean_array_fswap`, `lean_array_uswap`);
* `bytes-set`, `bytes-uset`: write a `ByteArray` out of range (`lean_byte_array_fset`,
  `lean_byte_array_uset`);
* `floats-get`, `floats-uget`, `floats-set`, `floats-uset`: read and write a `FloatArray` out of
  range (`lean_float_array_fget`, `_uget`, `_fset`, `_uset`).

The forged proof needs `unsafe`. The rules against it (`SRC/TOOLS/hygiene.py`) hold for the
strict modules; this module is test-only, no other module imports it, and `assert-rig` is not a
default target and is never shipped.
-/

namespace LeanPdf.Tests.AssertRig

/-- A forged proof of `i < n`. -/
unsafe def forge (i n : Nat) : PLift (i < n) := unsafeCast ()

/-- `a[i]` with a forged proof; `noinline`, so that the compiler does not see the index and the
size together. -/
@[noinline] unsafe def readArray (a : Array Nat) (i : Nat) : Nat :=
  a[i]'(forge i a.size).down

/-- `bs[i]` with a forged proof. -/
@[noinline] unsafe def readBytes (bs : ByteArray) (i : Nat) : UInt8 :=
  bs[i]'(forge i bs.size).down

/-- `lean_array_uswap`, for which Lean's library has no definition. -/
@[extern "lean_array_uswap"]
unsafe opaque arrayUSwap (a : Array Nat) (i j : USize) : Array Nat

/-- The accesses that `lean.h` does not check, in one function each, so that the compiler does not
see the index and the size together. The index of a `u…` function is `i` as a machine word. -/
@[noinline] unsafe def arraySet (a : Array Nat) (i : Nat) : Array Nat :=
  a.set i 7 (forge i a.size).down
@[noinline, inherit_doc arraySet] unsafe def arrayUSet (a : Array Nat) (i : Nat) : Array Nat :=
  a.uset i.toUSize 7 (forge i.toUSize.toNat a.size).down
@[noinline, inherit_doc arraySet] unsafe def arraySwap (a : Array Nat) (i j : Nat) : Array Nat :=
  a.swap i j (forge i a.size).down (forge j a.size).down
@[noinline, inherit_doc arraySet] unsafe def bytesSet (bs : ByteArray) (i : Nat) : ByteArray :=
  bs.set i 7 (forge i bs.size).down
@[noinline, inherit_doc arraySet] unsafe def bytesUSet (bs : ByteArray) (i : Nat) : ByteArray :=
  bs.uset i.toUSize 7 (forge i.toUSize.toNat bs.size).down
@[noinline, inherit_doc arraySet] unsafe def floatsGet (fs : FloatArray) (i : Nat) : Float :=
  fs.get i (forge i fs.size).down
@[noinline, inherit_doc arraySet] unsafe def floatsUGet (fs : FloatArray) (i : Nat) : Float :=
  fs.uget i.toUSize (forge i.toUSize.toNat fs.size).down
@[noinline, inherit_doc arraySet] unsafe def floatsSet (fs : FloatArray) (i : Nat) : FloatArray :=
  fs.set i 7 (forge i fs.size).down
@[noinline, inherit_doc arraySet] unsafe def floatsUSet (fs : FloatArray) (i : Nat) : FloatArray :=
  fs.uset i.toUSize 7 (forge i.toUSize.toNat fs.size).down

/-- Reads every element of an array and of a byte array of `n + 4` elements in range, then does
each access of `run` at the last element. -/
@[noinline] unsafe def control (n : Nat) : IO UInt32 := do
  let a := Array.range (n + 4)
  let bs := ByteArray.mk (a.map (·.toUInt8))
  let mut sum := 0
  for h : i in [0:a.size] do
    sum := sum + a[i]'(Membership.get_elem_helper h rfl)
  for h : i in [0:bs.size] do
    sum := sum + (bs[i]'(Membership.get_elem_helper h rfl)).toNat
  let fs := FloatArray.mk (a.map Nat.toFloat)
  let i := a.size - 1
  let a := arrayUSwap (arraySwap (arrayUSet (arraySet a i) i) 0 i) 0 i.toUSize
  let bs := bytesUSet (bytesSet bs i) i
  let fs := floatsUSet (floatsSet fs i) i
  if a[i]! != 7 || bs.get! i != 7 || floatsGet fs i != 7 || floatsUGet fs i != 7 then
    IO.eprintln "control: a write in range went wrong"
    return 1
  IO.println s!"control ok ({sum})"
  return 0

/-- The usage line. -/
def usage : String :=
  "usage: assert-rig control|array|bytes|array-set|array-uset|array-swap|array-uswap|bytes-set|" ++
  "bytes-uset|floats-get|floats-uget|floats-set|floats-uset"

/-- Runs the mode `args` names. The sizes depend on `args`, so that nothing is computed at
compile time. -/
unsafe def run (args : List String) : IO UInt32 := do
  let a := Array.range (4 + args.length)
  let i := a.size + 1
  match args with
  | ["control"] => control args.length
  | ["array"] =>
    IO.println s!"array: read {readArray a i} at {i} of {a.size}: no assertion fired"
    return 0
  | ["bytes"] =>
    let bs := ByteArray.mk (a.map (·.toUInt8))
    IO.println s!"bytes: read {readBytes bs i} at {i} of {bs.size}: no assertion fired"
    return 0
  | [mode] =>
    let bs := ByteArray.mk (a.map (·.toUInt8))
    let fs := FloatArray.mk (a.map Nat.toFloat)
    let done ← match mode with
      | "array-set" => pure (toString (arraySet a i).size)
      | "array-uset" => pure (toString (arrayUSet a i).size)
      | "array-swap" => pure (toString (arraySwap a 0 i).size)
      | "array-uswap" => pure (toString (arrayUSwap a i.toUSize 0).size)
      | "bytes-set" => pure (toString (bytesSet bs i).size)
      | "bytes-uset" => pure (toString (bytesUSet bs i).size)
      | "floats-get" => pure (toString (floatsGet fs i))
      | "floats-uget" => pure (toString (floatsUGet fs i))
      | "floats-set" => pure (toString (floatsSet fs i).size)
      | "floats-uset" => pure (toString (floatsUSet fs i).size)
      | _ => IO.eprintln usage; return 2
    IO.println s!"{mode}: {done} at {i} of {a.size}: no assertion fired"
    return 0
  | _ =>
    IO.eprintln usage
    return 2

end LeanPdf.Tests.AssertRig

/-- Entry point of `assert-rig`. -/
unsafe def main (args : List String) : IO UInt32 := LeanPdf.Tests.AssertRig.run args
