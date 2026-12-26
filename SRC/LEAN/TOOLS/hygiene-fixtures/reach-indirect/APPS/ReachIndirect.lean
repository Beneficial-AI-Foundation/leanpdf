import LeanPdf.Api
import LeanPdf.Quarantine.CCITT
import LeanPdf.Quarantine.JBIG2
import LeanPdf.Quarantine.JPX
/-! Planted violation of the reach scan's self-test (`SRC/TOOLS/test-hygiene.sh`, task 29.13): calls through a function in a
structure, a `Thunk`, an instance, a `partial` definition, an initialiser, an export and a constant
that runs `IO`. No call names its target where it is made. -/

open LeanPdf

/-- A record of functions. -/
structure Ops where
  run : ByteArray → Bool

/-- Fills the record. -/
def ops : Ops := { run := fun b => (Api.openBytes b {}).toBool }

/-- A value computed when it is first used. -/
def lazy (b : ByteArray) : Thunk Bool := Thunk.mk fun _ => (Quarantine.DCT.decode {} none b).toBool

class Decoder (α : Type) where
  dec : ByteArray → α

instance : Decoder Bool := ⟨fun b => (Quarantine.CCITT.decode {} {} 1 b).toBool⟩

/-- Its value is a dummy; the code is in its `_unsafe_rec` twin. -/
partial def loop (b : ByteArray) : Bool :=
  if (Quarantine.JBIG2.decode {} 1 1 none b).toBool then true else loop (b.push 0)

initialize hook : IO.Ref (ByteArray → Bool) ←
  IO.mkRef fun b => (Quarantine.JPX.decode {} 1 1 b).toBool

@[export planted_export]
def fromC (b : ByteArray) : Bool := (parseObjectAt {} b 0).toBool

/-- Runs `IO` when the module is initialised. -/
unsafe def atStartImpl : Bool :=
  match unsafeIO (IO.FS.readBinFile "a") with
  | .ok b => (Api.openBytesUser b b {}).toBool
  | .error _ => false

@[implemented_by atStartImpl] opaque atStart : Bool

def main : IO UInt32 := do
  let b ← IO.FS.readBinFile "a"
  let d : Bool := Decoder.dec b
  return if ops.run b || (lazy b).get || d || loop b then 0 else 1
