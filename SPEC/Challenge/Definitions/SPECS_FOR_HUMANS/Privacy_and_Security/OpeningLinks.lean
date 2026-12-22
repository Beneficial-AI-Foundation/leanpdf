import LeanPdf.Shell.Effect

/-!
# Privacy & Security: opening links in the web browser

Primary spec (Plan.md §10, ledger Decision D28 (8); the VeriApps Guide's Appendix C.3.1): in the
model of the Lean programs' operations, a web address goes to the browser only after the user
confirmed exactly that address. The statement is exactly that of
`LeanPdf.Shell.Effect.web_address_confirmed`, restated by
`LeanPdfProof.ForHumans.PrivacySecurity.OpeningLinks`.
-/

namespace LeanPdfSpec

open LeanPdf.Shell.Effect

/--PRIMARY SPEC
In the model of the Lean programs (the Linux and Windows viewer, the rendering worker and the
inspector), the operation that hands a web address to the web browser runs only if the dialog for
exactly that address returned the answer to open it earlier in the same run, and each such answer
allows at most one opening. The address starts with http:// or https://, in capital or small
letters, and has only visible ASCII characters, with no spaces. The answer is the model's record
of what the dialog returned, not proof that a person clicked. That the dialog shows the address it
is given, and that the browser receives that address unchanged, is up to the interpreter, which is
trusted and lies outside the proof. The theorem says nothing about where the address leads or what
the browser does with it. The macOS app does not run through this model: its handling of links is
Swift code and is not covered.
(primary-spec)
-/
def web_address_confirmed : Prop :=
  ∀ {α : Type} (mc : MonitorConfig) (p : App α) (c : Config),
    App.Reach mc p c → ∀ (pre post : List Event) (address : String),
    c.trace = pre ++ Event.issue (Op.openUri address) :: post →
    Event.ret (Op.askUri address) .openInBrowser ∈ pre ∧
    (pre.filterMap Event.openedUri).count address <
      (pre.filterMap Event.confirmedUri).count address ∧
    (∀ ch ∈ address.toList, 0x21 ≤ ch.toNat ∧ ch.toNat ≤ 0x7E) ∧
    ("http://".toList <+: address.toList.map Char.toLower ∨
      "https://".toList <+: address.toList.map Char.toLower)

end LeanPdfSpec
