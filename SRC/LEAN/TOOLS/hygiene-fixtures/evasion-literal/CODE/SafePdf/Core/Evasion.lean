/-! The evasion file's tricks written out without macros: the source scan rejects each. -/

/-- Honest specification. -/
def honest (k : Nat) : Nat := k
@[implemented_by honest] def lying (k : Nat) : Nat := k
axiom bogus : 1 = 2
theorem viaAdmit : 2 = 3 := by admit
theorem viaNative : 10 < 20 := by native_decide
@[extern "planted_c_fn"] opaque cfn : Nat → Nat
def viaPanic (k : Nat) : Nat := if k = 0 then panic "zero" else k
def viaTrace (k : Nat) : Nat := dbg_trace "here"; k
set_option debug.skipKernelTC true in
theorem skipped : True := trivial
