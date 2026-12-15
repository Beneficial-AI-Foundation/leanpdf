import PlantedDep.Decode
/-! Strict module calling the planted dependency (SRC/TOOLS/test-hygiene.sh, task 22.6). The module
itself is clean; the `partial` sits in the dependency, two calls away. -/

/-- Calls the dependency's helper. -/
def decodeJpx (n : Nat) : Nat := PlantedDep.wrap n
