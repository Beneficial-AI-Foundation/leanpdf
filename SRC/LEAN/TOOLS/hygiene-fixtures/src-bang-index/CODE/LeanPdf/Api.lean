/-! Planted violation of the hygiene self-test (`SRC/TOOLS/test-hygiene.sh`). -/
def f (xs : Array Nat) : Nat := (xs)[0]!
def g (xs : List Nat) : Nat := xs.head!
