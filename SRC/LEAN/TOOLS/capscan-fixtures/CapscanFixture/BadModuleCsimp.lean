module

/-!
# Capscan fixture: a local `@[csimp]` in Lean's module format (task 29.19, decoder update)

As `BadLocalCsimp`, in a file that starts with `module`: Lean keeps its compiled code in a file `.ir`
beside the `.olean`. The scan must fail on the calls of the compiled `CapscanFixture.BadModuleCsimp.run`.
-/

namespace CapscanFixture.BadModuleCsimp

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

end CapscanFixture.BadModuleCsimp

/-- Entry point. -/
public def main (args : List String) : IO UInt32 := do
  CapscanFixture.BadModuleCsimp.run args.isEmpty
  return 0
