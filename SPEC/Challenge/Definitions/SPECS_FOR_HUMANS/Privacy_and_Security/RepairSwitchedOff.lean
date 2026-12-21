import LeanPdf.Api

/-!
# Privacy & Security: repair switched off

Primary specs (Plan.md §10, §4 S7; the VeriApps Guide's Appendix C.3.1): with automatic repair
switched off, nothing is repaired. Each statement is exactly that of the existing theorem in
`LeanPdf.Api` or `LeanPdf.Core.Open`, restated by `LeanPdfProof.ForHumans.PrivacySecurity.RepairSwitchedOff`.
-/

namespace LeanPdfSpec

open LeanPdf.Api
open LeanPdf.Core.Open (openFileBLogged strictOpenB)

/--PRIMARY SPEC
With automatic repair switched off, every successfully opened document carries a flag saying it
was not repaired. This is the flag returned by Api.openBytes with allowRepair set to false. The
separate guarantee about repair attempts concerns the reader's log.
(primary-spec)
-/
def openBytes_strict : Prop :=
  ∀ {bytes : ByteArray} {o : OpenOptions} {d : Document},
    o.allowRepair = false → openBytes bytes o = .ok d → d.repaired = false

/--PRIMARY SPEC
With automatic repair switched off, the reader records zero repair attempts and returns the same result and remaining budget as the strict reader. This holds for Core.Open.openFileBLogged and strictOpenB at every starting budget. Documents returned by strictOpenB have the repaired flag set to false (strictOpenB_not_repaired). Api.openBytes calls openFileBLogged through LeanPdf.parseLogged and Session.openLogged with the full budget, then walks the page tree without repair. The theorem openBytes_strict_no_repair covers the zero count in that parse log. The count records attempts, without tracing each step of execution.
(primary-spec)
-/
def openFileBLogged_false : Prop :=
  ∀ (limits : LeanPdf.Limits) (budget : LeanPdf.Core.Filter.Budget) (bytes : ByteArray),
    (openFileBLogged limits budget bytes false).1.1 = (strictOpenB limits budget bytes).1 ∧
    (openFileBLogged limits budget bytes false).1.2.1 = (strictOpenB limits budget bytes).2.1 ∧
    (openFileBLogged limits budget bytes false).2.attempts = 0

end LeanPdfSpec
