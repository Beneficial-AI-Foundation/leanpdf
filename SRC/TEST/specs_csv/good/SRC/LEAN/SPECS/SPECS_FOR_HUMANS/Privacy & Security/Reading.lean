import Fixture

namespace Fixture.Spec

/--PRIMARY SPEC
Opening a file never changes it.   Not even
when "quotes" appear, or a comma, in the text.
-/
def open_keeps_file : Prop :=
  True

/--SECONDARY SPEC
A secondary spec; never listed.
-/
def internal_detail : Prop := True

/-- A plain docstring. -/
def helper : Nat := 1

/--PRIMARY SPEC
Bad input is refused, never crashes.
-/
@[reducible]

def refuses_bad_input (n : Nat) :
    Prop :=
  n = n

end Fixture.Spec
