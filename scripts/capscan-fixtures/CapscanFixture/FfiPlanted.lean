import CapscanFixture.FfiLib
import CapscanFixture.FfiUtil

/-!
# Capscan fixture: planted capability in an FFI-reachable module (task 18.4)

The `FfiLib` library plus a view export `fx_view_toolbar` whose policy line (`fx_view_toolbar
-`, written by `run.sh`) allows nothing; it reaches `IO.getEnv` through `FfiUtil.theme`. The scan
must fail.
-/

namespace CapscanFixture.FfiPlanted

/-- A view export that should be pure but reaches the planted environment read. -/
@[export fx_view_toolbar]
def viewToolbar (w : USize) : IO String := do
  return s!"{w}:{← CapscanFixture.FfiUtil.theme}"

end CapscanFixture.FfiPlanted
