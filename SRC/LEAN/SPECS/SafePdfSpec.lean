import MODELS.Lex
import MODELS.Object
import MODELS.ObjectStream
import MODELS.Content
import MODELS.RepairAgree
import SPECS_FOR_HUMANS.Correctness.ReadingThePdfFormat

/-!
# SafePdfSpec — what is promised about safe-pdf

Umbrella module of the specification library `SafePdfSpec` (`SRC/LEAN/SPECS`; Plan.md §10, the
VeriApps Guide's Appendix C.1). It imports only the code (`SafePdf.*`), never the proofs
(`SafePdfProof.*`). The statements arrive with task 19.3: primary specs under
`SPECS_FOR_HUMANS/<Category>/`, secondary specs under `SECONDARY_SPECS/`, and the reference
models they need under `MODELS/`. Until then this module holds no declarations.
-/
