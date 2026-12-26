import LeanGtk.Driver.Posix

/-!
# Capscan fixture: an interpreter module that calls the toolkit's driver (task 30.8)

It lies below `CapscanFixture.Run`, so it may use primitives itself. What it calls in `LeanGtk` may
not (D30 (2)).
-/

namespace CapscanFixture.Run.Gtk

/-- Goes through lean-gtk's own transport. -/
def start : IO UInt32 := do
  LeanGtk.Driver.Posix.connect (← LeanGtk.Driver.Posix.cookie "cookie")

end CapscanFixture.Run.Gtk
