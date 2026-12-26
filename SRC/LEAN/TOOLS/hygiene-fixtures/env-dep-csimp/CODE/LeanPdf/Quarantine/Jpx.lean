import PlantedDep.Fast
/-! Strict module that mentions clean functions only, one of them the toolchain's; the dependency's
`@[csimp]` lemmas replace them when it is compiled (SRC/TOOLS/test-hygiene.sh, task 29.13a). -/

/-- Runs `PlantedDep.sameFast`. -/
def decodeJpx (n : Nat) : Nat := PlantedDep.same n

/-- Runs `PlantedDep.predFast`. -/
def before (n : Nat) : Nat := Nat.pred n

/-- Runs `PlantedDep.first!`. -/
def width (a : Array Nat) : Nat := PlantedDep.first a
