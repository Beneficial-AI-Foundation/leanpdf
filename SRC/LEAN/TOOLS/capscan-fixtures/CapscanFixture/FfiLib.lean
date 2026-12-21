import CapscanFixture.Run

/-!
# Capscan fixture: a C-API library (task 18.4; Plan.md §6 "Phase 18")

Plays the role of `LeanPdfFfi`: two `@[export]`s, one pure and one that opens a file through
the interpreter module (an export gets no exemption for going through `Run`: it is called from
C with no reference monitor in front). Its policy (written by `run.sh`) is
`fx_zoom -` and `fx_open fs fs.query` (`IO.FS.readFile` asks the size first). Compiled into a temporary directory by
`SRC/TOOLS/capscan-fixtures/run.sh`; never part of the build.
-/

namespace CapscanFixture.FfiLib

/-- A pure export: the zoom after `n` steps. -/
@[export fx_zoom]
def zoom (pct : USize) (n : USize) : USize := pct + 10 * n

/-- An export that reads a C-passed path (through `Run`). -/
@[export fx_open]
def openPath (p : String) : IO UInt64 := do
  let s ← CapscanFixture.Run.readFile p
  return s.length.toUInt64

end CapscanFixture.FfiLib
