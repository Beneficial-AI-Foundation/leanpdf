import LeanGtk.View

/-!
# Capscan fixture: planted import of lean-gtk that nothing uses (task 30.8)

`main` reaches no constant of `LeanGtk`. The scan must still fail for an executable that is not the
lean-gtk viewer.
-/

/-- Entry point. -/
def main (args : List String) : IO UInt32 := do
  return args.length.toUInt32
