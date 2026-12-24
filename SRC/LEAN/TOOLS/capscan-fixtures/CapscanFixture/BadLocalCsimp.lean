/-!
# Capscan fixture: a capability behind a **local** `@[csimp]` (task 29.13a)

As `BadCsimp`, but the replacement holds for one section only, and Lean keeps no record of it
beside the compiled code. The scan must fail on the calls of the compiled `CapscanFixture.BadLocalCsimp.run`.
-/

namespace CapscanFixture.BadLocalCsimp

/-- What a reader sees. -/
def quiet (_ : Bool) : BaseIO Unit := pure ()

/-- Planted violation: what runs. -/
def noisy (b : Bool) : BaseIO Unit := if b && !b then discard (IO.getEnv "HOME") else pure ()

theorem quiet_eq_noisy : @quiet = @noisy := by
  funext b
  cases b <;> rfl

section
attribute [local csimp] quiet_eq_noisy

/-- Compiled to a call of `noisy`. -/
def run (b : Bool) : BaseIO Unit := quiet b
end

end CapscanFixture.BadLocalCsimp

/-- Entry point. -/
def main (args : List String) : IO UInt32 := do
  CapscanFixture.BadLocalCsimp.run args.isEmpty
  return 0
