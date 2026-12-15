import SafePdf.Core.Xref.Chain

/-!
# Model: which cross-reference entry an object number resolves to

Plan.md §10 (specification library), §4 S6; ISO 32000-2 §7.5.6 (incremental updates); the
VeriApps Guide's Appendix C.1 (SPECS holds "any definitions needed only to state them"). Moved
verbatim from `SafePdfProof.Spec.Unambiguous` by task 19.3a, keeping its namespace
(`SafePdf.Spec.Unambiguous`), so every proof that uses it is unchanged. The primary spec
`SafePdfSpec.resolveEntry_eq_some_iff` is stated with it.
-/

namespace SafePdf.Spec.Unambiguous

open SafePdf SafePdf.Core.Xref SafePdf.Core.Xref.Chain

/-- **Resolution.** The cross-reference entry of object number `n`: the entry of the newest
revision of the `/Prev` chain that lists `n` (`none` if no revision does), or the error of
loading the chain. -/
def resolveEntry (limits : Limits) (bytes : ByteArray) (n : Nat) :
    Except Error (Option XrefEntry) :=
  match loadChain limits bytes with
  | .ok revs => .ok (lookupEntry n (mergeChain revs).entries)
  | .error e => .error e

end SafePdf.Spec.Unambiguous
