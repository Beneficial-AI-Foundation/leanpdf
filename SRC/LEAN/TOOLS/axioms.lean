/-
Axiom audit, run by `SRC/TOOLS/check-hygiene.sh` via `lake env lean SRC/LEAN/TOOLS/axioms.lean`.

Every top-level theorem of the project must depend only on `propext`, `Classical.choice` and
`Quot.sound` (CLAUDE.md, Plan.md section 3).  The guard parses the output below and fails on any
other axiom, including `sorryAx`.

To add a check: import the module that defines the theorem, then add one line
    #print axioms Namespace.theorem_name
Keep one line per top-level theorem (spec equivalences, totality and bound theorems).

Since task 18.3 these lines are **pins**, not the audit's coverage: `SRC/LEAN/TOOLS/axiom-audit.lean`
checks every declaration of every `LeanPdf*` module by rule, listed or not. The pins keep the
named top-level theorems' names stable (a renamed or deleted pinned theorem fails to elaborate).
This file is outside the library and is never imported.
-/
import LeanPdf
import LeanPdfProof
import LeanPdf.Shell.App.TclLemmas
import LeanPdf.Shell.App.View
import LeanPdf.Shell.App.Marks
import LeanPdf.Shell.App.Bubble
import LeanPdf.Shell.App.Select
import LeanPdf.Shell.App.Links
import LeanPdf.Shell.App.Toolbar
import LeanPdf.Shell.App.Budget
import LeanPdf.Shell.Worker.Serve
import LeanPdf.Shell.Worker.Protocol
import LeanPdf.Shell.Effect
import LeanPdf.Shell.App.Menu
import LeanPdf.Shell.Worker.Startup
import LeanPdf.Shell.App.Note
import LeanPdf.Shell.Worker.ClientApp

-- Smoke check on a definition that exists today; replace/extend as theorems land.
#print axioms LeanPdf.Limits.default

-- Phase 1, task 1.1: object model (SRC/LEAN/CODE/LeanPdf/Core/Object.lean)
#print axioms LeanPdf.Decimal.normalizeAux_isCanonical
#print axioms LeanPdf.Decimal.normalize_isCanonical
#print axioms LeanPdf.Decimal.normalizeAux_value
#print axioms LeanPdf.Decimal.normalize_value
#print axioms LeanPdf.Decimal.normalizeAux_of_isCanonical
#print axioms LeanPdf.Decimal.normalize_of_isCanonical
#print axioms LeanPdf.Decimal.normalize_normalize
#print axioms LeanPdf.Dict.lookup_mem
#print axioms LeanPdf.Dict.lookup_of_mem
#print axioms LeanPdf.PdfObject.eq_of_beq
#print axioms LeanPdf.PdfObject.eq_of_beqList
#print axioms LeanPdf.PdfObject.eq_of_beqDict
#print axioms LeanPdf.PdfObject.beq_self
#print axioms LeanPdf.PdfObject.beqList_self
#print axioms LeanPdf.PdfObject.beqDict_self
#print axioms LeanPdf.PdfObject.depth_le_depthList
#print axioms LeanPdf.PdfObject.depth_le_depthDict
#print axioms LeanPdf.PdfObject.depth_lt_array
#print axioms LeanPdf.PdfObject.depth_lt_dict
#print axioms LeanPdf.PdfObject.size_pos
#print axioms LeanPdf.PdfObject.size_le_sizeList
#print axioms LeanPdf.PdfObject.size_le_sizeDict
#print axioms LeanPdf.PdfObject.size_lt_array
#print axioms LeanPdf.PdfObject.size_lt_dict
#print axioms LeanPdf.PdfObject.sizeOf_lt_array
#print axioms LeanPdf.PdfObject.sizeOf_lt_dict
#print axioms LeanPdf.PdfObject.Canonical.of_mem_array
#print axioms LeanPdf.PdfObject.Canonical.of_mem_dict
#print axioms LeanPdf.PdfObject.Canonical.keys_nodup
#print axioms LeanPdf.PdfObject.realOf_canonical

-- Phase 1, task 1.2: lexer spec (SRC/LEAN/PROOFS/LeanPdfProof/Spec/Lex.lean)
#print axioms LeanPdf.Spec.Lex.skipWs_length_le
#print axioms LeanPdf.Spec.Lex.skipComment_length_le
#print axioms LeanPdf.Spec.Lex.regularRun_snd_length_le
#print axioms LeanPdf.Spec.Lex.litBody_length_lt
#print axioms LeanPdf.Spec.Lex.hexBody_length_le
#print axioms LeanPdf.Spec.Lex.nextAt_consumes
#print axioms LeanPdf.Spec.Lex.next_consumes
#print axioms LeanPdf.Spec.Lex.nextAt_nil
#print axioms LeanPdf.Spec.Lex.next_eq_none_of_skipWs_nil
#print axioms LeanPdf.Spec.Lex.next_white
#print axioms LeanPdf.Spec.Lex.skipComment_append
#print axioms LeanPdf.Spec.Lex.skipWs_comment
#print axioms LeanPdf.Spec.Lex.next_comment

-- Phase 1, task 1.3: tokenizer (SRC/LEAN/CODE/LeanPdf/Core/Lex.lean)
#print axioms LeanPdf.Core.Lex.next_pos
#print axioms LeanPdf.Core.Lex.litStr_bounds
#print axioms LeanPdf.Core.Lex.hexStr_bounds
#print axioms LeanPdf.Core.Lex.nameRun_bounds
#print axioms LeanPdf.Core.Lex.readRun_bounds
#print axioms LeanPdf.Core.Lex.lt_escapeAt

-- Phase 1, task 1.4: object grammar spec (SRC/LEAN/PROOFS/LeanPdfProof/Spec/Object.lean)
#print axioms LeanPdf.Spec.Object.parse_eq_ok_iff
#print axioms LeanPdf.Spec.Object.parse_isError_iff
#print axioms LeanPdf.Spec.Object.Parses.unique
#print axioms LeanPdf.Spec.Object.Parses.depth_le
#print axioms LeanPdf.Spec.Object.parse_depth_le
#print axioms LeanPdf.Spec.Object.Parses.length_lt
#print axioms LeanPdf.Spec.Object.parse_length_lt
#print axioms LeanPdf.Spec.Object.Parses.canonical

-- Phase 1, task 1.5: object parser (SRC/LEAN/CODE/LeanPdf/Core/ObjParse.lean)
#print axioms LeanPdf.Core.ObjParse.parseObject_pos
#print axioms LeanPdf.Core.ObjParse.parseObject_depth
#print axioms LeanPdf.Core.ObjParse.parseObject_dict_keys_nodup
#print axioms LeanPdf.Core.ObjParse.parseObj_pos
#print axioms LeanPdf.Core.ObjParse.parseObj_depth

-- Phase 1, task 1.6: lexer equivalence, C5 (SRC/LEAN/PROOFS/LeanPdfProof/Spec/LexEquiv.lean)
#print axioms LeanPdf.Spec.LexEquiv.next_eq
#print axioms LeanPdf.Spec.LexEquiv.lexAll_eq
#print axioms LeanPdf.Spec.LexEquiv.tokenAt_eq
#print axioms LeanPdf.Spec.LexEquiv.litStr_eq
#print axioms LeanPdf.Spec.LexEquiv.hexStr_eq
#print axioms LeanPdf.Spec.LexEquiv.nameRun_eq
#print axioms LeanPdf.Spec.LexEquiv.parseNumber_eq
#print axioms LeanPdf.Spec.LexEquiv.skipWs_rest
#print axioms LeanPdf.Spec.LexEquiv.readRun_eq

-- Phase 1, task 1.7: printer + round trip (SRC/LEAN/PROOFS/LeanPdfProof/Spec/RoundTrip.lean)
#print axioms LeanPdf.Spec.RoundTrip.lexAll_print
#print axioms LeanPdf.Spec.RoundTrip.parse_printTokens
#print axioms LeanPdf.Spec.RoundTrip.roundTrip_spec
#print axioms LeanPdf.Spec.RoundTrip.roundTrip_core
#print axioms LeanPdf.Spec.RoundTrip.roundTrip_core_spec

-- Phase 1, task 1.8: object parser equivalence, C5 (SRC/LEAN/PROOFS/LeanPdfProof/Spec/ObjEquiv.lean)
#print axioms LeanPdf.Spec.ObjEquiv.parseObj_ok_iff
#print axioms LeanPdf.Spec.ObjEquiv.parseObj_error_iff
#print axioms LeanPdf.Spec.ObjEquiv.parseObj_ok_iff_lexAll
#print axioms LeanPdf.Spec.ObjEquiv.parseObj_error_iff_lexAll
#print axioms LeanPdf.Spec.ObjEquiv.parseObj_of_spec_full
#print axioms LeanPdf.Spec.ObjEquiv.parseObj_of_spec_full_size
#print axioms LeanPdf.Spec.ObjEquiv.parseObj_of_parses_full
#print axioms LeanPdf.Spec.ObjEquiv.lexFrom_of_lexAll

-- Phase 1, M1 headline: parseObject (print o) = o (SRC/LEAN/PROOFS/LeanPdfProof/Spec/RoundTripCore.lean)
#print axioms LeanPdf.Spec.RoundTripCore.parseObject_print

-- Phase 2, task 2.1: classic xref table + trailer (SRC/LEAN/CODE/LeanPdf/Core/Xref.lean)
#print axioms LeanPdf.Core.Xref.entryAt_eq
#print axioms LeanPdf.Core.Xref.header_pos
#print axioms LeanPdf.Core.Xref.entries_ok
#print axioms LeanPdf.Core.Xref.sections_ok
#print axioms LeanPdf.Core.Xref.XrefSection.keys_nodup
#print axioms LeanPdf.Core.Xref.parseXrefTable_inUse_lt
#print axioms LeanPdf.Core.Xref.parseXrefTable_gen_le
#print axioms LeanPdf.Core.Xref.parseXrefTable_length_le
#print axioms LeanPdf.Core.Xref.parseXrefTable_nodup
#print axioms LeanPdf.Core.Xref.parseXrefTable_pos
#print axioms LeanPdf.Core.Xref.findStartxref_lt

-- Phase 2, task 2.2: /Prev chain termination (SRC/LEAN/PROOFS/LeanPdfProof/Spec/XrefTerm.lean)
#print axioms LeanPdf.Spec.XrefTerm.loadChain_terminates
#print axioms LeanPdf.Spec.XrefTerm.loadChain_offsets_nodup
#print axioms LeanPdf.Spec.XrefTerm.loadChain_offsets_lt
#print axioms LeanPdf.Spec.XrefTerm.loadChain_length_le
#print axioms LeanPdf.Spec.XrefTerm.loadChain_ok_reach
#print axioms LeanPdf.Spec.XrefTerm.loadChain_cycle_rejected
#print axioms LeanPdf.Spec.XrefTerm.loadChainCounted_calls_le
#print axioms LeanPdf.Spec.XrefTerm.loadChain_reads_bounded
#print axioms LeanPdf.Spec.XrefTerm.loadChainCounted_fst
#print axioms LeanPdf.Spec.XrefTerm.mergeChain_lookup
#print axioms LeanPdf.Core.Xref.Chain.length_lt_of_fresh
#print axioms LeanPdf.Core.Xref.Chain.mergeTwo_sorted

-- Phase 2, task 2.3: indirect /Length (SRC/LEAN/CODE/LeanPdf/Core/Xref/Length.lean)
#print axioms LeanPdf.Core.Xref.Length.resolveLength_calls_le
#print axioms LeanPdf.Core.Xref.Length.resolveLength_self
#print axioms LeanPdf.Core.Xref.Length.lengthDict_self
#print axioms LeanPdf.Core.Xref.Length.parseIndirectResolved_pos
#print axioms LeanPdf.Core.Xref.Length.parseIndirectResolved_data

-- Phase 2, task 2.6: repair path (SRC/LEAN/CODE/LeanPdf/Repair.lean)
#print axioms LeanPdf.Repair.scanAttempts_le
#print axioms LeanPdf.Repair.scanFailures_le
#print axioms LeanPdf.Repair.scanObjects_length_le
#print axioms LeanPdf.Repair.scanObjects_header
#print axioms LeanPdf.Repair.scanObjects_offset_lt
#print axioms LeanPdf.Repair.scanObjects_sorted
#print axioms LeanPdf.Repair.scanObjects_keys_nodup
#print axioms LeanPdf.Repair.repair_ok
#print axioms LeanPdf.Repair.repair_offset_lt
#print axioms LeanPdf.Repair.repair_length_le
#print axioms LeanPdf.Repair.repair_keys_nodup

-- Phase 3, task 3.1: FlateDecode (SRC/LEAN/CODE/LeanPdf/Core/Filter/Flate.lean)
#print axioms LeanPdf.Core.Filter.Flate.inflate_size_le
#print axioms LeanPdf.Core.Filter.Flate.zlibDecode_size_le
#print axioms LeanPdf.Core.Filter.Flate.flateDecode_size_le
#print axioms LeanPdf.Core.Filter.Flate.copyBack_size

-- Phase 3, task 3.2: PNG/TIFF predictors (SRC/LEAN/CODE/LeanPdf/Core/Filter/Predictor.lean)
#print axioms LeanPdf.Core.Filter.Predictor.decodePng_exact
#print axioms LeanPdf.Core.Filter.Predictor.decodePng_size
#print axioms LeanPdf.Core.Filter.Predictor.decodePng_size_le
#print axioms LeanPdf.Core.Filter.Predictor.decodeTiff2_size
#print axioms LeanPdf.Core.Filter.Predictor.decodeTiff2_exact
#print axioms LeanPdf.Core.Filter.Predictor.decode_size
#print axioms LeanPdf.Core.Filter.Predictor.decode_size_le
#print axioms LeanPdf.Core.Filter.Predictor.unfilterRow_spec
#print axioms LeanPdf.Core.Filter.Predictor.unfilterRowSpec_none
#print axioms LeanPdf.Core.Filter.Predictor.unfilterRow_eq_specGo

-- Phase 2, task 2.4a: xref streams in the chain walk (SRC/LEAN/PROOFS/LeanPdfProof/Spec/XrefTerm.lean)
#print axioms LeanPdf.Spec.XrefTerm.step_calls_le
#print axioms LeanPdf.Spec.XrefTerm.step_ok
#print axioms LeanPdf.Spec.XrefTerm.walk_calls_le
#print axioms LeanPdf.Spec.XrefTerm.walk_ok
#print axioms LeanPdf.Spec.XrefTerm.parseSection_of_table
#print axioms LeanPdf.Spec.XrefTerm.PrevStep.of_table
#print axioms LeanPdf.Spec.XrefTerm.parseSection_of_stream
#print axioms LeanPdf.Spec.XrefTerm.PrevStep.of_stream

