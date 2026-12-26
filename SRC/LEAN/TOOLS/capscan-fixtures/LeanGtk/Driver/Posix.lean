/-!
# Capscan fixture: the transport of the stand-in for lean-gtk (task 30.8)

Like lean-gtk's own: a private `@[extern]` and a public function over it; and a function that reads a
file. Only an `.olean` is produced, so the C symbols never need to exist.
-/

namespace LeanGtk.Driver.Posix

@[extern "lgtk_connect"] private opaque openFd (name : @& ByteArray) : IO UInt32

/-- Planted: a foreign function reached inside the toolkit. -/
def connect (name : ByteArray) : IO UInt32 := openFd name

/-- Planted: a file read inside the toolkit. -/
def cookie (path : String) : IO ByteArray := IO.FS.readBinFile path

end LeanGtk.Driver.Posix
