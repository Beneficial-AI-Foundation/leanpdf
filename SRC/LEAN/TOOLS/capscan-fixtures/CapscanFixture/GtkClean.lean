import CapscanFixture.Run
import LeanGtk.View

/-!
# Capscan fixture: clean use of lean-gtk (task 30.8)

`main` calls the clean `LeanGtk.view` and reads the clock through `Run`. The scan must pass for a
lean-gtk viewer, and fail for any other executable (D30 (5)).
-/

/-- Entry point. -/
def main (args : List String) : IO UInt32 := do
  discard <| CapscanFixture.Run.now
  return (LeanGtk.view args.length).toUInt32
