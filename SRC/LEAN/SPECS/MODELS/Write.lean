import LeanPdf.Core.Write.Incremental

/-!
# Model: the encryption side condition of the save theorems (Plan.md §4 C7, §10; Guide C.1)

`EncKept`, moved verbatim from `LeanPdfProof.Spec.Write` (task 19.3c, Decisions 19.3): the
Correctness spec `LeanPdfSpec.writeAnnots_value` is stated with it as a hypothesis, so it lives
in SPECS. Namespace `LeanPdf.Spec.Write` is kept, so its full name is unchanged.
-/

set_option autoImplicit false

namespace LeanPdf.Spec.Write

open LeanPdf LeanPdf.Core
open LeanPdf.Core.Write.Incremental

/-- The original's decryption state is kept by the update in the case task 9.5e proved
(rule W10): the document is unencrypted, or its encryption dictionary is an indirect object
that the update does not write. Task 9.5e2 made it unnecessary (`c7Value'`: the writer's
self-check compares the whole state, `sameState`); kept for the 9.5e statements. -/
def EncKept (doc : Doc.Doc) (p : Plan) : Prop :=
  ∀ st, doc.file.crypt = some st → ∃ r, st.encRef = some r ∧ r.1 ∉ p.keys

end LeanPdf.Spec.Write
