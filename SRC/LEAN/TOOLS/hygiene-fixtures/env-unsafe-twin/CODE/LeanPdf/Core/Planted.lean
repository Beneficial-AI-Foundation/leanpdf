import LeanPdf.Shell.Macros
/-! Planted violation for the hygiene guard's fixtures (SRC/TOOLS/test-hygiene.sh, task 18.5). -/
/-- Honest. -/
def honest (k : Nat) : Nat := k
mk_unsafe honest._unsafe_rec
