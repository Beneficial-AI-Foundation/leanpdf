import PlantedDep.Ffi
/-! Strict module calling the planted dependency's pure `@[extern]` (scripts/test-hygiene.sh,
task 22.6). -/

/-- Calls the dependency's foreign function. -/
def decodeJpx (n : Nat) : Nat := PlantedDep.idct n
