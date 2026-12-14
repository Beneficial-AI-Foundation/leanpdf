import SafePdf.Shell.Macros
/-! The auditor's evasion file (issue #43), rebuilt: every trick below passed the source scan
of `d08d672` (macro output and string contents are invisible to it). The environment scan must
report each one. -/

mk_partial loopy
mk_unsafe castly

/-- Honest specification. -/
def honest (k : Nat) : Nat := k
mk_impl lying castly
/-- `#print axioms` reports no axioms here, but the compiled code is `castly`. -/
theorem lying_eq (k : Nat) : lying k = k := rfl

mk_axiom bogus
/-- Uses the planted axiom. -/
theorem useBogus : 1 = 2 := bogus

/-- Proved by `admit`. -/
theorem viaAdmit : 2 = 3 := by by_admit

/-- Proved by `native_decide`. -/
theorem viaNative : 10 < 20 := by by_native

mk_extern cfn

/-- Panics on zero. -/
def viaPanic (k : Nat) : Nat := if k = 0 then oops else k

/-- Traces. -/
def viaTrace (k : Nat) : Nat := traced k

/-- `xs[0]!` inside an interpolated string. -/
def viaBang (xs : Array Nat) : String := s!"{xs[0]!}"
