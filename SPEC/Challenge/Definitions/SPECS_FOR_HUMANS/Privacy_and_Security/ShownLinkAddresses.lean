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
The link formatter produces only visible ASCII characters, from ! through ~, with no spaces. This
rules out invisible controls and non-ASCII look-alikes in the output of uriText. Its code writes
other bytes as percent escapes. The theorem checks the output character range only. Displaying and
copying that result and never following an external address are properties of the viewer code
outside this proof.
(primary-spec)
-/
def uriText_ascii : Prop :=
  ∀ (bs : List UInt8), ∀ c ∈ (uriText bs).toList, 0x21 ≤ c.toNat ∧ c.toNat ≤ 0x7E

end SafePdfSpec
