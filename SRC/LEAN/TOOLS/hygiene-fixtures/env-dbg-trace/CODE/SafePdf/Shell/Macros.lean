/-! Fixture macros in a non-strict module (SRC/TOOLS/test-hygiene.sh, task 18.5; issue #43): the
source scan allows `partial`/`unsafe` here and reads only text, so a strict module that uses these
macros contains none of the forbidden words. -/

/-- Expands to a `partial def`. -/
macro "mk_partial " n:ident : command => `(partial def $n (k : Nat) : Nat := $n (k + 1))

/-- Expands to an `unsafe def`. -/
macro "mk_unsafe " n:ident : command => `(unsafe def $n (k : Nat) : Nat := unsafeCast k)

/-- Expands to a definition compiled as another one. -/
macro "mk_impl " n:ident tgt:ident : command =>
  `(@[implemented_by $tgt] def $n (k : Nat) : Nat := k)

/-- Expands to an axiom. -/
macro "mk_axiom " n:ident : command => `(axiom $n : 1 = 2)

/-- Expands to a foreign function. -/
macro "mk_extern " n:ident : command => `(@[extern "planted_c_fn"] opaque $n : Nat → Nat)

/-- Expands to `admit`. -/
macro "by_admit" : tactic => `(tactic| admit)

/-- Expands to `native_decide`. -/
macro "by_native" : tactic => `(tactic| native_decide)

/-- Expands to a panic. -/
macro "oops" : term => `(panic! "planted")

/-- Expands to a trace. -/
macro "traced " e:term : term => `(dbg_trace "planted"; $e)
