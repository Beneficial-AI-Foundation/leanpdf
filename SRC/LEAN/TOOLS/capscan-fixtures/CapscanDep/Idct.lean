/-!
# Capscan fixture: a dependency module with a pure `@[extern]` (task 22.6)

Plays the pinned `jpeg2000` package: `CapscanDep` is not a project module and its `.olean` is not
in the toolchain, so the scan classes it as a dependency. `idct` is foreign code with a pure type
(no `IO`): before task 22.6 only effectful library externs were primitives. `decode` is clean.
Only an `.olean` is produced, so the C symbol never needs to exist.
-/

namespace CapscanDep

/-- Planted: a foreign function with a pure type, in a dependency. -/
@[extern "capscan_dep_idct"] opaque idct : Nat → Nat

/-- Clean dependency code. -/
def decode (n : Nat) : Nat := n * 2 + 1

end CapscanDep
