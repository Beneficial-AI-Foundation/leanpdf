/-!
# Capscan fixture: a capability behind `@[csimp]` (task 29.13a)

`main` calls `quiet`, whose definition does nothing. The compiler puts `noisy` in its place, which
reads the environment. The scan must fail, naming `CapscanFixture.BadCsimp.noisy`.
-/

namespace CapscanFixture.BadCsimp

/-- What a reader sees. -/
def quiet (_ : Bool) : BaseIO Unit := pure ()

/-- Planted violation: what runs. The branch is never taken, or the two would not be equal. -/
def noisy (b : Bool) : BaseIO Unit := if b && !b then discard (IO.getEnv "HOME") else pure ()

@[csimp] theorem quiet_eq_noisy : @quiet = @noisy := by
  funext b
  cases b <;> rfl

end CapscanFixture.BadCsimp

/-- Entry point. -/
def main (args : List String) : IO UInt32 := do
  CapscanFixture.BadCsimp.quiet args.isEmpty
  return 0
