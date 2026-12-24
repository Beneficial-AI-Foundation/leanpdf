import LeanPdf.Doors

/-! A planted spec file for `SRC/TOOLS/challenge.py --selftest`. It is never compiled. -/

namespace LeanPdfSpec

/-- A helper: copied, but no claim of its own. -/
def wide : Nat := 80

/--PRIMARY SPEC
Every door is closed after closing time.
(primary-spec)
-/
def doors_closed : Prop :=
  ∀ d : Door, d.open → d.width < wide

/--PRIMARY SPEC
A closed door
stays closed.
-/
def door_stays : Prop := ∀ d : Door, ¬ d.open → ¬ d.next.open

/--PRIMARY SPEC
A new promise.
-/
def new_promise : Prop := True

end LeanPdfSpec
