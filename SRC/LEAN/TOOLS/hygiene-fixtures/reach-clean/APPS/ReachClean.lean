import LeanPdf.Shell.App.Xfdf
import LeanPdf.Shell.Worker.Protocol
/-! Clean program of the reach scan's self-test (`SRC/TOOLS/test-hygiene.sh`, task 29.13): what a GUI
may do itself: append the worker's update to the bytes it read, read XFDF under its limits (the
allowed exception), use the worker's facts. -/

/-- A save's bytes: the bytes read, then the worker's update. -/
def assemble (bytes update : ByteArray) : ByteArray := bytes ++ update

/-- Whether XFDF bytes parse. -/
def xfdfOk (lim : LeanPdf.Shell.App.Xfdf.Limits) (bytes : ByteArray) : Bool :=
  (LeanPdf.Shell.App.Xfdf.parse lim bytes).toBool

/-- The page count from the worker's facts. -/
def pages (f : LeanPdf.Shell.Worker.Protocol.DocFacts) : Nat := f.pages.length

def main : IO UInt32 := do
  let b := assemble (← IO.FS.readBinFile "a") (← IO.FS.readBinFile "b")
  let facts : Option LeanPdf.Shell.Worker.Protocol.DocFacts := none
  return if xfdfOk {} b then 0 else (facts.elim 0 pages).toUInt32
