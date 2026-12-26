/-! Planted violation for the hygiene guard's fixtures (SRC/TOOLS/test-hygiene.sh, task 29.29). -/
/-- A `sorry` inside a definition: the bounds proof of an access. No theorem depends on it, so
only a scan that looks at definitions finds it. -/
def d (xs : Array Nat) : Nat := xs[0]'sorry
