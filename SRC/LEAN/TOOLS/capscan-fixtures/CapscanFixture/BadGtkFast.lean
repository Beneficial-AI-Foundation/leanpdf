import LeanGtk.Fast

/-!
# Capscan fixture: a capability behind a local `@[csimp]` in lean-gtk (task 30.8)

`main` calls `LeanGtk.Fast.bad`, compiled to a call of `noisy`, which reads the environment. The scan
must fail.
-/

/-- Entry point. -/
def main (args : List String) : IO UInt32 := do
  LeanGtk.Fast.bad args.isEmpty
  return 0