-- Phase 2, task 2.4b: object streams (SRC/LEAN/CODE/LeanPdf/Core/Xref/ObjStm.lean)
#print axioms LeanPdf.Core.Xref.ObjStm.decodeObjStm_offsets_sorted
#print axioms LeanPdf.Core.Xref.ObjStm.decodeObjStm_bounds
#print axioms LeanPdf.Core.Xref.ObjStm.decodeObjStm_first_le
#print axioms LeanPdf.Core.Xref.ObjStm.decodeObjStm_nums_pos
#print axioms LeanPdf.Core.Xref.ObjStm.decodeObjStm_nums_nodup
#print axioms LeanPdf.Core.Xref.ObjStm.decodeObjStm_count_le
#print axioms LeanPdf.Core.Xref.ObjStm.getObject_depth
#print axioms LeanPdf.Core.Xref.ObjStm.fetchCompressed_depth
#print axioms LeanPdf.Core.Xref.ObjStm.fetchCompressed_no_recursion
#print axioms LeanPdf.Core.Xref.ObjStm.fetchCompressed_rank
#print axioms LeanPdf.Core.Xref.ObjStm.fetchCompressed_self
#print axioms LeanPdf.Core.Xref.ObjStm.fetchCompressed_nested
#print axioms LeanPdf.Core.Xref.ObjStm.fetchCompressed_work

-- Phase 2, task 2.5: unambiguity S6 (SRC/LEAN/PROOFS/LeanPdfProof/Spec/Unambiguous.lean)
#print axioms LeanPdf.Spec.Unambiguous.resolveEntry_of_ok
#print axioms LeanPdf.Spec.Unambiguous.resolveEntry_eq_error_iff
#print axioms LeanPdf.Spec.Unambiguous.resolveEntry_eq_some_iff
#print axioms LeanPdf.Spec.Unambiguous.resolveEntry_eq_none_iff
#print axioms LeanPdf.Spec.Unambiguous.resolveEntry_winner_unique
#print axioms LeanPdf.Spec.Unambiguous.mergeChain_keys_nodup
#print axioms LeanPdf.Spec.Unambiguous.mergeChain_mem_unique
#print axioms LeanPdf.Spec.Unambiguous.lookupEntry_mergeChain_iff
#print axioms LeanPdf.Spec.Unambiguous.resolveEntry_of_cons
#print axioms LeanPdf.Spec.Unambiguous.loadChain_update
#print axioms LeanPdf.Spec.Unambiguous.resolveEntry_update
#print axioms LeanPdf.Spec.Unambiguous.resolveEntry_hybrid_table
#print axioms LeanPdf.Spec.Unambiguous.resolveEntry_hybrid_stream
#print axioms LeanPdf.Spec.Unambiguous.checkSize_ok_iff
#print axioms LeanPdf.Spec.Unambiguous.resolveEntry_lt_size
-- Phase 2, task 2.11: opening documents (SRC/LEAN/CODE/LeanPdf/Core/Open.lean)
#print axioms LeanPdf.Core.Open.validate_eq
#print axioms LeanPdf.Core.Open.validate_root
#print axioms LeanPdf.Core.Open.repairOpen_repaired
#print axioms LeanPdf.Core.Open.openFile_repaired
#print axioms LeanPdf.Core.Open.openFile_strict
#print axioms LeanPdf.Core.Open.openFile_root
#print axioms LeanPdf.Core.Open.parseIndirectBodyWith_depth
#print axioms LeanPdf.Core.Open.parseIndirectResolved_depth
#print axioms LeanPdf.Core.Open.getObject_depth
#print axioms LeanPdf.Core.Open.getObject_work
#print axioms LeanPdf.Core.Open.getObject_length_calls_le

-- Phase 2, task 2.13: cycles are final (Error.cycle; Open, XrefTerm, ObjStm, Length)
#print axioms LeanPdf.Core.Open.openFile_cycle
#print axioms LeanPdf.Core.Open.openFile_loadChain_cycle
#print axioms LeanPdf.Core.Open.openFile_cycle_not_ok
#print axioms LeanPdf.Core.Xref.ObjStm.fetchCompressed_self_cycle
#print axioms LeanPdf.Core.Xref.ObjStm.fetchCompressed_mutual_cycle
#print axioms LeanPdf.Spec.XrefTerm.step_revisited
#print axioms LeanPdf.Spec.XrefTerm.step_error_endless
#print axioms LeanPdf.Spec.XrefTerm.walk_endless
#print axioms LeanPdf.Spec.XrefTerm.loadChain_endless
#print axioms LeanPdf.Spec.XrefTerm.loadChain_endless_cycle
#print axioms LeanPdf.Spec.XrefTerm.openFile_endless
-- Phase 3, task 3.3: ASCIIHex, ASCII85, RunLength
#print axioms LeanPdf.Core.Filter.Ascii.run_spec
#print axioms LeanPdf.Core.Filter.Ascii.decodeWith_spec
#print axioms LeanPdf.Core.Filter.Ascii.asciiHexDecode_spec
#print axioms LeanPdf.Core.Filter.Ascii.asciiHexDecode_size_le
#print axioms LeanPdf.Core.Filter.Ascii.asciiHexDecode_size_le_input
#print axioms LeanPdf.Core.Filter.Ascii.asciiHexDecode_encode
#print axioms LeanPdf.Core.Filter.Ascii.ascii85Decode_spec
#print axioms LeanPdf.Core.Filter.Ascii.ascii85Decode_size_le
#print axioms LeanPdf.Core.Filter.Ascii.ascii85Decode_size_le_input
#print axioms LeanPdf.Core.Filter.Ascii.ascii85Decode_encode
#print axioms LeanPdf.Core.Filter.RunLength.runLengthDecode_spec
#print axioms LeanPdf.Core.Filter.RunLength.runLengthDecode_size_le
#print axioms LeanPdf.Core.Filter.RunLength.runLengthDecode_size_le_input
#print axioms LeanPdf.Core.Filter.RunLength.runLengthDecode_encode
#print axioms LeanPdf.Core.Filter.RunLength.rlSpec_repeat
-- Phase 2, task 2.12: prefix stability (SRC/LEAN/PROOFS/LeanPdfProof/Spec/PrefixStable.lean), SameAt discharged,
-- hybrid update, /Size in the strict open path
#print axioms LeanPdf.Spec.PrefixStable.next_ext
#print axioms LeanPdf.Spec.PrefixStable.parseObjTok_ext
#print axioms LeanPdf.Spec.PrefixStable.parseIndirect_ext
#print axioms LeanPdf.Spec.PrefixStable.parseXrefTable_ext
#print axioms LeanPdf.Spec.PrefixStable.parseXrefStream_ext
#print axioms LeanPdf.Spec.PrefixStable.findStartxref_last
#print axioms LeanPdf.Spec.PrefixStable.parseXrefTable_end_lt
#print axioms LeanPdf.Spec.PrefixStable.parseIndirect_end_lt
#print axioms LeanPdf.Spec.PrefixStable.parseXrefTable_stable
#print axioms LeanPdf.Spec.PrefixStable.parseXrefStream_stable
#print axioms LeanPdf.Spec.PrefixStable.section_stable
#print axioms LeanPdf.Spec.PrefixStable.stream_stable
#print axioms LeanPdf.Spec.Unambiguous.loadChain_parses
#print axioms LeanPdf.Spec.Unambiguous.sameAt_of_extends
#print axioms LeanPdf.Spec.Unambiguous.loadChain_sameAt
#print axioms LeanPdf.Spec.Unambiguous.loadChain_append
#print axioms LeanPdf.Spec.Unambiguous.resolveEntry_append
#print axioms LeanPdf.Spec.Unambiguous.loadChain_update_hybrid
#print axioms LeanPdf.Spec.Unambiguous.loadChain_append_hybrid
#print axioms LeanPdf.Spec.Unambiguous.resolveEntry_append_hybrid
#print axioms LeanPdf.Spec.Unambiguous.openFile_lt_size
#print axioms LeanPdf.Core.Open.strictOpen_ok
#print axioms LeanPdf.Core.Open.checkSize_ok
#print axioms LeanPdf.Core.Open.strictOpen_lt_size
-- Phase 3, task 3.4: LZWDecode (SRC/LEAN/CODE/LeanPdf/Core/Filter/LZW.lean)
#print axioms LeanPdf.Core.Filter.LZW.lzwDecode_size_le
#print axioms LeanPdf.Core.Filter.LZW.lzwDecode_fuel_enough
#print axioms LeanPdf.Core.Filter.LZW.loop_fuel_irrel
#print axioms LeanPdf.Core.Filter.LZW.codeWidth_ge
#print axioms LeanPdf.Core.Filter.LZW.codeWidth_le
#print axioms LeanPdf.Core.Filter.LZW.addEntry_size_le
#print axioms LeanPdf.Core.Filter.LZW.addEntry_wf
#print axioms LeanPdf.Core.Filter.LZW.addEntry_size_ge
#print axioms LeanPdf.Core.Filter.LZW.addEntry_size_eq
#print axioms LeanPdf.Core.Filter.LZW.expand_ok
#print axioms LeanPdf.Core.Filter.LZW.step_wf
#print axioms LeanPdf.Core.Filter.LZW.init_wf

-- Phase 2, task 2.14: /Length through object streams (SRC/LEAN/CODE/LeanPdf/Core/Xref/Length.lean;
-- decoding split into SRC/LEAN/CODE/LeanPdf/Core/Xref/ObjStmDecode.lean, same names)
#print axioms LeanPdf.Core.Xref.Length.containerLength_calls_le
#print axioms LeanPdf.Core.Xref.Length.resolveLength_container_cycle
-- Phase 3, task 3.5: filter pipeline (SRC/LEAN/CODE/LeanPdf/Core/Filter.lean)
#print axioms LeanPdf.Core.Filter.decodeStream_size_le
#print axioms LeanPdf.Core.Filter.decodeStream_nil
#print axioms LeanPdf.Core.Filter.applyStages_image
#print axioms LeanPdf.Core.Filter.decodeStream_image
#print axioms LeanPdf.Core.Filter.decodeStream_unknown
#print axioms LeanPdf.Core.Filter.decodeStream_unknown_name
#print axioms LeanPdf.Core.Filter.decodeOne_size_le
#print axioms LeanPdf.Core.Filter.applyStages_size_le
#print axioms LeanPdf.Core.Filter.parseChain_length_le
#print axioms LeanPdf.Core.Filter.produced_le
#print axioms LeanPdf.Core.Filter.produced_le_maxFilters
-- Phase 3, task 3.9: filter consolidation (Filter.lean, Xref/Stream.lean, Xref/ObjStmDecode.lean)
#print axioms LeanPdf.Core.Filter.decodeStream_too_many
#print axioms LeanPdf.Core.Filter.parseChain_crypt_first
#print axioms LeanPdf.Core.Filter.decodeBytes_size_le
#print axioms LeanPdf.Core.Xref.Stream.decodeData_size_le
#print axioms LeanPdf.Core.Xref.ObjStm.decodeData_size_le
-- Phase 3, task 3.8: deflate encoder and Flate round trip (SRC/LEAN/CODE/LeanPdf/Core/Filter/Deflate.lean)
#print axioms LeanPdf.Core.Filter.Deflate.inflate_deflateStored
#print axioms LeanPdf.Core.Filter.Deflate.zlibDecode_zlibStored
#print axioms LeanPdf.Core.Filter.Deflate.adler32_lt
-- Phase 4, task 4.1: catalog and page tree (SRC/LEAN/CODE/LeanPdf/Core/Doc.lean)
#print axioms LeanPdf.Core.Doc.cropBox_sub_media
#print axioms LeanPdf.Core.Doc.foldl_merge_mediaBox
#print axioms LeanPdf.Core.Doc.foldl_merge_rotate
#print axioms LeanPdf.Core.Doc.popLive_cycle
#print axioms LeanPdf.Core.Doc.loop_cycle
#print axioms LeanPdf.Core.Doc.visitNode_visited
#print axioms LeanPdf.Core.Doc.walk_visits_le
#print axioms LeanPdf.Core.Doc.walk_no_repeat
#print axioms LeanPdf.Core.Doc.walk_pages_le
#print axioms LeanPdf.Core.Doc.ofOpen_pages_le
#print axioms LeanPdf.Core.Doc.ofOpen_pages_nodup
-- Phase 4, task 4.3a: crypto primitives (SRC/LEAN/CODE/LeanPdf/Core/Crypt/)
#print axioms LeanPdf.Core.Crypt.Md5.md5_size
-- Phase 3, task 3.8b: Flate work bound (SRC/LEAN/PROOFS/LeanPdfProof/Spec/FlateWork.lean)
#print axioms LeanPdf.Spec.FlateWork.decodeGoW_fst
#print axioms LeanPdf.Spec.FlateWork.codesW_fst
#print axioms LeanPdf.Spec.FlateWork.codesW_bound
#print axioms LeanPdf.Spec.FlateWork.storedW_fst
#print axioms LeanPdf.Spec.FlateWork.storedW_bound
#print axioms LeanPdf.Spec.FlateWork.readLengthsW_fst
#print axioms LeanPdf.Spec.FlateWork.readLengthsW_bound
#print axioms LeanPdf.Spec.FlateWork.readDynamicW_fst
#print axioms LeanPdf.Spec.FlateWork.readDynamicW_bound
#print axioms LeanPdf.Spec.FlateWork.blocksW_fst
#print axioms LeanPdf.Spec.FlateWork.blocksW_bound
#print axioms LeanPdf.Spec.FlateWork.inflateAtW_fst
#print axioms LeanPdf.Spec.FlateWork.inflateAtW_steps_le
#print axioms LeanPdf.Spec.FlateWork.inflateAtW_steps_le_of_ok
#print axioms LeanPdf.Spec.FlateWork.inflateW_fst
#print axioms LeanPdf.Spec.FlateWork.inflateW_steps_le
#print axioms LeanPdf.Spec.FlateWork.zlibDecodeOutW_fst
#print axioms LeanPdf.Spec.FlateWork.flateDecodeW_fst
#print axioms LeanPdf.Spec.FlateWork.flateDecodeW_steps_le
#print axioms LeanPdf.Spec.FlateWork.flateDecodeW_steps_le_of_ok
-- Phase 3, task 3.12: LZW step errors are limit errors
#print axioms LeanPdf.Core.Filter.LZW.step_error
-- Phase 3, task 3.10: document-wide decoded-bytes budget (SRC/LEAN/CODE/LeanPdf/Core/Filter.lean, Doc.lean)
#print axioms LeanPdf.Core.Filter.applyStagesB_le
#print axioms LeanPdf.Core.Filter.applyStagesB_nobyte
#print axioms LeanPdf.Core.Filter.applyStagesB_ok
#print axioms LeanPdf.Core.Filter.decodeStreamB_le
#print axioms LeanPdf.Core.Filter.decodeStreamB_charge
#print axioms LeanPdf.Core.Filter.decodeStreamB_size_le
#print axioms LeanPdf.Core.Filter.decodeStreamB_exhausted
#print axioms LeanPdf.Core.Filter.decodeAllB_total
#print axioms LeanPdf.Core.Filter.decodeAllB_init
#print axioms LeanPdf.Core.Doc.decodeBodyB_le
#print axioms LeanPdf.Core.Doc.decodeBodyB_charge
#print axioms LeanPdf.Core.Doc.Doc.decodeStreamOf_le
#print axioms LeanPdf.Core.Doc.Doc.decodeStreamOf_charge
#print axioms LeanPdf.Core.Doc.Doc.decodeStreamOf_size_le
#print axioms LeanPdf.Core.Doc.contentData_ok
#print axioms LeanPdf.Core.Doc.Doc.decodeRefsB_le
#print axioms LeanPdf.Core.Doc.Doc.decodeRefsB_total
#print axioms LeanPdf.Core.Doc.Doc.decodeContentsB_le
#print axioms LeanPdf.Core.Doc.Doc.decodeContentsB_total

