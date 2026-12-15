/-! Planted violation for the hygiene guard's fixtures (SRC/TOOLS/test-hygiene.sh, task 18.5). -/
/-- `xs[0]!` inside an interpolated string. -/
def f (xs : Array Nat) : String := s!"{xs[0]!}"
