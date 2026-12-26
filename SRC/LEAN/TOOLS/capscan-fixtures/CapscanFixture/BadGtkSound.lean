import LeanGtk.Audio.Mix

/-!
# Capscan fixture: planted import of a sound module of lean-gtk (task 30.8)

`main` does not use it: the import is enough to link it. The scan must fail (D30 (6)).
-/

/-- Entry point. -/
def main (args : List String) : IO UInt32 := do
  return args.length.toUInt32