-- Phase 3, task 3.11: table-driven inflate and fast Adler-32 (SRC/LEAN/CODE/LeanPdf/Core/Filter/Flate.lean)
#print axioms LeanPdf.Core.Filter.Flate.decodeSym_eq
#print axioms LeanPdf.Core.Filter.Flate.decodeGoB_decodeGo
#print axioms LeanPdf.Core.Filter.Flate.decodeGoB_some
#print axioms LeanPdf.Core.Filter.Flate.peek9_bit
#print axioms LeanPdf.Core.Filter.Flate.window_bit
#print axioms LeanPdf.Core.Filter.Flate.twoPow_getD
#print axioms LeanPdf.Core.Filter.Flate.adlerGo_eq_foldl
#print axioms LeanPdf.Core.Filter.Flate.adler32_eq_foldl
#print axioms LeanPdf.Spec.FlateWork.decodeSymW_fst
#print axioms LeanPdf.Core.Filter.Deflate.or4_mod_eight
-- Phase 4, task 4.2: navigation (SRC/LEAN/CODE/LeanPdf/Core/Doc/Nav.lean)
#print axioms LeanPdf.Core.Doc.Nav.treeLoop_inv
#print axioms LeanPdf.Core.Doc.Nav.treeWalk_visited_le
#print axioms LeanPdf.Core.Doc.Nav.treeWalk_nodup
#print axioms LeanPdf.Core.Doc.Nav.destsTree_visited_le
#print axioms LeanPdf.Core.Doc.Nav.outlineLoop_inv
#print axioms LeanPdf.Core.Doc.Nav.outline_inv
#print axioms LeanPdf.Core.Doc.Nav.outline_visited_le
#print axioms LeanPdf.Core.Doc.Nav.outline_nodup
#print axioms LeanPdf.Core.Doc.Nav.outline_items_le
#print axioms LeanPdf.Core.Doc.Nav.labelTable_visited_le
#print axioms LeanPdf.Core.Doc.Nav.labelTable_nodup

-- Phase 4, task 4.1b: page-tree end-to-end theorems (SRC/LEAN/PROOFS/LeanPdfProof/Spec/Doc.lean)
#print axioms LeanPdf.Spec.PageTree.foldl_merge_resources
#print axioms LeanPdf.Spec.PageTree.foldl_merge_cropBox
#print axioms LeanPdf.Spec.PageTree.loop_paths
#print axioms LeanPdf.Spec.PageTree.walk_path_nodup
#print axioms LeanPdf.Spec.PageTree.walk_kid_not_ancestor
#print axioms LeanPdf.Spec.PageTree.walk_page_inherit
#print axioms LeanPdf.Spec.PageTree.PageInh.fields
#print axioms LeanPdf.Spec.PageTree.getObject_ne_null_key
#print axioms LeanPdf.Spec.PageTree.popLive_exhausted
#print axioms LeanPdf.Spec.PageTree.loop_fuel_irrelevant
#print axioms LeanPdf.Spec.PageTree.walk_fuel_irrelevant
#print axioms LeanPdf.Spec.PageTree.ofOpen_path_nodup
#print axioms LeanPdf.Spec.PageTree.openDoc_path_nodup
#print axioms LeanPdf.Spec.PageTree.ofOpen_cycle_error
#print axioms LeanPdf.Spec.PageTree.openDoc_cycle_error
#print axioms LeanPdf.Spec.PageTree.ofOpen_page_inherit
#print axioms LeanPdf.Spec.PageTree.openDoc_page_inherit

-- Phase 4, task 4.1c: unique root-to-page paths; cycle error kind (SRC/LEAN/PROOFS/LeanPdfProof/Spec/Doc.lean)
#print axioms LeanPdf.Spec.PageTree.loop_forest
#print axioms LeanPdf.Spec.PageTree.walk_descends_unique
#print axioms LeanPdf.Spec.PageTree.ofOpen_descends_unique
#print axioms LeanPdf.Spec.PageTree.ofOpen_page_path_unique
#print axioms LeanPdf.Spec.PageTree.openDoc_page_path_unique
#print axioms LeanPdf.Spec.PageTree.loop_ok_or_cycle
#print axioms LeanPdf.Spec.PageTree.walk_ok_or_cycle
#print axioms LeanPdf.Spec.PageTree.walk_cycle_error
#print axioms LeanPdf.Spec.PageTree.walk_shared_error
#print axioms LeanPdf.Spec.PageTree.ofOpen_cycle_error_kind
#print axioms LeanPdf.Spec.PageTree.openDoc_cycle_error_kind
#print axioms LeanPdf.Spec.PageTree.ofOpen_shared_error
#print axioms LeanPdf.Spec.PageTree.openDoc_shared_error

