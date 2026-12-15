import CapscanDep.Idct

/-!
# Capscan fixture: planted dependency `@[extern]` (task 22.6)

`main` calls the dependency's pure-typed `@[extern]` `CapscanDep.idct`. The scan must fail.
-/

/-- Entry point. -/
def main (args : List String) : IO UInt32 :=
  return (CapscanDep.idct args.length).toUInt32
