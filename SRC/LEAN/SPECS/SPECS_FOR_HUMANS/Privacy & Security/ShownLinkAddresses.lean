import SafePdf.Shell.App.Links

/-!
# Privacy & Security: shown link addresses

Primary spec (Plan.md §10; the VeriApps Guide's Appendix C.3.1): a link's address is shown in
printable ASCII only. The statement is exactly that of `SafePdf.Shell.App.Links.uriText_ascii`,
restated by `SafePdfProof.ForHumans.PrivacySecurity.ShownLinkAddresses`.
-/

namespace SafePdfSpec

open SafePdf.Shell.App.Links

/--PRIMARY SPEC
The function that writes out a link's web or other outside address for display and copying only
produces visible plain keyboard characters (ASCII ! through ~, no spaces); any other byte is
written as a % code. So invisible control characters and look-alike letters from other alphabets
cannot disguise where a link goes. That the viewer only shows such addresses (or copies them on
request) and never opens them is how the program is built, not part of this proof. (primary-spec)
-/
def uriText_ascii : Prop :=
  ∀ (bs : List UInt8), ∀ c ∈ (uriText bs).toList, 0x21 ≤ c.toNat ∧ c.toNat ≤ 0x7E

end SafePdfSpec
