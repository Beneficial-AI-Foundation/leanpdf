import LeanPdf.Shell.App.Links

/-!
# Privacy & Security: shown link addresses

Primary spec (Plan.md §10; the VeriApps Guide's Appendix C.3.1): a link's address is shown in
printable ASCII only. The statement is exactly that of `LeanPdf.Shell.App.Links.uriText_ascii`,
restated by `LeanPdfProof.ForHumans.PrivacySecurity.ShownLinkAddresses`.
-/

namespace LeanPdfSpec

open LeanPdf.Shell.App.Links

/--PRIMARY SPEC
The link formatter produces only visible ASCII characters, from ! through ~, with no spaces. This
rules out invisible controls and non-ASCII look-alikes in the output of uriText. Its code writes
other bytes as percent escapes. The theorem checks the output character range only. Displaying and
copying that result, and opening an address only when the user asks for it, are properties of the
viewer code outside this proof. The topic OpeningLinks covers the opening in the Linux and
Windows viewer.
(primary-spec)
-/
def uriText_ascii : Prop :=
  ∀ (bs : List UInt8), ∀ c ∈ (uriText bs).toList, 0x21 ≤ c.toNat ∧ c.toNat ≤ 0x7E

end LeanPdfSpec
