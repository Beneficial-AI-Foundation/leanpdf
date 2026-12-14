import SafePdf.Api

/-!
# Privacy & Security: repair switched off

Primary specs (Plan.md §10, §4 S7; the VeriApps Guide's Appendix C.3.1): with automatic repair
switched off, nothing is repaired. Each statement is exactly that of the existing theorem in
`SafePdf.Api`, restated by `SafePdfProof.ForHumans.PrivacySecurity.RepairSwitchedOff`.
-/

namespace SafePdfSpec

open SafePdf.Api

/--PRIMARY SPEC
When automatic repair of damaged files is switched off (strict mode), every document that opens
successfully is marked as not repaired. The mark is the opening step's own record; the next entry
says the repair step was not even attempted. (primary-spec)
-/
def openBytes_strict : Prop :=
  ∀ {bytes : ByteArray} {o : OpenOptions} {d : Document},
    o.allowRepair = false → openBytes bytes o = .ok d → d.repaired = false

/--PRIMARY SPEC
With repair switched off, the log the reader keeps while opening any file records zero repair
attempts. This is a statement about that recorded count: strong evidence that the repair step did
not run, not a step-by-step trace of what ran. (primary-spec)
-/
def openBytes_strict_no_repair : Prop :=
  ∀ {bytes : ByteArray} {o : OpenOptions},
    o.allowRepair = false → (SafePdf.parseLogged o.limits bytes o.allowRepair).2.attempts = 0

end SafePdfSpec
