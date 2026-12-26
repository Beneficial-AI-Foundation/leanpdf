import Challenge.Definitions.SPECS_FOR_HUMANS.Privacy_and_Security.OpeningLinks

namespace LeanPdf.Proofs

/-- In the model of the Lean programs (the Linux and Windows viewer, the rendering worker and the inspector), the operation that hands a web address to the web browser runs only if the dialog for exactly that address returned the answer to open it earlier in the same run, and each such answer allows at most one opening. The address starts with http:// or https://, in capital or small letters, and has only visible ASCII characters, with no spaces. The answer is the model's record of what the dialog returned, not proof that a person clicked. That the dialog shows the address it is given, and that the browser receives that address unchanged, is up to the interpreter, which is trusted and lies outside the proof. The theorem says nothing about where the address leads or what the browser does with it. The macOS app does not run through this model: its handling of links is Swift code and is not covered. -/
theorem web_address_confirmed : LeanPdfSpec.web_address_confirmed := sorry

end LeanPdf.Proofs
