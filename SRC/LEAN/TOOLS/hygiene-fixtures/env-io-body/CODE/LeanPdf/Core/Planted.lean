/-! Planted violation of the hygiene self-test (`SRC/TOOLS/test-hygiene.sh`). -/
def pureWrapper (n : Nat) : Nat := runST (fun _ => (pure n : ST _ Nat))