-- Phase 3, task 3.13: structural decodes charged against the document budget
-- (SRC/LEAN/CODE/LeanPdf/Core/Filter/Structural.lean, Core/Xref/Chain.lean, Core/Xref/ObjStm.lean, Core/Open.lean)
#print axioms LeanPdf.Core.Filter.capped_of_le
#print axioms LeanPdf.Core.Filter.budgetErr_of_le
#print axioms LeanPdf.Core.Filter.failCharge_le
#print axioms LeanPdf.Core.Filter.applyStagesB_cost
#print axioms LeanPdf.Core.Filter.decodeStreamB_cost
#print axioms LeanPdf.Core.Filter.applyStagesB_eq
#print axioms LeanPdf.Core.Filter.decodeStreamB_eq
#print axioms LeanPdf.Core.Filter.decodeBytesB_le
#print axioms LeanPdf.Core.Filter.decodeBytesB_charge
#print axioms LeanPdf.Core.Filter.decodeBytesB_size_le
#print axioms LeanPdf.Core.Filter.decodeBytesB_cost
#print axioms LeanPdf.Core.Filter.decodeBytesB_eq
#print axioms LeanPdf.Core.Xref.Chain.parseIndirect_data_le
#print axioms LeanPdf.Core.Xref.Chain.parseXrefStream_split
#print axioms LeanPdf.Core.Xref.Chain.xrefStreamPre_data_le
#print axioms LeanPdf.Core.Xref.Chain.decodeXrefDataB_le
#print axioms LeanPdf.Core.Xref.Chain.decodeXrefDataB_cost
#print axioms LeanPdf.Core.Xref.Chain.decodeXrefDataB_eq
#print axioms LeanPdf.Core.Xref.Chain.parseXrefStreamB_le
#print axioms LeanPdf.Core.Xref.Chain.parseXrefStreamB_cost
#print axioms LeanPdf.Core.Xref.Chain.parseXrefStreamB_eq
#print axioms LeanPdf.Core.Xref.Chain.parseSectionB_le
#print axioms LeanPdf.Core.Xref.Chain.parseSectionB_cost
#print axioms LeanPdf.Core.Xref.Chain.parseSectionB_eq
#print axioms LeanPdf.Core.Xref.Chain.stepB_le
#print axioms LeanPdf.Core.Xref.Chain.budget_step
#print axioms LeanPdf.Core.Xref.Chain.stepB_eq
#print axioms LeanPdf.Core.Xref.Chain.walkB_le
#print axioms LeanPdf.Core.Xref.Chain.walkB_eq
#print axioms LeanPdf.Core.Xref.Chain.loadChainB_le
#print axioms LeanPdf.Core.Xref.Chain.loadChainB_eq
#print axioms LeanPdf.Core.Xref.Chain.stepB_cost
#print axioms LeanPdf.Core.Xref.Chain.walkB_cost
#print axioms LeanPdf.Core.Xref.Chain.loadChainB_cost
#print axioms LeanPdf.Core.Xref.ObjStm.decodeObjStmB_le
#print axioms LeanPdf.Core.Xref.ObjStm.decodeObjStmB_cost
#print axioms LeanPdf.Core.Xref.ObjStm.decodeObjStmB_eq
#print axioms LeanPdf.Core.Xref.ObjStm.fetchCompressedB_le
#print axioms LeanPdf.Core.Xref.ObjStm.fetchCompressedB_cost
#print axioms LeanPdf.Core.Xref.ObjStm.fetchCompressedB_hit
#print axioms LeanPdf.Core.Xref.ObjStm.cacheExact_nil
#print axioms LeanPdf.Core.Xref.ObjStm.fetchCompressedB_eq
#print axioms LeanPdf.Core.Xref.ObjStm.fetchCompressedB_depth
#print axioms LeanPdf.Core.Open.getObjectB_le
#print axioms LeanPdf.Core.Open.getObjectB_cost
#print axioms LeanPdf.Core.Open.getObjectB_eq
#print axioms LeanPdf.Core.Open.getObjectB_depth
#print axioms LeanPdf.Core.Open.validateB_le
#print axioms LeanPdf.Core.Open.validateB_cost
#print axioms LeanPdf.Core.Open.validateB_eq_self
#print axioms LeanPdf.Core.Open.validateB_root
#print axioms LeanPdf.Core.Open.validateB_eq
#print axioms LeanPdf.Core.Open.strictOpenB_le
#print axioms LeanPdf.Core.Open.strictOpenUserB_le
#print axioms LeanPdf.Core.Open.strictOpenUserB_ok
#print axioms LeanPdf.Core.Crypt.setupUser_ok
#print axioms LeanPdf.parseUser_ok
#print axioms LeanPdf.Api.openBytesUser_ok
#print axioms LeanPdf.Shell.Worker.Serve.openDocUser_error
#print axioms LeanPdf.Core.Open.repairOpenB_le
#print axioms LeanPdf.Core.Open.openFileB_le
#print axioms LeanPdf.Core.Open.openFileB_strict
#print axioms LeanPdf.Core.Open.openFileB_cycle
#print axioms LeanPdf.Core.Open.openFileB_loadChain_cycle
#print axioms LeanPdf.Core.Open.openFileB_root
#print axioms LeanPdf.Core.Open.openFileB_repaired
#print axioms LeanPdf.Core.Open.cacheExact_nil
#print axioms LeanPdf.Core.Open.strictOpenB_eq
#print axioms LeanPdf.Core.Open.repairOpenB_eq
#print axioms LeanPdf.Core.Open.openFileB_eq
#print axioms LeanPdf.Core.Open.Session.getObject_le
#print axioms LeanPdf.Core.Open.Session.getObject_eq
#print axioms LeanPdf.Core.Open.Session.ofDoc_exact
#print axioms LeanPdf.Core.Open.Session.open_eq
-- Phase 5, task 5.1: graphics state and DisplayList (SRC/LEAN/CODE/LeanPdf/Core/Content/)
#print axioms LeanPdf.Core.Content.Fixed.ext
#print axioms LeanPdf.Core.Content.Fixed.clamp_raw_of_le
#print axioms LeanPdf.Core.Content.Fixed.clamp_raw
#print axioms LeanPdf.Core.Content.Fixed.ofScaled2_eq
#print axioms LeanPdf.Core.Content.Fixed.zero_raw
#print axioms LeanPdf.Core.Content.Fixed.one_raw
#print axioms LeanPdf.Core.Content.Fixed.add_zero
#print axioms LeanPdf.Core.Content.Fixed.zero_add
#print axioms LeanPdf.Core.Content.Fixed.add_comm
#print axioms LeanPdf.Core.Content.Fixed.mul_one
#print axioms LeanPdf.Core.Content.Fixed.one_mul
#print axioms LeanPdf.Core.Content.Fixed.mul_zero
#print axioms LeanPdf.Core.Content.Fixed.zero_mul
#print axioms LeanPdf.Core.Content.Fixed.mul_comm
#print axioms LeanPdf.Core.Content.Matrix.identity_mul
#print axioms LeanPdf.Core.Content.Matrix.mul_identity
#print axioms LeanPdf.Core.Content.Matrix.apply_identity
#print axioms LeanPdf.Core.Content.Comp.ofFixed_toFixed
#print axioms LeanPdf.Core.Content.GStack.push_depth_le
#print axioms LeanPdf.Core.Content.GStack.push_depth
#print axioms LeanPdf.Core.Content.GStack.push_error_iff
#print axioms LeanPdf.Core.Content.GStack.pop_push
#print axioms LeanPdf.Core.Content.GStack.restore_push
#print axioms LeanPdf.Core.Content.GStack.restore_empty
#print axioms LeanPdf.Core.Content.GStack.restore_depth_le
#print axioms LeanPdf.Core.Content.GStack.bounded_empty
#print axioms LeanPdf.Core.Content.GStack.push_bounded
#print axioms LeanPdf.Core.Content.GStack.restore_bounded
#print axioms LeanPdf.Core.Content.Paint.items_length_le
#print axioms LeanPdf.Core.Content.Paint.items_ne_nil
-- Phase 4, task 4.3b: standard security handler (SRC/LEAN/CODE/LeanPdf/Core/Crypt.lean, Open.lean)
#print axioms LeanPdf.Core.Crypt.decryptObj_depth
#print axioms LeanPdf.Core.Crypt.decryptList_depth
#print axioms LeanPdf.Core.Crypt.decryptDict_depth
#print axioms LeanPdf.Core.Crypt.decryptBody_shape
#print axioms LeanPdf.Core.Crypt.decryptBytes_size_le
#print axioms LeanPdf.Core.Crypt.decryptBytes_rc4_size
#print axioms LeanPdf.Core.Crypt.decryptBytes_aes_size
#print axioms LeanPdf.Core.Crypt.decryptData_size_le
#print axioms LeanPdf.Core.Crypt.decryptContainer_size_le
#print axioms LeanPdf.Core.Open.withCrypt_ok
#print axioms LeanPdf.Core.Open.withCrypt_plain
#print axioms LeanPdf.Core.Open.decrypt_none
#print axioms LeanPdf.Core.Open.decrypt_depth
#print axioms LeanPdf.Core.Open.repairOpen_ok
#print axioms LeanPdf.Core.Open.repairOpenB_ok
#print axioms LeanPdf.Core.Open.openFile_setup_final
-- Phase 5, task 5.2a: content tokenizer and interpreter core
#print axioms LeanPdf.Core.Content.interp_items_le
#print axioms LeanPdf.Core.Content.interpBytes_items_le
#print axioms LeanPdf.Core.Content.runOps_stack_bounded
#print axioms LeanPdf.Core.Content.Ops.tokenize_ops_le
#print axioms LeanPdf.Core.Content.Ops.tokenize_ops_le_max
-- Phase 4, task 4.6: encryption follow-ups (Crypt.lean, Open.lean)
#print axioms LeanPdf.Core.Crypt.setupError_final
#print axioms LeanPdf.Core.Crypt.identityEntry_depth
#print axioms LeanPdf.Core.Crypt.identityParms_depth
#print axioms LeanPdf.Core.Crypt.appliedParms_depth
#print axioms LeanPdf.Core.Crypt.markApplied_depth
#print axioms LeanPdf.Core.Open.openFile_final
#print axioms LeanPdf.Core.Open.openFile_repair_encryption
-- Phase 5, task 5.3: interpreter transition spec (SRC/LEAN/PROOFS/LeanPdfProof/Spec/Content.lean)
#print axioms LeanPdf.Spec.Content.step_iff_exec
#print axioms LeanPdf.Spec.Content.exec_step
#print axioms LeanPdf.Spec.Content.step_det
#print axioms LeanPdf.Spec.Content.step_total
#print axioms LeanPdf.Spec.Content.steps_det
#print axioms LeanPdf.Spec.Content.steps_iff_runOps
#print axioms LeanPdf.Spec.Content.interp_steps
#print axioms LeanPdf.Spec.Content.interp_items_of_steps
-- Phase 4, task 4.5: budgeted /Length resolution, sessions for the page tree and decodes
#print axioms LeanPdf.Core.Xref.ObjStm.mkObjStm_data
#print axioms LeanPdf.Core.Xref.ObjStm.decodeObjStmB_charge
#print axioms LeanPdf.Core.Xref.Length.containerMemberB_le
#print axioms LeanPdf.Core.Xref.Length.containerMemberB_cost
#print axioms LeanPdf.Core.Xref.Length.containerMemberB_eq
#print axioms LeanPdf.Core.Xref.Length.containerLengthB_calls_le
#print axioms LeanPdf.Core.Xref.Length.containerLengthB_le
#print axioms LeanPdf.Core.Xref.Length.containerLengthB_cost
#print axioms LeanPdf.Core.Xref.Length.containerLengthB_eq
#print axioms LeanPdf.Core.Xref.Length.resolveLengthB_calls_le
#print axioms LeanPdf.Core.Xref.Length.resolveLengthB_le
#print axioms LeanPdf.Core.Xref.Length.resolveLengthB_cost
#print axioms LeanPdf.Core.Xref.Length.resolveLengthB_self
#print axioms LeanPdf.Core.Xref.Length.resolveLengthB_container_cycle
#print axioms LeanPdf.Core.Xref.Length.resolveLengthB_eq
#print axioms LeanPdf.Core.Xref.Length.lengthOfB_le
#print axioms LeanPdf.Core.Xref.Length.lengthOfB_cost
#print axioms LeanPdf.Core.Xref.Length.lengthOfB_eq
#print axioms LeanPdf.Core.Xref.Length.parseIndirectResolved_eq_with
#print axioms LeanPdf.Core.Xref.Length.parseStreamBodyWith_congr
#print axioms LeanPdf.Core.Xref.Length.parseIndirectBodyWith_congr
#print axioms LeanPdf.Core.Xref.Length.parseIndirectWith_congr
#print axioms LeanPdf.Core.Xref.Length.parseIndirectWith_pos
#print axioms LeanPdf.Core.Xref.Length.parseIndirectWith_data
#print axioms LeanPdf.Core.Xref.Length.parseIndirectResolvedB_with
#print axioms LeanPdf.Core.Xref.Length.parseIndirectResolvedB_le
#print axioms LeanPdf.Core.Xref.Length.parseIndirectResolvedB_cost
#print axioms LeanPdf.Core.Xref.Length.parseIndirectResolvedB_eq
#print axioms LeanPdf.Core.Xref.Length.parseIndirectResolvedB_pos
#print axioms LeanPdf.Core.Xref.Length.parseIndirectResolvedB_data
#print axioms LeanPdf.Core.Xref.ObjStm.fetchCompressedB_eq_post
#print axioms LeanPdf.Core.Open.parseIndirectWith_depth
#print axioms LeanPdf.Core.Open.getObjectB_eq_post
#print axioms LeanPdf.Core.Open.validateB_eq_post
#print axioms LeanPdf.Core.Open.openFileB_bytes
#print axioms LeanPdf.Core.Open.Session.open_bytes
#print axioms LeanPdf.Core.Open.Session.getObject_eq_pre
#print axioms LeanPdf.Core.Doc.sim_pure
#print axioms LeanPdf.Core.Doc.sim_of_eq
#print axioms LeanPdf.Core.Doc.fetchB_sim
#print axioms LeanPdf.Core.Doc.resolveB_sim
#print axioms LeanPdf.Core.Doc.keyB_sim
#print axioms LeanPdf.Core.Doc.bindB_sim
#print axioms LeanPdf.Core.Doc.attrsOfB_sim
#print axioms LeanPdf.Core.Doc.popLiveB_sim
#print axioms LeanPdf.Core.Doc.visitNodeB_sim
#print axioms LeanPdf.Core.Doc.loopB_sim
#print axioms LeanPdf.Core.Doc.walkB_sim
#print axioms LeanPdf.Core.Doc.declaredCountOfB_sim
#print axioms LeanPdf.Core.Doc.ofOpenB_sim
#print axioms LeanPdf.Core.Doc.ofSession_le
#print axioms LeanPdf.Core.Doc.ofSession_eq
#print axioms LeanPdf.Core.Doc.openDocS_eq
#print axioms LeanPdf.Core.Doc.resolveParamRefB_le
#print axioms LeanPdf.Core.Doc.resolveParamsB_le
#print axioms LeanPdf.Core.Doc.resolveParamB_le
#print axioms LeanPdf.Core.Doc.resolveStreamDictB_le
#print axioms LeanPdf.Core.Doc.decodeBodyS_le
#print axioms LeanPdf.Core.Doc.decodeBodyS_charge
#print axioms LeanPdf.Core.Doc.decodeStreamS_le
#print axioms LeanPdf.Core.Doc.decodeStreamS_charge
#print axioms LeanPdf.Core.Doc.decodeRefsS_total
#print axioms LeanPdf.Core.Doc.contentPart_total
#print axioms LeanPdf.Core.Doc.decodeContentsBC_total
#print axioms LeanPdf.Core.Doc.decodeContentsS_total
-- Phase 6, task 6.4: encodings, standard-14 metrics, widths
#print axioms LeanPdf.Core.Font.standardEncoding_size
#print axioms LeanPdf.Core.Font.winAnsiEncoding_size
#print axioms LeanPdf.Core.Font.macRomanEncoding_size
#print axioms LeanPdf.Core.Font.pdfDocEncoding_size
#print axioms LeanPdf.Core.Font.applyDiffsAux_size
#print axioms LeanPdf.Core.Font.applyDifferences_size
#print axioms LeanPdf.Core.Font.simpleEncoding_size
#print axioms LeanPdf.Core.Font.std14_rows_size
#print axioms LeanPdf.Core.Font.parseW_length_le
#print axioms LeanPdf.Core.Font.setFirst_size
#print axioms LeanPdf.Core.Font.fillConst_size
#print axioms LeanPdf.Core.Font.fillRun_size
#print axioms LeanPdf.Core.Font.buildWAux_size
#print axioms LeanPdf.Core.Font.buildWTable_size
#print axioms LeanPdf.Core.Font.SimpleMetrics.ofDict_table_size
#print axioms LeanPdf.Core.Font.identityCodes_length
-- Phase 6, task 6.3: Type 1 fonts
#print axioms LeanPdf.Core.Font.Type1.decrypt_size
#print axioms LeanPdf.Core.Font.Type1.eexecDecrypt_size
#print axioms LeanPdf.Core.Font.Type1.decryptCharstring_size
#print axioms LeanPdf.Core.Font.Type1.scanWhile_bounds
#print axioms LeanPdf.Core.Font.Type1.scanString_bounds
#print axioms LeanPdf.Core.Font.Type1.tokAt_spec
#print axioms LeanPdf.Core.Font.Type1.nextTok_spec
#print axioms LeanPdf.Core.Font.Type1.encodingOf_size
#print axioms LeanPdf.Core.Font.Type1.mkAdvances_get
#print axioms LeanPdf.Core.Font.Type1.Font1.advance_eq
#print axioms LeanPdf.Core.Font.Type1.run_stack_le
#print axioms LeanPdf.Core.Font.Type1.run_calls_le
-- Phase 5, task 5.2b: content runner with resources (SRC/LEAN/CODE/LeanPdf/Core/Content/Run.lean)
#print axioms LeanPdf.Core.Content.Run.formJob_num
#print axioms LeanPdf.Core.Content.Run.doStep_form_fresh
#print axioms LeanPdf.Core.Content.Run.viaExec_bound
#print axioms LeanPdf.Core.Content.Run.localStep_bound
#print axioms LeanPdf.Core.Content.Run.stepR_good
#print axioms LeanPdf.Core.Content.Run.foldl_good
#print axioms LeanPdf.Core.Content.Run.runOps_good
#print axioms LeanPdf.Core.Content.St.init_good
#print axioms LeanPdf.Core.Content.runPage_ops_le
#print axioms LeanPdf.Core.Content.runPage_items_le
#print axioms LeanPdf.Core.Content.runBytes_items_le_max
-- Phase 6, task 6.1: TrueType fonts
#print axioms LeanPdf.Core.Font.TrueType.u8At_some_lt
#print axioms LeanPdf.Core.Font.TrueType.u16At_some_lt
#print axioms LeanPdf.Core.Font.TrueType.u32At_some_lt
#print axioms LeanPdf.Core.Font.TrueType.i16At_some_lt
#print axioms LeanPdf.Core.Font.TrueType.u16At_lt
#print axioms LeanPdf.Core.Font.TrueType.findTable_bounds
#print axioms LeanPdf.Core.Font.TrueType.tableBytes_size
#print axioms LeanPdf.Core.Font.TrueType.seg4Find_lt
#print axioms LeanPdf.Core.Font.TrueType.TTFont.advanceOfGlyph_lt
#print axioms LeanPdf.Core.Font.TrueType.TTFont.lookupIn_lt
#print axioms LeanPdf.Core.Font.TrueType.outlineAux_zero
#print axioms LeanPdf.Core.Font.TrueType.outlineAux_visited
-- Phase 6, task 6.5: ToUnicode CMaps and text extraction
#print axioms LeanPdf.Core.Font.CMap.parse_entries_le_tokens
#print axioms LeanPdf.Core.Font.CMap.parse_entries_le_max
#print axioms LeanPdf.Core.Font.CMap.tokenize_length_le
#print axioms LeanPdf.Core.Font.CMap.CMap.codes_flatten
#print axioms LeanPdf.Core.Font.CMap.CMap.decode_flatten
#print axioms LeanPdf.Core.Text.SplitKind.codes_flatten
#print axioms LeanPdf.Core.Text.extract_from_items
#print axioms LeanPdf.Core.Text.runGlyphs_codes
#print axioms LeanPdf.Core.Text.extractPage_glyphs
#print axioms LeanPdf.Core.Text.extractPage_items

-- Phase 6, task 6.4b: Symbol/ZapfDingbats encodings (SRC/LEAN/CODE/LeanPdf/Core/Font/Encoding.lean)
#print axioms LeanPdf.Core.Font.symbolEncoding_size
#print axioms LeanPdf.Core.Font.zapfDingbatsEncoding_size
#print axioms LeanPdf.Core.Font.symbolicBuiltin?_size
#print axioms LeanPdf.Core.Font.implicitBase_size
#print axioms LeanPdf.Core.Font.symbolic_rows_size

-- Phase 7, task 7.1: ℚ geometry and C2 (SRC/LEAN/CODE/LeanPdf/Core/Raster/Geom.lean)
#print axioms LeanPdf.Core.Raster.Geom.Aff.mul_assoc
#print axioms LeanPdf.Core.Raster.Geom.Aff.apply_mul
#print axioms LeanPdf.Core.Raster.Geom.Aff.inv_apply_apply
#print axioms LeanPdf.Core.Raster.Geom.Aff.apply_inv_apply
#print axioms LeanPdf.Core.Raster.Geom.Fixed.toRat_injective
#print axioms LeanPdf.Core.Raster.Geom.Aff.ofMatrix_mul_exact
#print axioms LeanPdf.Core.Raster.Geom.Matrix.apply_x_err
#print axioms LeanPdf.Core.Raster.Geom.Matrix.apply_y_err
#print axioms LeanPdf.Core.Raster.Geom.rotAdd_assoc
#print axioms LeanPdf.Core.Raster.Geom.rotationOfInt_degrees_add
#print axioms LeanPdf.Core.Raster.Geom.toPage_toScreen
#print axioms LeanPdf.Core.Raster.Geom.toScreen_toPage
#print axioms LeanPdf.Core.Raster.Geom.toScreen_corner_r0
#print axioms LeanPdf.Core.Raster.Geom.toScreen_corner_r90
#print axioms LeanPdf.Core.Raster.Geom.toScreen_corner_r180
#print axioms LeanPdf.Core.Raster.Geom.toScreen_corner_r270
#print axioms LeanPdf.Core.Raster.Geom.toPageView_toScreenView
#print axioms LeanPdf.Core.Raster.Geom.toScreenView_toPageView
#print axioms LeanPdf.Core.Raster.Geom.toScreen_rotAdd_r90
#print axioms LeanPdf.Core.Raster.Geom.toScreen_mem

