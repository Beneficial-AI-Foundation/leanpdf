import SafePdf.Core.Allowed
import SafePdfProof.Spec.Planted
import SafePdfSpec
/-! Planted back-imports for the import-direction guard (SRC/TOOLS/test-hygiene.sh, task 19.2a):
the code may import neither the specs nor the proofs. A comment naming `import SafePdfProof` and
the string below are not imports. -/

/-- Not an import: "import SafePdfProof.Spec.Planted". -/
def note : String := "import SafePdfProof.Spec.Planted"
