import Challenge.Definitions.SPECS_FOR_HUMANS.Privacy_and_Security.ShownLinkAddresses

namespace SafePdf.Proofs

/-- The link formatter produces only visible ASCII characters, from ! through ~, with no spaces. This rules out invisible controls and non-ASCII look-alikes in the output of uriText. Its code writes other bytes as percent escapes. The theorem checks the output character range only. Displaying and copying that result and never following an external address are properties of the viewer code outside this proof. -/
theorem uriText_ascii : SafePdfSpec.uriText_ascii := sorry

end SafePdf.Proofs