-- Phase 6, task 6.2: CFF (SRC/LEAN/CODE/LeanPdf/Core/Font/CFF.lean)
#print axioms LeanPdf.Core.Font.CFF.u8_lt
#print axioms LeanPdf.Core.Font.CFF.readBE_lt
#print axioms LeanPdf.Core.Font.CFF.Index.item_end_le
#print axioms LeanPdf.Core.Font.CFF.Index.count_le
#print axioms LeanPdf.Core.Font.CFF.Index.items_size
#print axioms LeanPdf.Core.Font.CFF.bias_pos
#print axioms LeanPdf.Core.Font.CFF.run_stack_le
#print axioms LeanPdf.Core.Font.CFF.run_calls_le
#print axioms LeanPdf.Core.Font.CFF.run_steps_le
#print axioms LeanPdf.Core.Font.CFF.evalList_size
#print axioms LeanPdf.Core.Font.CFF.CFFFont.advance_eq
#print axioms LeanPdf.Core.Font.CFF.CFFFont.numGlyphs_le_max

-- Phase 7, task 7.2a: fill core (SRC/LEAN/CODE/LeanPdf/Core/Raster/Fill.lean)
#print axioms LeanPdf.Core.Raster.Fill.bez_sub_chord
#print axioms LeanPdf.Core.Raster.Fill.chord_err
#print axioms LeanPdf.Core.Raster.Fill.flatten_err
#print axioms LeanPdf.Core.Raster.Fill.flatten_err_tol
#print axioms LeanPdf.Core.Raster.Fill.bezNum_eq
#print axioms LeanPdf.Core.Raster.Fill.roundDivI_err
#print axioms LeanPdf.Core.Raster.Fill.segCount_spec
#print axioms LeanPdf.Core.Raster.Fill.flatten_size_le
#print axioms LeanPdf.Core.Raster.Fill.rowLoop_inv
#print axioms LeanPdf.Core.Raster.Fill.fillEdges_size
#print axioms LeanPdf.Core.Raster.Fill.fillEdgesCounted_steps_le
#print axioms LeanPdf.Core.Raster.Fill.maskRect_le
#print axioms LeanPdf.Core.Raster.Fill.covByte_full

-- Phase 6, task 6.7c: CIDToGIDMap (SRC/LEAN/CODE/LeanPdf/Core/Text.lean)
#print axioms LeanPdf.Core.Text.CIDToGID.gid_table_lt

-- Phase 7, task 7.2c: clipping and path rendering (SRC/LEAN/CODE/LeanPdf/Core/Raster/Clip.lean)
#print axioms LeanPdf.Core.Raster.Clip.mul255_le_left
#print axioms LeanPdf.Core.Raster.Clip.mul255_le_right
#print axioms LeanPdf.Core.Raster.Clip.mul255_le_255
#print axioms LeanPdf.Core.Raster.Fill.Mask.tabulate_size
#print axioms LeanPdf.Core.Raster.Fill.Mask.tabulate_get
#print axioms LeanPdf.Core.Raster.Fill.Mask.inter_get_le_left
#print axioms LeanPdf.Core.Raster.Fill.Mask.inter_get_le_right
#print axioms LeanPdf.Core.Raster.Clip.covAt_le_mask
#print axioms LeanPdf.Core.Raster.Clip.covAt_le_clip
#print axioms LeanPdf.Core.Raster.Clip.covAt_le_255
#print axioms LeanPdf.Core.Raster.Clip.ClipCache.insert_length_le
#print axioms LeanPdf.Core.Raster.Clip.clipMaskC_steps_le
#print axioms LeanPdf.Core.Raster.Clip.renderItemsCounted_steps_le
#print axioms LeanPdf.Core.Raster.Clip.renderItems_size
#print axioms LeanPdf.Core.Raster.Clip.renderPaths_size
#print axioms LeanPdf.Core.Raster.Clip.pageSize_le

-- Phase 7, task 7.2b: stroking (SRC/LEAN/CODE/LeanPdf/Core/Raster/Stroke.lean)
#print axioms LeanPdf.Core.Raster.Stroke.sqrtQ_spec
#print axioms LeanPdf.Core.Raster.Stroke.sqrtQ_rel
#print axioms LeanPdf.Core.Raster.Stroke.pushPoly_size
#print axioms LeanPdf.Core.Raster.Stroke.emit_size
#print axioms LeanPdf.Core.Raster.Stroke.capStart_size
#print axioms LeanPdf.Core.Raster.Stroke.capEnd_size
#print axioms LeanPdf.Core.Raster.Stroke.dot_size
#print axioms LeanPdf.Core.Raster.Stroke.join_size
#print axioms LeanPdf.Core.Raster.Stroke.dashEnd_size
#print axioms LeanPdf.Core.Raster.Stroke.dashThrough_size
#print axioms LeanPdf.Core.Raster.Stroke.dashLoop_size
#print axioms LeanPdf.Core.Raster.Stroke.solidSub_size
#print axioms LeanPdf.Core.Raster.Stroke.strokeSub_size
#print axioms LeanPdf.Core.Raster.Stroke.strokeSubs_size
#print axioms LeanPdf.Core.Raster.Stroke.mkSegs_size
#print axioms LeanPdf.Core.Raster.Stroke.strokeDPath_size_le
#print axioms LeanPdf.Core.Raster.Stroke.subpaths_bound
#print axioms LeanPdf.Core.Raster.Stroke.strokeEdges_size_le

-- Phase 7, task 7.2d: raster caps in Limits
#print axioms LeanPdf.Core.Raster.Fill.segCount_tol_of_cap
#print axioms LeanPdf.Core.Raster.Fill.Config.one_le_segCap
#print axioms LeanPdf.Core.Raster.Stroke.Geo.make_polyCap

-- Phase 7, task 7.3a: glyph outlines (SRC/LEAN/CODE/LeanPdf/Core/Font/Outline.lean, SRC/LEAN/CODE/LeanPdf/Core/Raster/Glyph.lean)
#print axioms LeanPdf.Core.Font.Outline.PathAcc.size_le
#print axioms LeanPdf.Core.Font.Outline.PathAcc.push_size
#print axioms LeanPdf.Core.Raster.Glyph.Cache.insert_length_le
#print axioms LeanPdf.Core.Raster.Glyph.outlineToD_size
#print axioms LeanPdf.Core.Raster.Glyph.addGlyph_size_le
#print axioms LeanPdf.Core.Raster.Glyph.runPath_size_le
#print axioms LeanPdf.Core.Raster.Glyph.paintAll_size
#print axioms LeanPdf.Core.Raster.Glyph.renderItemG_size
#print axioms LeanPdf.Core.Raster.Glyph.renderPage_size

-- Phase 7, task 7.2e: fast compositor (SRC/LEAN/CODE/LeanPdf/Core/Raster/Clip.lean)
#print axioms LeanPdf.Core.Raster.Clip.composite_size
#print axioms LeanPdf.Core.Raster.Clip.compositeSpec_size
#print axioms LeanPdf.Core.Raster.Clip.compLoopSpec_size

-- Phase 7, task 7.3b: images (SRC/LEAN/CODE/LeanPdf/Core/Raster/Image.lean)
#print axioms LeanPdf.Core.Raster.Image.rd_eq_getB
#print axioms LeanPdf.Core.Raster.Image.sampleOffset_lt
#print axioms LeanPdf.Core.Raster.Image.samplesLoop_size
#print axioms LeanPdf.Core.Raster.Image.samples_size
#print axioms LeanPdf.Core.Raster.Image.pushPixel_size
#print axioms LeanPdf.Core.Raster.Image.rgbaLoop_size
#print axioms LeanPdf.Core.Raster.Image.finish_dims
#print axioms LeanPdf.Core.Raster.Image.decodePixmap_pixels
#print axioms LeanPdf.Core.Raster.Image.putPx_size
#print axioms LeanPdf.Core.Raster.Image.colLoop_size
#print axioms LeanPdf.Core.Raster.Image.rowLoop_size
#print axioms LeanPdf.Core.Raster.Image.place_size
#print axioms LeanPdf.Core.Raster.Image.placeRect_area_le
#print axioms LeanPdf.Core.Raster.Image.place_steps_le
#print axioms LeanPdf.Core.Raster.Image.renderImage_size
#print axioms LeanPdf.Core.Raster.Image.renderImage_steps_le

-- Phase 7, task 7.2f: fast scanline filler (SRC/LEAN/CODE/LeanPdf/Core/Raster/Fill.lean)
#print axioms LeanPdf.Core.Raster.Fill.fillEdgesSpec_size
#print axioms LeanPdf.Core.Raster.Fill.fillEdgesCountedSpec_steps_le
#print axioms LeanPdf.Core.Raster.Fill.sortAct_size
#print axioms LeanPdf.Core.Raster.Fill.rowLoopF_inv
#print axioms LeanPdf.Core.Raster.Fill.fillRows_spec

-- Phase 7, task 7.3e: image masks, smooth sampling, fast placement
#print axioms LeanPdf.Core.Raster.Image.u8_eq
#print axioms LeanPdf.Core.Raster.Image.samplesRows_size
#print axioms LeanPdf.Core.Raster.Image.keyLoop_size
#print axioms LeanPdf.Core.Raster.Image.push4_size
#print axioms LeanPdf.Core.Raster.Image.resCols_size
#print axioms LeanPdf.Core.Raster.Image.resRows_size
#print axioms LeanPdf.Core.Raster.Image.alphaLoop_size
#print axioms LeanPdf.Core.Raster.Image.matteLoop_size
#print axioms LeanPdf.Core.Raster.Image.pushAvg_size
#print axioms LeanPdf.Core.Raster.Image.boxCols_size
#print axioms LeanPdf.Core.Raster.Image.boxRows_size
#print axioms LeanPdf.Core.Raster.Image.size_ite
#print axioms LeanPdf.Core.Raster.Image.pixel_size
#print axioms LeanPdf.Core.Raster.Image.downscales_le

-- Phase 7, task 7.3c: transparency (SRC/LEAN/CODE/LeanPdf/Core/Raster/Transparency.lean, Run, Glyph wiring)
#print axioms LeanPdf.Core.Content.Run.FormJob.pre_post_le
#print axioms LeanPdf.Core.Content.Run.gsStep_pend
#print axioms LeanPdf.Core.Content.Run.gsR_good
#print axioms LeanPdf.Core.Raster.Transparency.blendSep_le
#print axioms LeanPdf.Core.Raster.Transparency.blendSep_normal
#print axioms LeanPdf.Core.Raster.Transparency.blendRGB_le
#print axioms LeanPdf.Core.Raster.Transparency.combinePx_size
#print axioms LeanPdf.Core.Raster.Transparency.span_size
#print axioms LeanPdf.Core.Raster.Transparency.spans_size
#print axioms LeanPdf.Core.Raster.Transparency.combine_size
#print axioms LeanPdf.Core.Raster.Transparency.addMask_length_le
#print axioms LeanPdf.Core.Raster.Transparency.fillBuf_size
#print axioms LeanPdf.Core.Raster.Transparency.beginLayer_open_le
#print axioms LeanPdf.Core.Raster.Transparency.beginLayer_size
#print axioms LeanPdf.Core.Raster.Transparency.endLayer_size
#print axioms LeanPdf.Core.Raster.Transparency.beginGroup_size
#print axioms LeanPdf.Core.Raster.Transparency.tabulate_size
#print axioms LeanPdf.Core.Raster.Transparency.maskFrom_size
#print axioms LeanPdf.Core.Raster.Transparency.addMask_stack
#print axioms LeanPdf.Core.Raster.Transparency.paintFx_inv
#print axioms LeanPdf.Core.Raster.Transparency.renderTx_inv
#print axioms LeanPdf.Core.Raster.Transparency.foldl_renderTx_inv
#print axioms LeanPdf.Core.Raster.Transparency.renderTx_items_size
#print axioms LeanPdf.Core.Raster.Glyph.renderItemG_tx
#print axioms LeanPdf.Core.Raster.Glyph.painterG_lawful

-- Phase 7, task 7.3d: shadings (SRC/LEAN/CODE/LeanPdf/Core/Raster/Shading.lean)
#print axioms LeanPdf.Core.Raster.Shading.Fn.eval_length
#print axioms LeanPdf.Core.Raster.Shading.lutIdx_lt
#print axioms LeanPdf.Core.Raster.Shading.buildLut_size
#print axioms LeanPdf.Core.Raster.Shading.paint_size
#print axioms LeanPdf.Core.Raster.Shading.paint_steps_le
#print axioms LeanPdf.Core.Raster.Shading.paintMesh_inv
#print axioms LeanPdf.Core.Raster.Shading.withBBox_cost
#print axioms LeanPdf.Core.Raster.Shading.renderShading_size
#print axioms LeanPdf.Core.Raster.Shading.renderShading_steps_le
#print axioms LeanPdf.Core.Raster.Shading.renderPatternFill_size
#print axioms LeanPdf.Core.Raster.Shading.renderFill_size

-- Phase 7, task 7.3f: display-list gaps
#print axioms LeanPdf.Core.Content.Run.annotAll_length
#print axioms LeanPdf.Core.Raster.Shading.paintPattern_size
#print axioms LeanPdf.Core.Raster.Shading.renderStroke_size

-- Phase 7, task 7.3g: tiling patterns (SRC/LEAN/CODE/LeanPdf/Core/Raster/Tiling.lean)
#print axioms LeanPdf.Core.Raster.Tiling.blitRow_size
#print axioms LeanPdf.Core.Raster.Tiling.blitRows_size
#print axioms LeanPdf.Core.Raster.Tiling.blit_size
#print axioms LeanPdf.Core.Raster.Tiling.forTiles_inv
#print axioms LeanPdf.Core.Raster.Tiling.meanFill_size
#print axioms LeanPdf.Core.Raster.Tiling.modeA_size
#print axioms LeanPdf.Core.Raster.Tiling.modeB_size
#print axioms LeanPdf.Core.Raster.Tiling.renderTiling_size
#print axioms LeanPdf.Core.Raster.Tiling.renderTilingFill_size

-- Phase 7, task 7.2g: layer dirty rects, fast combine
#print axioms LeanPdf.Core.Raster.Clip.u8_eq
#print axioms LeanPdf.Core.Raster.Clip.toNat_u8_le
#print axioms LeanPdf.Core.Raster.Clip.blend_eq
#print axioms LeanPdf.Core.Raster.Transparency.combinePxF_size
#print axioms LeanPdf.Core.Raster.Transparency.spanF_size
#print axioms LeanPdf.Core.Raster.Transparency.spansF_size
#print axioms LeanPdf.Core.Raster.Transparency.combineFast_size
#print axioms LeanPdf.Core.Raster.Transparency.openCount_touchStack
#print axioms LeanPdf.Core.Raster.Transparency.touchStack_ok
#print axioms LeanPdf.Core.Raster.Transparency.touch_sized
#print axioms LeanPdf.Core.Raster.Transparency.pushN_size
#print axioms LeanPdf.Core.Raster.Transparency.appendN_size
#print axioms LeanPdf.Core.Raster.Transparency.copySlice_size
#print axioms LeanPdf.Core.Raster.Transparency.copyIn_size
#print axioms LeanPdf.Core.Raster.Transparency.copyRows_size
#print axioms LeanPdf.Core.Raster.Transparency.fillRows_size
#print axioms LeanPdf.Core.Raster.Transparency.beginItem_size
#print axioms LeanPdf.Core.Raster.Transparency.beginItem_open_le
#print axioms LeanPdf.Core.Raster.Transparency.lumLoop_size
#print axioms LeanPdf.Core.Raster.Transparency.alphaLoop_size
#print axioms LeanPdf.Core.Raster.Transparency.maskFromSpec_size

