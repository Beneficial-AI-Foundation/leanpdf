import LeanGtk.Fast

/-!
# Capscan fixture: a clean local `@[csimp]` in lean-gtk (task 30.8)

`main` calls `LeanGtk.Fast.clean`, compiled to a call of the clean `fast`. The scan must pass.
-/

/-- Entry point. -/
def main (args : List String) : IO UInt32 :=
  return (LeanGtk.Fast.clean args.length).toUInt32
