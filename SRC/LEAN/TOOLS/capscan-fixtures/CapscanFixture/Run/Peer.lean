/-!
# Capscan fixture: the interpreter's own `@[extern]` on a C symbol of lean-gtk (task 30.8)

The same type as in `LeanGtk.Driver.Posix`, other argument names. The comparison must pass.
-/

namespace CapscanFixture.Run.Peer

@[extern "lgtk_connect"] private opaque openSocket (path : @& ByteArray) : IO UInt32

/-- Calls it. -/
def start : IO UInt32 := openSocket .empty

end CapscanFixture.Run.Peer
