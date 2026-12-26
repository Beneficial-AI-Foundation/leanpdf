import LeanGtk

/-!
# Capscan fixture: planted import of the umbrella of lean-gtk (task 30.8)

The real umbrella imports the sound drivers. The scan must fail (D30 (5)).
-/

/-- Entry point. -/
def main (args : List String) : IO UInt32 := do
  return (LeanGtk.view args.length).toUInt32
