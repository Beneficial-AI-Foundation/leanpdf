/-! Planted dependency module for the hygiene guard's fixtures (SRC/TOOLS/test-hygiene.sh, task
22.6): a **pure-typed** `@[extern]` in the dependency (no `IO` in its type, so the capability scan
of main did not treat it as a primitive). The environment scan must reject it because a strict
module reaches it. Only an `.olean` is produced, so the C symbol never needs to exist. -/

namespace PlantedDep

/-- Planted violation: a foreign function with a pure type. -/
@[extern "planted_dep_idct"] opaque idct : Nat → Nat

end PlantedDep
