import CapscanFixture.FfiLib

/-!
# Capscan fixture: an `@[extern]` that is another module's `@[export]` (task 29.13a)

`fx_count` calls the C symbol `fx_open`, which is `FfiLib.openPath`, a Lean function that reads a
file. Its policy line (written by `run.sh`) names the `@[extern]` only. The scan must fail: `fx_count`
reaches `fs`.
-/

namespace CapscanFixture.FfiPair

/-- The same function through its C symbol. -/
@[extern "fx_open"] opaque openC (p : String) : IO UInt64

/-- Planted violation: reads a file, through C. -/
@[export fx_count]
def count (p : String) : IO UInt64 := openC p

end CapscanFixture.FfiPair
