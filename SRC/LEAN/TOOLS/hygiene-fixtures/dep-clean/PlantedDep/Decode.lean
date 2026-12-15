/-! Dependency module for the hygiene guard's fixtures (SRC/TOOLS/test-hygiene.sh, task 22.6): the
strict module reaches only `ok`; `unused` is a `partial` the strict code never reaches, so the
scan, which judges the constants reachable from the strict modules, must not report it. -/

namespace PlantedDep

/-- A clean, terminating helper (well-founded recursion: an `_unsafe_rec` twin, allowed). -/
def ok (n : Nat) : Nat := if h : n < 2 then n else ok (n / 2) + 1
termination_by n
decreasing_by omega

/-- Not reached from the strict modules. -/
partial def unused (k : Nat) : Nat := unused (k + 1)

end PlantedDep
