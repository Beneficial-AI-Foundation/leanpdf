import MODELS.FlateWork
import MODELS.Write
import SPECS_FOR_HUMANS.Stability.SizeAndWorkLimits
import SPECS_FOR_HUMANS.Correctness.PageImageAndPositions
import SPECS_FOR_HUMANS.Correctness.SavingNotes
import SPECS_FOR_HUMANS.Correctness.TextAndSearch
import SPECS_FOR_HUMANS.Correctness.UndoAndRedo
import SECONDARY_SPECS.MemoryBookkeeping

/-!
# SafePdfSpec — what is promised about safe-pdf

Umbrella module of the specification library `SafePdfSpec` (`SRC/LEAN/SPECS`; Plan.md §10, the
VeriApps Guide's Appendix C.1). It imports only the code (`SafePdf.*`), never the proofs
(`SafePdfProof.*`). The statements arrive with task 19.3: primary specs under
`SPECS_FOR_HUMANS/<Category>/`, secondary specs under `SECONDARY_SPECS/`, and the reference
models they need under `MODELS/`. Until then this module holds no declarations.
-/
