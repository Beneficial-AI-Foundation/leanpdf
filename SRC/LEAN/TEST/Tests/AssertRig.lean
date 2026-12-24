/-!
# Self-test of the assertions build (tasks 13.10, 29.14)

Plan.md §4 S1 (memory safety), §7. `SRC/TOOLS/asserts.sh` builds the generated C without
`NDEBUG`, so that the asserts of `lean.h` are live. One of them, `assert(i < size)`, sits behind
every proof-carrying read `a[i]'h`, whose proof the compiler erases. This executable performs such
a read out of range, with a **forged** proof. In the assertions build it must abort with
`LEAN ASSERTION VIOLATION`; the script fails when it does not. In the normal build the same read
returns whatever lies behind the array, or crashes.

Usage: `assert-rig MODE`, where `MODE` is one of
* `control`: reads in range, with checked proofs; prints `control ok`, exit 0. It shows that the
  rig does not abort for another reason;
* `array`: reads an `Array Nat` out of range (`lean_array_fget`);
* `bytes`: reads a `ByteArray` out of range (`lean_byte_array_fget`).

`lean.h` has no assert behind a proof-carrying *write* (`lean_array_fset`,
`lean_byte_array_fset`), so there is no mode for one: the build would not catch it.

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

/-- Reads every element of an array and of a byte array of `n + 4` elements in range. -/
@[noinline] def control (n : Nat) : IO UInt32 := do
  let a := Array.range (n + 4)
  let bs := ByteArray.mk (a.map (·.toUInt8))
  let mut sum := 0
  for h : i in [0:a.size] do
    sum := sum + a[i]'(Membership.get_elem_helper h rfl)
  for h : i in [0:bs.size] do
    sum := sum + (bs[i]'(Membership.get_elem_helper h rfl)).toNat
  IO.println s!"control ok ({sum})"
  return 0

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
  | _ =>
    IO.eprintln "usage: assert-rig control|array|bytes"
    return 2

end LeanPdf.Tests.AssertRig

/-- Entry point of `assert-rig`. -/
unsafe def main (args : List String) : IO UInt32 := LeanPdf.Tests.AssertRig.run args
