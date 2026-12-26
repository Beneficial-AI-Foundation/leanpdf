import LeanPdf.Shell.FfiMarks
/-! Planted violation of the reach scan's self-test (`SRC/TOOLS/test-hygiene.sh`, task 29.13): an `@[extern]` declaration bound
to the symbol of an export that is no root (a test-only one). -/

/-- Bound by its symbol to `LeanPdf.Shell.FfiMarks.testSave`. -/
@[extern "leanpdf_marks_lean_test_save"]
opaque save (h : LeanPdf.Shell.FfiMarks.Handle) (seed : ByteArray) (date : String) : Except String ByteArray

def main : IO UInt32 := do
  let hs : List LeanPdf.Shell.FfiMarks.Handle := []
  return if hs.any fun h => (save h .empty "").toBool then 1 else 0
