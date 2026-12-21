import Challenge.Definitions.SPECS_FOR_HUMANS.Privacy_and_Security.RepairSwitchedOff

namespace LeanPdf.Proofs

/-- With automatic repair switched off, every successfully opened document carries a flag saying it was not repaired. This is the flag returned by Api.openBytes with allowRepair set to false. The separate guarantee about repair attempts concerns the reader's log. -/
theorem openBytes_strict : LeanPdfSpec.openBytes_strict := sorry

/-- With automatic repair switched off, the reader records zero repair attempts and returns the same result and remaining budget as the strict reader. This holds for Core.Open.openFileBLogged and strictOpenB at every starting budget. Documents returned by strictOpenB have the repaired flag set to false (strictOpenB_not_repaired). Api.openBytes calls openFileBLogged through LeanPdf.parseLogged and Session.openLogged with the full budget, then walks the page tree without repair. The theorem openBytes_strict_no_repair covers the zero count in that parse log. The count records attempts, without tracing each step of execution. -/
theorem openFileBLogged_false : LeanPdfSpec.openFileBLogged_false := sorry

end LeanPdf.Proofs
