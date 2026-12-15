/-! Planted dependency module for the hygiene guard's fixtures (SRC/TOOLS/test-hygiene.sh, task
22.6): plays the pinned `jpeg2000` package. `PlantedDep` is outside `SafePdf/`, so the source scan
never reads it; the environment scan must find the `partial` because a strict module reaches it
through `wrap`. -/

namespace PlantedDep

/-- Planted violation: a `partial def` in the dependency. -/
partial def spin (k : Nat) : Nat := if k == 0 then 0 else spin (k + 1)

/-- A clean helper of the dependency that calls the planted one (two hops from the strict code). -/
def wrap (k : Nat) : Nat := spin k + 1

end PlantedDep
