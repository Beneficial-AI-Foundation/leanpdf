import Std.Time.DateTime.Timestamp

/-!
# The date (task 30.47)

Plan.md §6 "Phase 17 — Capability theorems"; Phase 30, Decision D30 (2) of the ledger. An interpreter module
(`LeanPdf.Shell.Run.*`, where the capability scan allows raw IO): `Backend.currentDate` of the lean-gtk viewer, the
same on Linux, macOS and Windows. The Tk viewer has the date from Tcl and does not use this.
-/

namespace LeanPdf.Shell.Run.Date

/-- The system's date and time of day, in seconds since 1970-01-01 00:00 UTC, whatever the time zone. -/
def current : IO Int := return (← Std.Time.Timestamp.now).toSecondsSinceUnixEpoch.val

end LeanPdf.Shell.Run.Date
