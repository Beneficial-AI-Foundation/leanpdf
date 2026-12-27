import LeanPdf.Shell.Effect

/-!
# Privacy & Security: opening links in the web browser

Primary specs (Plan.md §10, ledger Decision D28 (8); the VeriApps Guide's Appendix C.3.1): in the
model of the Lean programs' operations, a web address goes to the browser only after the user
confirmed exactly that address. The statements are exactly those of
`LeanPdf.Shell.Effect.web_address_confirmed` and `web_address_confirmed_tk`, restated by
`LeanPdfProof.ForHumans.PrivacySecurity.OpeningLinks`.
-/

namespace LeanPdfSpec

open LeanPdf.Shell.Effect

/--PRIMARY SPEC
In the model of the Lean programs (the Tcl/Tk viewer for Linux and Windows, the additional viewer built
on the lean-gtk window toolkit, the rendering worker and the inspector), the operation that hands a web
address to the web browser runs only if exactly that address was confirmed earlier in the same run:
the dialog for it returned the answer to open it, or the lean-gtk viewer reported that the user agreed
in its own window. Each confirmation allows at most one opening. The address starts with http:// or
https://, in capital or small letters, and has only visible ASCII characters, with no spaces. The
confirmation is the model's record, not proof that a person clicked; in the lean-gtk viewer it is that
viewer's own report, and this entry does not show that the report is true. The next entry says that the
other programs need the dialog's answer. That the dialog shows the address it is given, and that the
browser receives that address unchanged, is up to the interpreter, which is trusted and lies outside the
proof. The theorem says nothing about where the address leads or what
the browser does with it. The macOS app does not run through this model: its handling of links is
Swift code and is not covered.
(primary-spec)
-/
def web_address_confirmed : Prop :=
  ∀ {α : Type} (mc : MonitorConfig) (p : App α) (c : Config),
    App.Reach mc p c → ∀ (pre post : List Event) (address : String),
    c.trace = pre ++ Event.issue (Op.openUri address) :: post →
    (Event.ret (Op.askUri address) .openInBrowser ∈ pre ∨
      Event.issue (Op.windowAnswer (.link address)) ∈ pre) ∧
    (pre.filterMap Event.openedUri).count address <
      (pre.filterMap Event.confirmedUri).count address ∧
    (∀ ch ∈ address.toList, 0x21 ≤ ch.toNat ∧ ch.toNat ≤ 0x7E) ∧
    ("http://".toList <+: address.toList.map Char.toLower ∨
      "https://".toList <+: address.toList.map Char.toLower)

/--PRIMARY SPEC
This is about the Lean programs without the lean-gtk window toolkit: the Tcl/Tk viewer for Linux and
Windows, the rendering worker and the inspector. In their model the operation that hands a web address
to the web browser runs only if the dialog for exactly that address returned the answer to open it
earlier in the same run; a program's own report that the user agreed is not enough here. Each such
answer allows at most one opening. The address starts with http:// or https://, in capital or small
letters, and has only visible ASCII characters, with no spaces. The answer is the model's record
of what the dialog returned, not proof that a person clicked. That the dialog shows the address it
is given, and that the browser receives that address unchanged, is up to the interpreter, which is
trusted and lies outside the proof. The theorem says nothing about where the address leads or what
the browser does with it. The macOS app does not run through this model: its handling of links is
Swift code and is not covered.
(primary-spec)
-/
def web_address_confirmed_tk : Prop :=
  ∀ {α : Type} (mc : MonitorConfig) (p : App α) (c : Config), mc.toolkit = .tk →
    App.Reach mc p c → ∀ (pre post : List Event) (address : String),
    c.trace = pre ++ Event.issue (Op.openUri address) :: post →
    Event.ret (Op.askUri address) .openInBrowser ∈ pre ∧
    (pre.filterMap Event.openedUri).count address <
      (pre.filterMap Event.confirmedUri).count address ∧
    (∀ ch ∈ address.toList, 0x21 ≤ ch.toNat ∧ ch.toNat ≤ 0x7E) ∧
    ("http://".toList <+: address.toList.map Char.toLower ∨
      "https://".toList <+: address.toList.map Char.toLower)

end LeanPdfSpec
