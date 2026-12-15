/-!
# Capscan fixture: a helper module reachable from a C-API export (task 18.4)

`theme` looks pure but reads an environment variable: the planted capability reference. It is
reached from `FfiPlanted.viewToolbar`, whose policy line says it reaches nothing, so the scan
must fail with `fx_view_toolbar: reaches env`.
-/

namespace CapscanFixture.FfiUtil

/-- Planted capability: an environment read in a helper module. -/
def theme : IO String := do
  return (← IO.getEnv "FX_THEME").getD "light"

end CapscanFixture.FfiUtil
