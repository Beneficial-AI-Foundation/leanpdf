import LeanPdf.Shell.Macros
/-! Planted violation for the hygiene guard's fixtures (SRC/TOOLS/test-hygiene.sh, task 18.5). -/
/-- Panics on zero. -/
def f (k : Nat) : Nat := if k = 0 then oops else k
