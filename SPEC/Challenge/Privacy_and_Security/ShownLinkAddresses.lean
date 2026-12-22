import Challenge.Definitions.SPECS_FOR_HUMANS.Privacy_and_Security.ShownLinkAddresses

namespace LeanPdf.Proofs

/-- The link formatter produces only visible ASCII characters, from ! through ~, with no spaces. This rules out invisible controls and non-ASCII look-alikes in the output of uriText. Its code writes other bytes as percent escapes. The theorem checks the output character range only. Displaying and copying that result, and opening an address only when the user asks for it, are properties of the viewer code outside this proof. The topic OpeningLinks covers the opening in the Linux and Windows viewer. -/
theorem uriText_ascii : LeanPdfSpec.uriText_ascii := sorry

end LeanPdf.Proofs
