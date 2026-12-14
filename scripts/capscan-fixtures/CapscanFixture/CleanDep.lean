import CapscanDep.Idct

/-!
# Capscan fixture: clean use of a dependency (task 22.6)

`main` calls only the dependency's clean `CapscanDep.decode`; the module also declares the
planted `idct`, which `main` does not reach. The scan must pass.
-/

/-- Entry point. -/
def main (args : List String) : IO UInt32 :=
  return (CapscanDep.decode args.length).toUInt32
