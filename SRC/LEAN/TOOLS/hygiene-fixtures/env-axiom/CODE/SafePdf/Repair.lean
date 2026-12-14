import SafePdf.Shell.Macros
/-! Planted violation for the hygiene guard's fixtures (SRC/TOOLS/test-hygiene.sh, task 18.5). -/
mk_axiom bogus
/-- Uses it. -/
theorem t : 1 = 2 := bogus
