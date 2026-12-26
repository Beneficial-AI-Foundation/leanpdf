/-!
# Capscan fixture: planted wrong `@[extern]`s on C symbols of lean-gtk (task 30.8)

`openSocket` lacks the borrow mark of `LeanGtk.Driver.Posix`: Lean would hand over a reference that C
does not release. `lgtk_gone` is a symbol that lean-gtk does not declare. The comparison must fail on both.
-/

namespace CapscanFixture.Run.BadPeer

@[extern "lgtk_connect"] private opaque openSocket (path : ByteArray) : IO UInt32
@[extern "lgtk_gone"] private opaque gone : IO Unit

/-- Calls them. -/
def start : IO UInt32 := do gone; openSocket .empty

end CapscanFixture.Run.BadPeer