-- Phase 8, task 8.3: annotation appearance streams (SRC/LEAN/CODE/LeanPdf/Core/Annot.lean)
#print axioms LeanPdf.Core.Annot.aOf_corners
#print axioms LeanPdf.Core.Annot.parseAll_length
#print axioms LeanPdf.Core.Annot.widgetsLast_length
#print axioms LeanPdf.Core.Annot.collect_drawn_le
#print axioms LeanPdf.Core.Annot.runOne_good
#print axioms LeanPdf.Core.Annot.foldl_runOne_good
#print axioms LeanPdf.Core.Annot.runAppearances_ops_le
#print axioms LeanPdf.Core.Annot.runAppearances_items_le
#print axioms LeanPdf.Core.Annot.pageAnnots_bounds

-- Phase 7, task 7.2i: integer stroker
#print axioms LeanPdf.Core.Raster.Stroke.gridQ_err

-- Phase 7, task 7.2h: fixed-point glyph transforms
#print axioms LeanPdf.Core.Raster.Glyph.outlineToDF_size
#print axioms LeanPdf.Core.Raster.Glyph.runPathSpec_size_le

-- Phase 8, task 8.2a: Tcl quoting (SRC/LEAN/CODE/LeanPdf/Shell/App/Tcl*.lean, copied from bib-lean)
#print axioms LeanPdf.Shell.App.Tcl.parseWordStr_quote
#print axioms LeanPdf.Shell.App.Tcl.parseWord_quoteList
#print axioms LeanPdf.Shell.App.Tcl.parseWordStr_quote_append
#print axioms LeanPdf.Shell.App.Tcl.parseCmd_render
#print axioms LeanPdf.Shell.App.Tcl.parseScript_render
#print axioms LeanPdf.Shell.App.Tcl.nul_not_mem_quoteList

-- Phase 7, task 7.2j: bucketed filler, forward differences
#print axioms LeanPdf.Core.Raster.Fill.ySort_size
#print axioms LeanPdf.Core.Raster.Fill.bezNum_d3
#print axioms LeanPdf.Core.Raster.Fill.bezNum_fd0
#print axioms LeanPdf.Core.Raster.Fill.cubicLoopFD_eq
#print axioms LeanPdf.Core.Raster.Fill.cubicFD_eq

-- Phase 8, task 8.2b: viewer zoom anchoring
#print axioms LeanPdf.Shell.App.View.reanchor_self

-- Phase 8, task 8.3b: shared annotation budget, annotation text
#print axioms LeanPdf.Core.Annot.docAnnots_shared_ops
#print axioms LeanPdf.Core.Annot.withAnnots_glyphs

-- Phase 7, task 7.3h2: tiling strokes, text, full cell painter
#print axioms LeanPdf.Core.Raster.Tiling.renderTilingStroke_size
#print axioms LeanPdf.Core.Raster.Tiling.paintTilingMask_size
#print axioms LeanPdf.Core.Raster.Glyph.renderItemWith_size
#print axioms LeanPdf.Core.Raster.Glyph.renderItemWith_tx
#print axioms LeanPdf.Core.Raster.Glyph.cellPainterD_size

-- Phase 8, task 8.2c: viewer search soundness
#print axioms LeanPdf.Shell.App.Select.findAll_sound

-- Phase 8, task 8.2d: viewer links and history
#print axioms LeanPdf.Shell.App.Links.toNat_ofNat_small
#print axioms LeanPdf.Shell.App.Links.hexDigit_ascii
#print axioms LeanPdf.Shell.App.Links.uriByte_ascii
#print axioms LeanPdf.Shell.App.Links.uriText_ascii
#print axioms LeanPdf.Shell.App.Links.History.back_push

-- Phase 8, task 8.4: library API (SRC/LEAN/CODE/LeanPdf/Api.lean)
#print axioms LeanPdf.Api.openBytes_strict
#print axioms LeanPdf.Api.toPage_toScreen
#print axioms LeanPdf.Api.toScreen_toPage
#print axioms LeanPdf.Api.toScreen_eq
#print axioms LeanPdf.Api.pageText_glyphs_ofCore
#print axioms LeanPdf.Api.pageText_glyphs
#print axioms LeanPdf.Api.glyph_provenance
#print axioms LeanPdf.Api.glyph_codes
#print axioms LeanPdf.Api.renderPage_size
#print axioms LeanPdf.Api.outline_bounded

-- Phase 8, task 8.3d: NoRotate
#print axioms LeanPdf.Core.Annot.noRotate_fixes_corner

-- Phase 7, task 7.3i1: knockout group emission (spec)
#print axioms LeanPdf.Spec.Content.paintItems_eq

-- Phase 7, task 7.3j: Type 3 fonts (SRC/LEAN/CODE/LeanPdf/Core/Raster/Type3.lean)
#print axioms LeanPdf.Core.Raster.Type3.renderRun_size
#print axioms LeanPdf.Core.Raster.Type3.drawGlyph_size
#print axioms LeanPdf.Core.Raster.Type3.drawImages_size
#print axioms LeanPdf.Core.Raster.Type3.drawImage_size
#print axioms LeanPdf.Core.Raster.Type3.placeNoFit_size

-- Phase 7, task 7.6a: baseline JPEG (SRC/LEAN/CODE/LeanPdf/Quarantine/DCT.lean)
#print axioms LeanPdf.Quarantine.DCT.decode_pixels
#print axioms LeanPdf.Quarantine.DCT.finalize_pixels

-- Phase 7, task 7.3k: MuPDF stencil scaler for Type 3 glyphs
#print axioms LeanPdf.Core.Raster.Type3.drawImageWith_size
#print axioms LeanPdf.Core.Raster.Type3.drawImagesC_size
#print axioms LeanPdf.Core.Raster.Type3.drawCached_size

