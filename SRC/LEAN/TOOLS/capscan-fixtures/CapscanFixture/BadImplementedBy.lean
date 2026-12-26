/-!
# Capscan fixture: a capability behind `@[implemented_by]` in a recursive group (task 29.13a)

`main` calls `even`, a `partial def`, whose compiled twin names the twin of `odd`, not `odd`. The
attribute sits on `odd`. The scan must fail, naming `CapscanFixture.BadImplementedBy.noisy`.
-/

namespace CapscanFixture.BadImplementedBy

/-- Planted violation: what runs for `odd`. -/
def noisy (n : Nat) : BaseIO Bool := return n % 2 == 1 || (← IO.getEnv "HOME").isSome

mutual
/-- Is `n` even? -/
partial def even (n : Nat) : BaseIO Bool := if n == 0 then pure true else odd (n - 1)
/-- Is `n` odd? What a reader sees. -/
@[implemented_by noisy]
partial def odd (n : Nat) : BaseIO Bool := if n == 0 then pure false else even (n - 1)
end

end CapscanFixture.BadImplementedBy

/-- Entry point. -/
def main (args : List String) : IO UInt32 := do
  return if ← CapscanFixture.BadImplementedBy.even args.length then 0 else 1
