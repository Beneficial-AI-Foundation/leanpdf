import CapscanDep.Boot

/-!
# Capscan fixture: planted dependency initialiser (task 22.6)

`main` is pure, but the imported dependency module `CapscanDep.Boot` reads the environment in an
`initialize`. The scan must fail.
-/

/-- Entry point (clean by itself). -/
def main (_ : List String) : IO UInt32 := pure 0