-- Phase 7, task 7.3l: page-wide Type 3 glyph cache
#print axioms LeanPdf.Core.Raster.Type3.GlyphCache.insert_count_le
#print axioms LeanPdf.Core.Raster.Type3.GlyphCache.insert_bytes_le
-- Phase 7, task 7.7: substitute fonts
#print axioms LeanPdf.Core.Raster.Subst.widthTable_length_le
#print axioms LeanPdf.Core.Raster.Glyph.substCodes_size
-- Phase 6, task 6.8d: ActualText marked content
#print axioms LeanPdf.Core.Text.shownItems_eq_extract
#print axioms LeanPdf.Spec.Content.mark_step
#print axioms LeanPdf.Core.Content.Interp.markOp_marks_le
-- Phase 9, task 9.5a: incremental-update writer (C7)
#print axioms LeanPdf.Spec.Write.save_appends_only
#print axioms LeanPdf.Spec.Write.writeAnnots_prefix
#print axioms LeanPdf.Spec.Write.writeAnnots_chain
#print axioms LeanPdf.Spec.Write.writeAnnots_untouched
#print axioms LeanPdf.Spec.Write.writeAnnots_open
#print axioms LeanPdf.Spec.Write.writeAnnots_annots
#print axioms LeanPdf.Spec.Write.plan_marks
#print axioms LeanPdf.Spec.Write.plan_page
#print axioms LeanPdf.Spec.Write.newDict_lookup_ne
#print axioms LeanPdf.Spec.Write.serialize_roundtrip
-- Phase 9, task 9.4: marks model
#print axioms LeanPdf.Shell.App.Marks.Store.add_id
#print axioms LeanPdf.Shell.App.Marks.Store.add_next
-- Phase 9, task 9.5b: annotation objects for user marks
#print axioms LeanPdf.Spec.Write.writeAnnots_aux
#print axioms LeanPdf.Core.Write.Annots.utf16_utf16be
#print axioms LeanPdf.Core.Write.Annots.textOf_textBytes_utf16
#print axioms LeanPdf.Core.Write.Annots.annotDicts_isAnnot
#print axioms LeanPdf.Core.Write.Annots.IsAnnot.lookup
#print axioms LeanPdf.Core.Write.Annots.build_ok
#print axioms LeanPdf.Core.Write.Annots.quadsOf_quadPoints
#print axioms LeanPdf.Core.Write.Annots.quadPoints_length
#print axioms LeanPdf.Core.Write.Annots.pageDicts_length
#print axioms LeanPdf.Core.Write.Annots.decRound_canonical
-- Phase 9, task 9.8: bubble placement
#print axioms LeanPdf.Shell.App.Bubble.place_inside
#print axioms LeanPdf.Shell.App.Bubble.clampInto_lo
#print axioms LeanPdf.Shell.App.Bubble.clampInto_hi
#print axioms LeanPdf.Shell.App.Bubble.Ui.escape_closes
-- Phase 6, task 6.8f: text clipped by clip paths
#print axioms LeanPdf.Core.Text.unclipped_of_none
-- Phase 9, task 9.5f: annotating encrypted documents (writer rule W10)
#print axioms LeanPdf.Spec.Write.writeAnnots_aux_plain
#print axioms LeanPdf.Spec.Write.writeAnnots_crypt
#print axioms LeanPdf.Spec.Write.sameCrypt_ok
#print axioms LeanPdf.Core.Write.Incremental.auxBody_none
#print axioms LeanPdf.Core.Write.Encrypt.pkcs7Pad_size
#print axioms LeanPdf.Core.Write.Encrypt.pkcs7Pad_mod
#print axioms LeanPdf.Core.Write.Encrypt.pkcs7Pad_gt
#print axioms LeanPdf.Core.Write.Encrypt.encLen_none
-- Phase 7, task 7.9: render-time tail
#print axioms LeanPdf.Core.Raster.Stroke.arcCountGoI_eq
#print axioms LeanPdf.Core.Raster.Stroke.arcCount_eq
#print axioms LeanPdf.Core.Raster.Stroke.strokePathT_empty
#print axioms LeanPdf.Core.Raster.Transparency.restoreAll_size
#print axioms LeanPdf.Core.Raster.Transparency.materializeTop_sized
#print axioms LeanPdf.Core.Raster.Transparency.materializeS_inv
#print axioms LeanPdf.Core.Raster.Transparency.knockItemL_inv
#print axioms LeanPdf.Core.Raster.Transparency.paintKL_inv
#print axioms LeanPdf.Core.Raster.Transparency.paintKTL_inv
#print axioms LeanPdf.Core.Raster.Transparency.pushKnockL_size
-- Phase 9, task 9.3: view-mode layout
#print axioms LeanPdf.Shell.App.View.mem_spreadPages
#print axioms LeanPdf.Shell.App.View.spreadOf_lt_count
#print axioms LeanPdf.Shell.App.View.spreadOf_spreadFirst
#print axioms LeanPdf.Shell.App.View.nextPage_spread
#print axioms LeanPdf.Shell.App.View.stack_pairwise
-- Phase 7, task 7.9b: per-page form cache
#print axioms LeanPdf.Core.Content.Run.formJobT_num
#print axioms LeanPdf.Core.Content.Run.FormCache.find?_spec
#print axioms LeanPdf.Core.Content.Run.FormCache.code_hit
#print axioms LeanPdf.Core.Content.Run.FormCache.code_miss
#print axioms LeanPdf.Core.Content.Run.FormCache.code_ok
#print axioms LeanPdf.Core.Content.Run.FormCache.code_fst_eq
#print axioms LeanPdf.Core.Content.runPageUncached_ops_le
#print axioms LeanPdf.Core.Content.runPageUncached_items_le
-- Phase 9, task 9.5g: edits and removals of saved marks (writer rule W11)
#print axioms LeanPdf.Spec.Write.save_edits_appends_only
#print axioms LeanPdf.Spec.Write.writeUpdate_page_kept
#print axioms LeanPdf.Spec.Write.writeUpdate_prefix
#print axioms LeanPdf.Spec.Write.writeUpdate_chain
#print axioms LeanPdf.Spec.Write.writeUpdate_untouched
#print axioms LeanPdf.Spec.Write.writeUpdate_open
#print axioms LeanPdf.Spec.Write.writeUpdate_annots
#print axioms LeanPdf.Spec.Write.writeUpdate_sups
#print axioms LeanPdf.Spec.Write.writeUpdate_aux
#print axioms LeanPdf.Spec.Write.writeUpdate_crypt
#print axioms LeanPdf.Spec.Write.planUpdate_edits
#print axioms LeanPdf.Spec.Write.plan_removed
#print axioms LeanPdf.Spec.Write.plan_sups
#print axioms LeanPdf.Spec.Write.mem_kept
#print axioms LeanPdf.Spec.Write.newDict_annots_kept
-- Phase 7, task 7.9c: 64-bit chord geometry
#print axioms LeanPdf.Core.Raster.Stroke.mulW_toNat
#print axioms LeanPdf.Core.Raster.Stroke.mul128_eq
#print axioms LeanPdf.Core.Raster.Stroke.sqInv_step
#print axioms LeanPdf.Core.Raster.Stroke.sqInv_sqrt
#print axioms LeanPdf.Core.Raster.Stroke.sqDigit_toNat
#print axioms LeanPdf.Core.Raster.Stroke.isqLoop_eq
#print axioms LeanPdf.Core.Raster.Stroke.isqrtW_eq
#print axioms LeanPdf.Core.Raster.Stroke.gcd64_eq
#print axioms LeanPdf.Core.Raster.Stroke.roundDivI_qr
#print axioms LeanPdf.Core.Raster.Stroke.rdivFin_eq
#print axioms LeanPdf.Core.Raster.Stroke.shLoop_eq
#print axioms LeanPdf.Core.Raster.Stroke.rdiv36_eq
#print axioms LeanPdf.Core.Raster.Stroke.mul64_toInt
#print axioms LeanPdf.Core.Raster.Stroke.lin64_toInt
#print axioms LeanPdf.Core.Raster.Stroke.abs64_toNat
#print axioms LeanPdf.Core.Raster.Stroke.IMatW.of_ok
#print axioms LeanPdf.Core.Raster.Stroke.ratW_eq
-- Phase 9, task 9.5e: C7 at the value level
#print axioms LeanPdf.Spec.Write.writeUpdate_value
#print axioms LeanPdf.Spec.Write.writeAnnots_value
#print axioms LeanPdf.Spec.Write.c7Value
#print axioms LeanPdf.Spec.Write.c7Value_plain
#print axioms LeanPdf.Spec.Write.c7ValueAnnots
#print axioms LeanPdf.Spec.Write.openFile_self
#print axioms LeanPdf.Spec.Write.keys_notLen
#print axioms LeanPdf.Spec.WritePrefix.resolveLengthAux_transfer
#print axioms LeanPdf.Spec.WritePrefix.resolveLengthAux_det
#print axioms LeanPdf.Spec.WritePrefix.parseIndirectResolved_transfer
#print axioms LeanPdf.Spec.WritePrefix.fetchCompressed_transfer
#print axioms LeanPdf.Spec.WritePrefix.getObject_transfer
#print axioms LeanPdf.Spec.WritePrefix.notLen_of_dict
#print axioms LeanPdf.Spec.WritePrefix.lookup_eq
#print axioms LeanPdf.Spec.WritePrefix.crypt_eq_of_ref
-- Phase 9, task 9.5e2: value-level C7 without side condition
#print axioms LeanPdf.Spec.Write.sameHandler_ok
#print axioms LeanPdf.Spec.Write.sameState_ok
#print axioms LeanPdf.Spec.Write.checkObjects_crypt
#print axioms LeanPdf.Spec.Write.writeUpdate_crypt_eq
#print axioms LeanPdf.Spec.Write.writeAnnots_crypt_eq
#print axioms LeanPdf.Spec.Write.writeUpdate_value'
#print axioms LeanPdf.Spec.Write.writeAnnots_value'
#print axioms LeanPdf.Spec.Write.c7Value'
#print axioms LeanPdf.Spec.Write.c7ValueAnnots'
-- Phase 8, task 8.6: image memory bounds
#print axioms LeanPdf.Core.Raster.Image.rowRGBA_size
#print axioms LeanPdf.Core.Raster.Image.Src.row_size
#print axioms LeanPdf.Core.Raster.Image.gridRow_size
#print axioms LeanPdf.Core.Raster.Image.gridRows_size
#print axioms LeanPdf.Core.Raster.Image.pushSums_size
#print axioms LeanPdf.Core.Raster.Image.boxGrid_size
#print axioms LeanPdf.Core.Raster.Image.fitTarget_le
#print axioms LeanPdf.Core.Raster.Image.finishTo_dims
-- Phase 9, task 9.9: FreeText and Ink
#print axioms LeanPdf.Core.Write.Annots.mkAnnot_lookup
#print axioms LeanPdf.Core.Write.Annots.mkAnnot_lookup_first
#print axioms LeanPdf.Core.Write.Annots.freeTextDict_shape
#print axioms LeanPdf.Core.Write.Annots.inkDict_shape
#print axioms LeanPdf.Core.Write.Annots.inkListObj_length
#print axioms LeanPdf.Core.Write.Annots.inkListObj_getElem?
#print axioms LeanPdf.Core.Write.Annots.strokeNums_length
#print axioms LeanPdf.Core.Write.Annots.slots_freeText_ink
#print axioms LeanPdf.Shell.App.Bubble.Ui.selectEditor_exclusive
#print axioms LeanPdf.Shell.App.Bubble.Ui.toolClick_exclusive
-- Phase 8, task 8.10: pre-sized Flate output, filled buffers
#print axioms LeanPdf.Core.Filter.applyStages_cap
#print axioms LeanPdf.Core.Filter.applyStagesB_cap
#print axioms LeanPdf.Core.Filter.decodeStream_eq
#print axioms LeanPdf.Core.Filter.decodeOne_cap
#print axioms LeanPdf.Core.Filter.Flate.flateDecode_cap
#print axioms LeanPdf.Core.Raster.Clip.filledBuf_eq
#print axioms LeanPdf.Core.Doc.OpenSettings.read_dest_page
#print axioms LeanPdf.Core.Doc.OpenSettings.titleOf_le
#print axioms LeanPdf.Core.Doc.OpenSettings.zoomOf_percent_bounds
#print axioms LeanPdf.Core.Doc.OptionalContent.isVisible_inactive
#print axioms LeanPdf.Core.Doc.OptionalContent.isVisible_default
#print axioms LeanPdf.Core.Doc.OptionalContent.State.set_known
#print axioms LeanPdf.Core.Doc.OptionalContent.orderOf_count_le
#print axioms LeanPdf.Core.Content.OcMarks.push_visible
#print axioms LeanPdf.Core.Content.OcMarks.pop_visible
#print axioms LeanPdf.Core.Content.Run.ocKeep_length_le
#print axioms LeanPdf.Core.Content.Run.ocKeep_visible
#print axioms LeanPdf.Core.Content.Run.bdcVisible_inactive
#print axioms LeanPdf.Core.Content.Run.dictVisible_inactive
#print axioms LeanPdf.Core.Content.Run.ocTrack_inactive
#print axioms LeanPdf.Core.Content.Run.gsStep_oc
#print axioms LeanPdf.Core.Content.Run.stepR_oc_visible
#print axioms LeanPdf.Core.Content.Run.foldl_oc_visible
#print axioms LeanPdf.Core.Content.Run.runOps_oc_visible
#print axioms LeanPdf.Core.Doc.Attachments.list_entries_le
#print axioms LeanPdf.Core.Doc.Attachments.clean_length_le
#print axioms LeanPdf.Core.Doc.Attachments.clean_safe
#print axioms LeanPdf.Core.Doc.Attachments.fileNameOf_noSlash
#print axioms LeanPdf.Core.Doc.Attachments.decode_size_le
#print axioms LeanPdf.Shell.App.Marks.History.undo_record
#print axioms LeanPdf.Shell.App.Marks.History.redo_undo
#print axioms LeanPdf.Shell.App.Marks.History.undo_redo
#print axioms LeanPdf.Shell.App.Marks.History.undo_redo_of_last
#print axioms LeanPdf.Shell.App.Marks.History.start_bounded
#print axioms LeanPdf.Shell.App.Marks.History.record_bounded
#print axioms LeanPdf.Shell.App.Marks.History.undo_bounded
#print axioms LeanPdf.Shell.App.Marks.History.redo_bounded
#print axioms LeanPdf.Shell.App.Toolbar.Transient.mem_order
#print axioms LeanPdf.Shell.App.Toolbar.onEscape_sub
#print axioms LeanPdf.Shell.App.Toolbar.onEscape_nonempty
#print axioms LeanPdf.Shell.App.Toolbar.mem_onClick
#print axioms LeanPdf.Shell.App.Toolbar.onOpen_rivals
#print axioms LeanPdf.Shell.App.Toolbar.Transient.not_self_rival
#print axioms LeanPdf.Shell.App.View.stepInZ_gt
#print axioms LeanPdf.Shell.App.View.stepOutZ_lt
#print axioms LeanPdf.Shell.App.View.stepInZ_isSome
#print axioms LeanPdf.Shell.App.View.stepOutZ_isSome
#print axioms LeanPdf.Shell.App.View.quant_mono
#print axioms LeanPdf.Shell.App.View.pctZoom_mono
#print axioms LeanPdf.Shell.App.View.zoomSteps_pairwise
#print axioms LeanPdf.Shell.App.View.stepOutZ_stepInZ_le
#print axioms LeanPdf.Shell.App.Toolbar.Mode.of_default
#print axioms LeanPdf.Shell.App.Toolbar.Mode.of_selectTool
#print axioms LeanPdf.Shell.App.Toolbar.pressed_unique
#print axioms LeanPdf.Shell.App.Toolbar.Mode.of_selectEditor_twice
#print axioms LeanPdf.Shell.App.Toolbar.Mode.of_toolClick_twice
#print axioms LeanPdf.Shell.App.Select.shape_covers
#print axioms LeanPdf.Shell.App.Select.meetAt_spec
#print axioms LeanPdf.Shell.App.Select.bandAt_meet
#print axioms LeanPdf.Shell.App.Select.bandAt_covers
-- Phase 12, task 12.7: C4 with explicit hypotheses (SRC/LEAN/PROOFS/LeanPdfProof/Spec/RepairAgree.lean)
#print axioms LeanPdf.Spec.RepairAgree.repair_agrees_with_strict
#print axioms LeanPdf.Spec.RepairAgree.repair_agrees_with_strict_of_check
#print axioms LeanPdf.Spec.RepairAgree.entries_eq
#print axioms LeanPdf.Spec.RepairAgree.newestHits_mem_iff
#print axioms LeanPdf.Core.Write.Encrypt.aesEncrypt_prefix
#print axioms LeanPdf.Core.Write.Encrypt.aesEncrypt_extract
#print axioms LeanPdf.Core.Write.Encrypt.aesEncrypt_iv_ne
-- Phase 12, task 12.7a: C4 with free entries (SRC/LEAN/PROOFS/LeanPdfProof/Spec/RepairAgreeFree.lean)
#print axioms LeanPdf.Spec.RepairAgreeFree.c4_free
#print axioms LeanPdf.Spec.RepairAgreeFree.c4_free_check
#print axioms LeanPdf.Spec.RepairAgreeFree.resolveLengthAux_mono
#print axioms LeanPdf.Spec.RepairAgreeFree.parseIndirectResolved_mono
#print axioms LeanPdf.Spec.RepairAgreeFree.fetchCompressed_mono
#print axioms LeanPdf.Spec.RepairAgreeFree.resolve_agree
#print axioms LeanPdf.Spec.RepairAgreeFree.getObject_agree
-- Phase 12, task 12.1: true strict mode
#print axioms LeanPdf.Core.Open.openFileWith_true
#print axioms LeanPdf.Core.Open.openFileWith_false
#print axioms LeanPdf.Core.Open.openFileLogged_strictOnly
#print axioms LeanPdf.Core.Open.openFileLogged_refused
#print axioms LeanPdf.Core.Open.strictOpen_not_repaired
#print axioms LeanPdf.Core.Open.openFileWith_false_repaired
#print axioms LeanPdf.Core.Open.openFileBLogged_true
#print axioms LeanPdf.Core.Open.openFileBLogged_false
#print axioms LeanPdf.Core.Open.strictOpenB_not_repaired
#print axioms LeanPdf.Core.Open.Session.openLogged_true
#print axioms LeanPdf.Core.Open.Session.openLogged_false
#print axioms LeanPdf.parseLogged_strictOnly
#print axioms LeanPdf.parseLogged_refused
#print axioms LeanPdf.Api.openBytes_strict_no_repair
-- Phase 12, task 12.5: invisible-text provenance
#print axioms LeanPdf.Core.Text.runGlyphs_visible
#print axioms LeanPdf.Core.Text.extract_visible
#print axioms LeanPdf.Core.Text.Options.keeps_hiddenWhy
#print axioms LeanPdf.Core.Text.Options.hiddenWhy_isSome_of_invisible
-- Phase 12, task 12.7b: C4 with a byte-level hypothesis (SRC/LEAN/PROOFS/LeanPdfProof/Spec/RepairAgreeBytes.lean)
#print axioms LeanPdf.Spec.RepairAgreeBytes.c4_bytes
#print axioms LeanPdf.Spec.RepairAgreeBytes.c4_bytes_check
#print axioms LeanPdf.Spec.RepairAgreeBytes.c4_free_bytes
#print axioms LeanPdf.Spec.RepairAgreeBytes.c4_free_bytes_check
#print axioms LeanPdf.Spec.RepairAgreeBytes.hits_eq_headers
#print axioms LeanPdf.Spec.RepairAgreeBytes.hits_sublist_headers
#print axioms LeanPdf.Spec.RepairAgreeBytes.mem_headers
#print axioms LeanPdf.Spec.RepairAgreeFree.c4_free_eq
#print axioms LeanPdf.Spec.RepairAgreeFree.c4_free_eq_check
#print axioms LeanPdf.Spec.RepairAgreeFree.getObject_eq
-- Phase 12, task 12.8: raster error bounds
#print axioms LeanPdf.Spec.RasterError.mul_err
#print axioms LeanPdf.Spec.RasterError.ctm_err
#print axioms LeanPdf.Spec.RasterError.ctm_err_linear
#print axioms LeanPdf.Spec.RasterError.ctm_apply_err
#print axioms LeanPdf.Spec.RasterError.ofDecimal_err
#print axioms LeanPdf.Spec.RasterError.toSub_err
#print axioms LeanPdf.Spec.RasterError.polyline_tol
#print axioms LeanPdf.Spec.RasterError.device_curve_err
#print axioms LeanPdf.Spec.RasterError.qd_err

