/-! What the strict rules allow: none of this may be reported by either scan. -/

/-- Well-founded recursion (compiled through an `_unsafe_rec` twin). -/
def halve (n : Nat) : Nat := if h : n < 2 then n else halve (n / 2) + 1
termination_by n
decreasing_by omega

/-- Structural recursion on a nested-free inductive with derived instances (`ctorIdx._impl`). -/
inductive T where
  | a
  | b (n : Nat)
  deriving Repr, BEq, DecidableEq, Inhabited

/-- Interpolation (`s!` is exempt) and checked indexing. -/
def show1 (xs : Array Nat) : String := s!"{xs[0]?.getD 0} {(xs[1]?).isSome}"

/-- An identifier named like the tactic. -/
def Table.admit (n : Nat) : Nat := n

/-- `decide` is the kernel's. -/
theorem small : 10 < 20 := by decide
