import SafePdf.Api

/-!
# Privacy & Security: repair switched off

Primary specs (Plan.md §10, §4 S7; the VeriApps Guide's Appendix C.3.1): with automatic repair
switched off, nothing is repaired. Each statement is exactly that of the existing theorem in
`SafePdf.Api` or `SafePdf.Core.Open`, restated by `SafePdfProof.ForHumans.PrivacySecurity.RepairSwitchedOff`.
-/

namespace SafePdfSpec

open SafePdf.Api
open SafePdf.Core.Open (openFileBLogged strictOpenB)

/--PRIMARY SPEC
When automatic repair of damaged files is switched off (strict mode), every document that opens
successfully is marked as not repaired. The mark is the opening step's own record; the next entry
says the repair step was not even attempted. (primary-spec)
-/
def openBytes_strict : Prop :=
  ∀ {bytes : ByteArray} {o : OpenOptions} {d : Document},
    o.allowRepair = false → openBytes bytes o = .ok d → d.repaired = false

/--PRIMARY SPEC
With automatic repair switched off, the reader records zero repair attempts and returns the same result and remaining budget as the strict reader. This holds for Core.Open.openFileBLogged and strictOpenB at every starting budget. Documents returned by strictOpenB have the repaired flag set to false (strictOpenB_not_repaired). Api.openBytes calls openFileBLogged through SafePdf.parseLogged and Session.openLogged with the full budget, then walks the page tree without repair. The theorem openBytes_strict_no_repair covers the zero count in that parse log. The count records attempts, without tracing each step of execution.
(primary-spec)
-/
def openFileBLogged_false : Prop :=
  ∀ (limits : SafePdf.Limits) (budget : SafePdf.Core.Filter.Budget) (bytes : ByteArray),
    (openFileBLogged limits budget bytes false).1.1 = (strictOpenB limits budget bytes).1 ∧
    (openFileBLogged limits budget bytes false).1.2.1 = (strictOpenB limits budget bytes).2.1 ∧
    (openFileBLogged limits budget bytes false).2.attempts = 0

end SafePdfSpec
