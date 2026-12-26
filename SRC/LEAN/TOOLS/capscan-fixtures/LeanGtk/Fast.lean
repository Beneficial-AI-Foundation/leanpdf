/-!
# Capscan fixture: local `@[csimp]` replacements in the stand-in for lean-gtk (task 30.8)

As lean-gtk does for speed. Only the compiled code shows that `clean` calls `fast` and that `bad` calls
`noisy`; the scan must follow both.
-/

namespace LeanGtk.Fast

/-- What a reader sees. -/
def slow (n : Nat) : Nat := n + n

/-- What runs. -/
def fast (n : Nat) : Nat := 2 * n

theorem slow_eq_fast : @slow = @fast := by
  funext n
  simp only [slow, fast]
  omega

/-- What a reader sees. -/
def quiet (_ : Bool) : BaseIO Unit := pure ()

/-- Planted violation: what runs. -/
def noisy (b : Bool) : BaseIO Unit := if b && !b then discard (IO.getEnv "HOME") else pure ()

theorem quiet_eq_noisy : @quiet = @noisy := by
  funext b
  cases b <;> rfl

section
attribute [local csimp] slow_eq_fast quiet_eq_noisy

/-- Compiled to a call of `fast`. -/
def clean (n : Nat) : Nat := slow n

/-- Compiled to a call of `noisy`. -/
def bad (b : Bool) : BaseIO Unit := quiet b
end

end LeanGtk.Fast
