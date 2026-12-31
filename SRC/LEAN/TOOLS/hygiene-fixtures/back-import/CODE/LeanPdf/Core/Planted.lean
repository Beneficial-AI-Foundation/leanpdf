import LeanPdf.Core.Allowed
import LeanPdfProof.Spec.Planted
import LeanPdfSpec
import SPECS_FOR_HUMANS.«Privacy & Security».Planted
import MODELS.Planted
import LeanPdfGtkProof.Planted
/-! Planted back-imports for the import-direction guard (SRC/TOOLS/test-hygiene.sh, task 19.2a):
the code may import neither the specs nor the proofs. A comment naming `import LeanPdfProof` and
the string below are not imports. -/

/-- Not an import: "import LeanPdfProof.Spec.Planted". -/
def note : String := "import LeanPdfProof.Spec.Planted"