-- Phase 12, task 12.2a: document worker protocol (SRC/LEAN/CODE/LeanPdf/Shell/Worker/Protocol.lean)
#print axioms LeanPdf.Shell.Worker.Protocol.Codec.decNatAux_rt
#print axioms LeanPdf.Shell.Worker.Protocol.Codec.decItems_rt
#print axioms LeanPdf.Shell.Worker.Protocol.decodeBody_rt
#print axioms LeanPdf.Shell.Worker.Protocol.decodeFrame_at
#print axioms LeanPdf.Shell.Worker.Protocol.decodeFrame_encodeFrame
#print axioms LeanPdf.Shell.Worker.Protocol.decodeFrame_tooLong
#print axioms LeanPdf.Shell.Worker.Protocol.decodeFrame_next_le
#print axioms LeanPdf.Shell.Worker.Protocol.decodeStream_encodeFrames
#print axioms LeanPdf.Shell.Worker.Protocol.decodeFrame_prefix
#print axioms LeanPdf.Shell.Worker.Protocol.requestCap_lt
#print axioms LeanPdf.Shell.Worker.Protocol.responseCap_lt
#print axioms LeanPdf.Shell.Worker.Protocol.request_roundtrip
#print axioms LeanPdf.Shell.Worker.Protocol.response_roundtrip
#print axioms LeanPdf.Shell.Worker.Protocol.request_frame_roundtrip
#print axioms LeanPdf.Shell.Worker.Protocol.response_frame_roundtrip
#print axioms LeanPdf.Shell.Worker.Protocol.request_stream
#print axioms LeanPdf.Shell.Worker.Protocol.response_stream
#print axioms LeanPdf.Shell.Worker.Protocol.request_prefix
#print axioms LeanPdf.Shell.Worker.Protocol.response_prefix
#print axioms LeanPdf.Shell.Worker.Protocol.frame_bounded
-- Phase 12, task 12.7c: C4 for encrypted files and compressed entries (SRC/LEAN/PROOFS/LeanPdfProof/Spec/RepairAgreeExt.lean)
#print axioms LeanPdf.Spec.RepairAgreeExt.c4_enc
#print axioms LeanPdf.Spec.RepairAgreeExt.c4_enc_check
#print axioms LeanPdf.Spec.RepairAgreeExt.c4_comp
#print axioms LeanPdf.Spec.RepairAgreeExt.c4_comp_check
#print axioms LeanPdf.Spec.RepairAgreeExt.getObject_eq_crypt
#print axioms LeanPdf.Spec.RepairAgreeExt.getObject_sec
#print axioms LeanPdf.Spec.RepairAgreeExt.withCrypt_congr
#print axioms LeanPdf.Spec.RepairAgreeExt.getObject_sub
-- Phase 12, task 12.8b: remaining raster error bounds (SRC/LEAN/PROOFS/LeanPdfProof/Spec/RasterError2.lean)
#print axioms LeanPdf.Spec.RasterError2.weightI_near
#print axioms LeanPdf.Spec.RasterError2.smoothI_near
#print axioms LeanPdf.Spec.RasterError2.dist_down
#print axioms LeanPdf.Spec.RasterError2.dist_up
#print axioms LeanPdf.Spec.RasterError2.sum_near
#print axioms LeanPdf.Spec.RasterError2.checkWeightsB_sum
#print axioms LeanPdf.Spec.RasterError2.weightsAtI_eq
#print axioms LeanPdf.Spec.RasterError2.step_near
#print axioms LeanPdf.Spec.RasterError2.stepI_toInt_clamped
#print axioms LeanPdf.Spec.RasterError2.isqrtFrom_bound
#print axioms LeanPdf.Spec.RasterError2.powNat_near
#print axioms LeanPdf.Spec.RasterError2.exp_component_near
#print axioms LeanPdf.Spec.RasterError2.bil_near
-- Phase 12, task 12.7e: repair rule R6 (object streams)
#print axioms LeanPdf.Repair.r6Raw_bounds
#print axioms LeanPdf.Repair.repair_scan
#print axioms LeanPdf.Repair.repair_entries
#print axioms LeanPdf.Repair.objStmAdds_new
#print axioms LeanPdf.Spec.RepairAgreeExt.getObject_sub2
#print axioms LeanPdf.Spec.RepairAgreeExt.resolve_sub2
#print axioms LeanPdf.Spec.RepairAgreeExt.trailerOk_toComp
#print axioms LeanPdf.Shell.Worker.Protocol.hexVal_hexDigit
#print axioms LeanPdf.Shell.Worker.Protocol.hexDec_hexEnc
#print axioms LeanPdf.Shell.Worker.Protocol.limitsOfHex_limitsHex
-- Phase 12, task 12.7f: exact C4 for compressed entries (SRC/LEAN/PROOFS/LeanPdfProof/Spec/RepairAgreeComp.lean)
#print axioms LeanPdf.Spec.RepairAgreeComp.c4_comp_eq
#print axioms LeanPdf.Spec.RepairAgreeComp.c4_comp_eq_check
#print axioms LeanPdf.Spec.RepairAgreeComp.c4_comp_strip
#print axioms LeanPdf.Spec.RepairAgreeComp.c4_comp_strip_check
-- Phase 12, task 12.3: per-operation budget
#print axioms LeanPdf.Shell.App.Budget.Pool.used_le_ceiling
#print axioms LeanPdf.Shell.App.Budget.Pool.reserve_used
#print axioms LeanPdf.Shell.App.Budget.Pool.reserve_none
#print axioms LeanPdf.Shell.App.Budget.Pool.release_reserve
#print axioms LeanPdf.Shell.App.Budget.Pool.release_release
#print axioms LeanPdf.Shell.App.Budget.Pool.release_used_le
#print axioms LeanPdf.Shell.App.Budget.Pool.admit_reserved
#print axioms LeanPdf.Shell.App.Budget.page_fits_pool
#print axioms LeanPdf.Shell.App.Budget.Allowance.spendAll_le
-- Phase 12, task 12.7h: R6 after withCrypt, exact C4 for encrypted files with compressed entries
#print axioms LeanPdf.Spec.RepairAgreeEncComp.c4_enc_comp
#print axioms LeanPdf.Spec.RepairAgreeEncComp.c4_enc_comp_check
#print axioms LeanPdf.Spec.RepairAgreeEncComp.encryptDict_transfer
#print axioms LeanPdf.Spec.RepairAgreeEncComp.parseIndirectWith_obj
#print axioms LeanPdf.Core.Open.withObjStmEnc_fields
#print axioms LeanPdf.Core.Open.withObjStmEnc_xref
#print axioms LeanPdf.Core.Open.repairOpen_ok
#print axioms LeanPdf.Repair.withObjStm_eq_of_noComp
#print axioms LeanPdf.Repair.withObjStm_length_le
#print axioms LeanPdf.Repair.repair_encrypted
-- Phase 12, task 12.7g: fuel independent of free entries
#print axioms LeanPdf.Core.Xref.Length.lengthHop_calls_le
#print axioms LeanPdf.Core.Xref.Length.lengthHop_aux
#print axioms LeanPdf.Core.Xref.Length.lengthHop_fuel
#print axioms LeanPdf.Spec.RepairAgreeComp.resolve_fuel
#print axioms LeanPdf.Spec.RepairAgreeComp.getObject_strip_cnt
-- Phase 12, task 12.3b: photo pool, outputs, one decode budget per request
#print axioms LeanPdf.Shell.App.Budget.plan_fits
#print axioms LeanPdf.Shell.App.Budget.Pool.makeRoom_fits
#print axioms LeanPdf.Shell.App.Budget.Pool.makeRoom_released
#print axioms LeanPdf.Shell.App.Budget.Pool.release_ceiling
#print axioms LeanPdf.Shell.App.Budget.Pool.makeRoom_ceiling
#print axioms LeanPdf.Shell.App.Budget.Pool.admitPhoto_iff
#print axioms LeanPdf.Shell.App.Budget.Pool.admitPhoto_evicts
#print axioms LeanPdf.Shell.App.Budget.two_pages_fit_photos
#print axioms LeanPdf.Shell.App.Budget.thumbs_fit_reserve
#print axioms LeanPdf.Shell.Worker.Serve.answerDocB_init
#print axioms LeanPdf.Shell.Worker.Serve.pageTextB_init
#print axioms LeanPdf.Shell.Worker.Serve.pageIndexB_init
#print axioms LeanPdf.Shell.Effect.no_camera
#print axioms LeanPdf.Shell.Effect.no_microphone
#print axioms LeanPdf.Shell.Effect.no_network
#print axioms LeanPdf.Shell.Effect.no_camera_trace
#print axioms LeanPdf.Shell.Effect.no_microphone_trace
#print axioms LeanPdf.Shell.Effect.no_network_trace
#print axioms LeanPdf.Shell.Effect.fs_ops_user_justified
#print axioms LeanPdf.Shell.Effect.cliGrant_named
#print axioms LeanPdf.Shell.Effect.mem_envOutputs
#print axioms LeanPdf.Shell.Effect.fs_ops_covered
#print axioms LeanPdf.Shell.App.Links.openable_web
#print axioms LeanPdf.Shell.Effect.confirmedUri_eq
#print axioms LeanPdf.Shell.Effect.uris_count
#print axioms LeanPdf.Shell.Effect.openUri_confirmed
#print axioms LeanPdf.Shell.Effect.web_address_confirmed
#print axioms LeanPdf.Shell.Effect.browser_ops_covered
#print axioms LeanPdf.Shell.Effect.tclStream_safe
#print axioms LeanPdf.Shell.Effect.tcl_words_checked
#print axioms LeanPdf.Shell.Effect.filesTouched_eq_fsOps
#print axioms LeanPdf.Shell.Effect.refusals_eq
#print axioms LeanPdf.Shell.Effect.passive_transparent
#print axioms LeanPdf.Shell.Effect.reach_inv
#print axioms LeanPdf.Shell.Effect.simulate_reach
#print axioms LeanPdf.Shell.Effect.App.reach_allOps
#print axioms LeanPdf.Shell.Effect.App.reach_caps
#print axioms LeanPdf.Shell.Worker.Serve.serveLoop_allOps
#print axioms LeanPdf.Shell.Worker.Serve.worker_ops_stdio_only
#print axioms LeanPdf.Shell.Worker.Startup.worker_program_ops
#print axioms LeanPdf.Shell.Effect.filesTouched_log_unchanged
#print axioms LeanPdf.Shell.App.Menu.panelRows_length
#print axioms LeanPdf.Shell.App.Menu.panelRows_getElem
#print axioms LeanPdf.Shell.App.Menu.panel_eq_fsOps

-- Task 19.5: one page's content streams within one operation's budget (SRC/LEAN/PROOFS/LeanPdfProof/Spec/Budget.lean)
#print axioms LeanPdf.Spec.Budget.page_contents_within_budget

-- Phase 16 (notes UX, deep zoom): moved notes, editor modes, tiles, region render, worker region requests
#print axioms LeanPdf.Shell.App.Marks.Mark.moveIcon_keeps
#print axioms LeanPdf.Shell.App.Marks.Mark.moveIcon_not_note
#print axioms LeanPdf.Shell.App.Marks.Store.moveNote_ids
#print axioms LeanPdf.Shell.App.Marks.Store.moveNote_not_note
#print axioms LeanPdf.Shell.App.Marks.Store.moveNote_noteOn
#print axioms LeanPdf.Shell.App.Budget.photoBytes_le_tile
#print axioms LeanPdf.Shell.App.Budget.tiles_photoBytes_le
#print axioms LeanPdf.Shell.App.Budget.tiles_fit_photos
#print axioms LeanPdf.Shell.App.View.capZoom_snd
#print axioms LeanPdf.Shell.App.View.backdropZoom_untiled
#print axioms LeanPdf.Shell.App.View.lt_ceilDiv
#print axioms LeanPdf.Shell.App.View.ceilDiv_mono
#print axioms LeanPdf.Shell.App.View.ceilDiv_le_div_add
#print axioms LeanPdf.Shell.App.View.ceilDiv_zero
#print axioms LeanPdf.Shell.App.View.tileSpan_pos
#print axioms LeanPdf.Shell.App.View.tileSpan_le
#print axioms LeanPdf.Shell.App.View.tileSpan_width
#print axioms LeanPdf.Shell.App.View.tileSpan_mem
#print axioms LeanPdf.Shell.App.View.mem_rectKeys
#print axioms LeanPdf.Shell.App.View.rectKeys_nodup
#print axioms LeanPdf.Shell.App.View.length_rectKeys
#print axioms LeanPdf.Shell.App.View.mem_tilesFor
#print axioms LeanPdf.Shell.App.View.tilesFor_inside
#print axioms LeanPdf.Shell.App.View.tilesFor_key
#print axioms LeanPdf.Shell.App.View.tilesFor_covers
#print axioms LeanPdf.Shell.App.View.tilesFor_nodup
#print axioms LeanPdf.Shell.App.View.tilesFor_disjoint
#print axioms LeanPdf.Shell.App.View.tilesFor_length_le
#print axioms LeanPdf.Shell.App.View.tilesFor_fit_photos
#print axioms LeanPdf.Shell.App.Note.Mode.ofCode_code
#print axioms LeanPdf.Shell.App.Note.Event.ofCode_code
#print axioms LeanPdf.Shell.App.Note.Effect.ofCode_code
#print axioms LeanPdf.Shell.App.Note.step_closed
#print axioms LeanPdf.Shell.App.Note.step_saveButton
#print axioms LeanPdf.Shell.App.Note.step_cancelButton
#print axioms LeanPdf.Shell.App.Note.step_editButton
#print axioms LeanPdf.Shell.App.Note.step_target
#print axioms LeanPdf.Shell.App.Note.step_edit_escape_kept
#print axioms LeanPdf.Shell.App.Note.step_edit_cancel_new
#print axioms LeanPdf.Shell.App.Note.step_view_no_save
#print axioms LeanPdf.Shell.App.Note.step_clickAway_closed
#print axioms LeanPdf.Shell.App.Note.step_closeButton_closed
#print axioms LeanPdf.Shell.App.Note.step_deleteButton_closed
#print axioms LeanPdf.Shell.App.Note.step_open_note
#print axioms LeanPdf.Core.Raster.Region.pageSize_eq_min
#print axioms LeanPdf.Core.Raster.Region.pageSize_le_full
#print axioms LeanPdf.Core.Raster.Region.regionMatrix_apply
#print axioms LeanPdf.Core.Raster.Region.regionMatrix_zero
#print axioms LeanPdf.Core.Raster.Region.renderDocPage_eq_prepare
#print axioms LeanPdf.Core.Raster.Region.renderWindow_size
#print axioms LeanPdf.Core.Raster.Region.renderWindow_origin
#print axioms LeanPdf.Core.Raster.Region.renderRegion_eq
#print axioms LeanPdf.Core.Raster.Region.renderRegion_ok
#print axioms LeanPdf.Core.Raster.Region.renderRegion_size
#print axioms LeanPdf.Core.Raster.Region.renderRegion_pixels
#print axioms LeanPdf.Core.Raster.Region.renderRegion_inside
#print axioms LeanPdf.Shell.Worker.Protocol.region_le_responseCap
#print axioms LeanPdf.Shell.Worker.Protocol.Request.region?_pixels
#print axioms LeanPdf.Shell.Worker.Protocol.renderRegion_roundtrip
#print axioms LeanPdf.Shell.Worker.Serve.maxRegionPixels_eq
#print axioms LeanPdf.Shell.Worker.Serve.cacheOk_init
#print axioms LeanPdf.Shell.Worker.Serve.answerRegion_cache
#print axioms LeanPdf.Shell.Worker.Serve.answerRegion_keeps
#print axioms LeanPdf.Shell.Worker.Serve.answer_cacheOk
#print axioms LeanPdf.Shell.Worker.Serve.answer_cache_transparent
#print axioms LeanPdf.Shell.Worker.Serve.answer_region_fresh
#print axioms LeanPdf.Shell.Worker.ClientApp.region_fits_pool
#print axioms LeanPdf.Core.Raster.Image.rowLoopAt_size
#print axioms LeanPdf.Core.Raster.Tiling.fillRect_eq
#print axioms LeanPdf.Core.Raster.Tiling.strokeRect_eq
#print axioms LeanPdf.Core.Raster.Tiling.clipRectIn_eq
#print axioms LeanPdf.Core.Raster.Tiling.layerBox_none
#print axioms LeanPdf.Core.Raster.Tiling.layerBox_self
#print axioms LeanPdf.Core.Raster.Glyph.runMasks_page_none
#print axioms LeanPdf.Shell.App.View.takeFit_sum_le
#print axioms LeanPdf.Shell.App.View.takeFit_prefix
#print axioms LeanPdf.Shell.App.View.takeFit_append
#print axioms LeanPdf.Shell.App.View.takeFit_all
#print axioms LeanPdf.Shell.App.View.viewTiles_fit
#print axioms LeanPdf.Shell.App.View.viewTiles_prefix
#print axioms LeanPdf.Shell.App.View.viewTiles_visible
#print axioms LeanPdf.Shell.App.View.viewTiles_mem
#print axioms LeanPdf.Shell.App.View.viewTiles_one_page
