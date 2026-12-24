import LeanPdf.Api
/-! Planted violation of the reach scan's self-test (`SRC/TOOLS/test-hygiene.sh`, task 29.13): the definition is harmless, the
code that runs in its place parses. -/

/-- What runs. -/
def parses (b : ByteArray) : Nat :=
  match LeanPdf.Api.openBytes b {} with
  | .ok d => d.doc.pages.size
  | .error _ => 0

/-- What a reader and the kernel see. -/
@[implemented_by parses] def harmless (b : ByteArray) : Nat := b.size

def main : IO UInt32 := return (harmless (← IO.FS.readBinFile "a")).toUInt32
