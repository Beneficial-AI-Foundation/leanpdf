/-!
# Capscan fixture: a dependency initialiser (task 22.6)

A dependency module whose `initialize` reads the environment at startup. Before task 22.6 only
project modules' initialisers were roots; a dependency's run at startup too, whether or not
`main` reaches them.
-/

namespace CapscanDep.Boot

/-- Planted: runs at module initialisation, in a dependency. -/
initialize home : Option String ← IO.getEnv "HOME"

end CapscanDep.Boot
