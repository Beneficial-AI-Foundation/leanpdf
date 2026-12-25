/-! Planted violation of the hygiene self-test (`SRC/TOOLS/test-hygiene.sh`). -/
partial def loop (n : Nat) : Nat := loop (n + 1)
