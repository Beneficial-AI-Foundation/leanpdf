import PlantedDep.Decode
/-! Strict module calling a clean dependency function (scripts/test-hygiene.sh, task 22.6). -/

/-- Calls the dependency's clean helper. -/
def decodeJpx (n : Nat) : Nat := PlantedDep.ok n
