import CapscanFixture.Run.Gtk

/-!
# Capscan fixture: planted use of lean-gtk's driver (task 30.8)

`main` calls only the interpreter, which calls lean-gtk's transport. The scan must fail on the
`@[extern]` and on the file read inside `LeanGtk` (D30 (2)).
-/

/-- Entry point. -/
def main (args : List String) : IO UInt32 := do
  discard <| CapscanFixture.Run.Gtk.start
  return args.length.toUInt32
