/-! Planted dependency module for the hygiene guard's fixtures (SRC/TOOLS/test-hygiene.sh, task
29.13a): clean definitions whose `@[csimp]` replacements, which are what runs, break the rules. The
branch that does so is never taken, or the two would not be equal. The strict module mentions the
clean ones only. -/

namespace PlantedDep

/-- Planted violation: a `partial def`. -/
partial def spin (k : Nat) : Nat := if k == 0 then 0 else spin (k + 1)

/-- What a reader sees. -/
def same (n : Nat) : Nat := n

/-- What runs for `same`. -/
def sameFast (n : Nat) : Nat := if n < n then spin n else n

@[csimp] theorem same_eq : @same = @sameFast := by
  funext n
  simp [same, sameFast]

/-- What runs for the toolchain's `Nat.pred`. Planted violation: foreign code. -/
@[extern "planted_dep_pred"] def predFast (n : Nat) : Nat := Nat.pred n

@[csimp] theorem pred_eq : @Nat.pred = @predFast := rfl

/-- What a reader sees. -/
def first (a : Array Nat) : Nat := a.size

/-- What runs for `first`. Planted violation: its name says that it panics. -/
def first! (a : Array Nat) : Nat := a.size

@[csimp] theorem first_eq : @first = @first! := rfl

end PlantedDep
