module

/-!
# Capscan fixture: planted startup IO in Lean's module format (task 29.19, decoder update)

`main` is pure, but an `initialize` reads the environment at startup. The scan roots every
project `[init]` function, so it must fail.
-/

namespace CapscanFixture.BadModuleInit

/-- Planted violation: runs at module initialisation, not reachable from `main`. -/
initialize home : Option String ← IO.getEnv "HOME"

end CapscanFixture.BadModuleInit

/-- Entry point (clean by itself). -/
public def main (_ : List String) : IO UInt32 := pure 0
