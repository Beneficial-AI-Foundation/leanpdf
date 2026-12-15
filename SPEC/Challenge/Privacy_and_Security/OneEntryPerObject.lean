import Challenge.Definitions.SPECS_FOR_HUMANS.Privacy_and_Security.OneEntryPerObject

namespace SafePdf.Proofs

/-- A PDF object's number can appear in several saved revisions. A lookup finds an entry exactly when the history reads successfully and some revision lists that number. The newest such revision wins, even if it marks the object as deleted. This describes resolveEntry, a reference lookup over the unbudgeted revision reader loadChain. The viewers and API use loadChainB, which charges decodes to a budget. The theorem loadChainB_eq equates its result with loadChain only for a starting budget of at least maxRevisions × (maxFilters + 1) × (maxDecodedStreamBytes + file size). At the defaults that requires 9 TiB plus 36,864 bytes per byte of the file, far above the 1 GiB available per operation. No theorem establishes this lookup rule at Api.openBytes. It concerns strict opening only. With repair enabled, a nonfinal error can instead lead to an index rebuilt by scanning the file. -/
theorem resolveEntry_eq_some_iff : SafePdfSpec.resolveEntry_eq_some_iff := sorry

end SafePdf.Proofs
