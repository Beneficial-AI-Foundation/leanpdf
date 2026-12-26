import LeanPdf.Api
/-! Planted violation of the reach scan's self-test (`SRC/TOOLS/test-hygiene.sh`, task 29.13): the compiler replaces the
definition by an equal one that parses. -/

/-- What a reader sees. -/
def harmless (_ : ByteArray) : Nat := 0

/-- What runs. -/
def parses (b : ByteArray) : Nat :=
  match LeanPdf.Api.openBytes b {} with
  | .ok _ => 0
  | .error _ => 0

@[csimp] theorem harmless_eq : @harmless = @parses := by
  funext b
  unfold harmless parses
  split <;> rfl

def main : IO UInt32 := return (harmless (← IO.FS.readBinFile "a")).toUInt32
