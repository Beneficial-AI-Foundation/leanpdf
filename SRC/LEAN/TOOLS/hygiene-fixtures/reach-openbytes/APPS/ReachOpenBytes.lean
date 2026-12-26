import LeanPdf.Api
/-! Planted violation of the reach scan's self-test (`SRC/TOOLS/test-hygiene.sh`, task 29.13): the program with the window
parses the document itself. -/

/-- The page count, by a parse in this process. -/
def pageCount (b : ByteArray) : Nat :=
  match LeanPdf.Api.openBytes b {} with
  | .ok d => d.doc.pages.size
  | .error _ => 0

def main : IO UInt32 := return (pageCount (← IO.FS.readBinFile "a")).toUInt32
