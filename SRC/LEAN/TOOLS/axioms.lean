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
import LeanPdf.Shell.Ffi.Sidebar
import LeanPdf.Shell.FfiView
import LeanPdf.Shell.Views.Objects
import LeanPdf.Shell.Views.Pages
import LeanPdf.Shell.Views.Raster
import LeanPdf.Shell.Views.Text
import LeanPdf.Shell.App.Budget
import LeanPdf.Shell.Worker.Serve
import LeanPdf.Shell.Worker.Protocol
-- Task 13.19 (until `LeanPdf.lean` imports it; harmless afterwards)
import LeanPdfProof.Spec.FixedFast
-- Task 13.34 (until `LeanPdf.lean` imports it; harmless afterwards)
import LeanPdfProof.Spec.ContentTokenize
-- Task 13.42 (until `LeanPdf.lean` imports it; harmless afterwards)
import LeanPdfProof.Spec.WriteCap
import LeanPdf.Shell.Effect
import LeanPdf.Shell.Effect.Live
import LeanPdf.Shell.App.Menu
import LeanPdf.Shell.Worker.Startup
import LeanPdf.Shell.App.Note
import LeanPdf.Shell.Worker.ClientApp
import LeanPdf.Shell.App.Save
import LeanPdf.Shell.App.Xfdf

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
-- task 13.37: the budgeted cache is an ordered map of indexed decodes (ObjStm.lean)
#print axioms LeanPdf.Core.Xref.ObjStm.Cache.find?_empty
#print axioms LeanPdf.Core.Xref.ObjStm.Cache.find?_insert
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
-- Task 13.39: linear CMap parsing, range and codespace indexes equal to the list definitions
#print axioms LeanPdf.Core.Font.CMap.parseTokens_eq
#print axioms LeanPdf.Core.Font.CMap.parse_indexed
#print axioms LeanPdf.Core.Font.CMap.foldl_acc
#print axioms LeanPdf.Core.Font.CMap.STree.build_query
#print axioms LeanPdf.Core.Font.CMap.lookup_isSome_iff
#print axioms LeanPdf.Core.Font.CMap.cell_covers
#print axioms LeanPdf.Core.Font.CMap.RangeIndex.find_build
#print axioms LeanPdf.Core.Font.CMap.CsIndex.has_build
#print axioms LeanPdf.Core.Font.CMap.CodeRange.matchesF_eq
#print axioms LeanPdf.Core.Font.CMap.CMap.lookup_eq_list
#print axioms LeanPdf.Core.Font.CMap.CMap.codeLen_eq_list
#print axioms LeanPdf.Core.Font.CMap.CMap.codes_eq_list
#print axioms LeanPdf.Core.Font.CMap.CMap.decode_eq_list
#print axioms LeanPdf.Core.Font.CMap.parse_lookup
#print axioms LeanPdf.Core.Font.CMap.parse_codeLen
#print axioms LeanPdf.Core.Font.CMap.parse_decode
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
#print axioms LeanPdf.Core.Raster.Clip.clipEq_eq
#print axioms LeanPdf.Core.Raster.Clip.ClipCache.insert_length_le
#print axioms LeanPdf.Core.Raster.Clip.clipMaskC_steps_le
#print axioms LeanPdf.Core.Raster.Clip.renderItemsCounted_steps_le
#print axioms LeanPdf.Core.Raster.Clip.clipMaskC_steps_le_room
#print axioms LeanPdf.Core.Raster.Clip.clipMaskC_empty_of_over
#print axioms LeanPdf.Core.Raster.Clip.clipMaskC_room_eq
#print axioms LeanPdf.Core.Raster.Clip.clipMaskK_steps_le
#print axioms LeanPdf.Core.Raster.Clip.clipMaskK_steps_le_room
#print axioms LeanPdf.Core.Raster.Clip.clipMaskK_empty_of_over
#print axioms LeanPdf.Core.Raster.Clip.clipMaskK_room_eq
#print axioms LeanPdf.Core.Raster.Clip.renderItem_steps_le_room
#print axioms LeanPdf.Core.Raster.Clip.renderItemsCountedAt_steps_le_limit
#print axioms LeanPdf.Core.Raster.Clip.renderItemsCountedAt_eq_of_le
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
#print axioms LeanPdf.Core.Raster.Glyph.renderPageR_size
#print axioms LeanPdf.Core.Raster.Glyph.renderDocPagePartial_size
#print axioms LeanPdf.Core.Raster.Glyph.renderDocPage_size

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
#print axioms LeanPdf.Core.Raster.Image.renderImage_steps_le_room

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
#print axioms LeanPdf.Api.renderPagePartial_size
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
-- Phase 29, task 29.18: the early stop changes nothing; at most four sequential scans
#print axioms LeanPdf.Spec.DctScan.decodeScan_eq_full
#print axioms LeanPdf.Spec.DctScan.decodePlanes_scans
-- Phase 29, task 29.18a: tables built at first use, idle scans and blocks passed over, the bound on visits
#print axioms LeanPdf.Spec.DctTables.buildHuff_eq
#print axioms LeanPdf.Spec.DctTables.parseDHT_eq_full
#print axioms LeanPdf.Spec.DctProg.progScan_eq_full
#print axioms LeanPdf.Spec.DctOutput.idctAll_eq_full
#print axioms LeanPdf.Spec.DctOutput.smoothComp_eq_full
#print axioms LeanPdf.Spec.DctScan.decodePlanes_visits
-- Phase 29, task 29.19: JPEG 2000 under its work limits is the pinned decoder's; what is charged
#print axioms LeanPdf.Spec.JpxWork.native_eq
#print axioms LeanPdf.Spec.JpxWork.component_spends
#print axioms LeanPdf.Spec.JpxWork.geometryLimits_work
#print axioms LeanPdf.Spec.JpxWork.geometryLimits_ordinary
-- Phase 29, task 29.20: JBIG2 under one allowance is the pinned decoder's; what is charged
#print axioms LeanPdf.Spec.Jbig2Work.decodeStructure_eq
#print axioms LeanPdf.Spec.Jbig2Work.walk_cost
#print axioms LeanPdf.Spec.Jbig2Work.cost_ge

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
-- Phase 13, task 13.44: new object numbers above every defined or referenced number
#print axioms LeanPdf.Core.Write.Incremental.lt_bodyRefMax
#print axioms LeanPdf.Core.Write.Incremental.size_le_firstNew
#print axioms LeanPdf.Core.Write.Incremental.trailer_lt_firstNew
#print axioms LeanPdf.Spec.Write.firstNew_entries
#print axioms LeanPdf.Spec.Write.firstNew_container
#print axioms LeanPdf.Spec.Write.firstNew_getObject
#print axioms LeanPdf.Spec.Write.not_refOrDef
#print axioms LeanPdf.Spec.Write.writeUpdate_fresh
#print axioms LeanPdf.Spec.Write.writeAnnots_fresh
#print axioms LeanPdf.Spec.Write.planUpdate_ok
#print axioms LeanPdf.Spec.Write.plan_ok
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
-- Task 13.31: indexed font/source tables, Annot font table, cached name-tree lookups.
#print axioms LeanPdf.Core.Text.loadTable_eq
#print axioms LeanPdf.Core.Text.FontTable.get_eq
#print axioms LeanPdf.Core.Text.KeyTable.find?_eq
#print axioms LeanPdf.Core.Annot.loadAnnotFonts_eq
#print axioms LeanPdf.Core.Raster.Glyph.loadSources_eq
#print axioms LeanPdf.Core.Doc.Nav.popFreshV_eq
#print axioms LeanPdf.Core.Doc.Nav.treeLookupC_eq
#print axioms LeanPdf.Core.Doc.Nav.targetOfC_eq
#print axioms LeanPdf.Core.Doc.Nav.pageLinks_eq
-- Task 29.30: the inspector's `pages` view counts links without resolving their destinations.
#print axioms LeanPdf.Core.Doc.Nav.isLinkAnnot_eq
#print axioms LeanPdf.Core.Doc.Nav.pageLinkCount_eq
#print axioms LeanPdf.Shell.Views.Pages.rows_eq_spec
-- Task 29.31: the root of the destinations tree and the pages by number are kept in the cache; the
-- `text` and `raster` views share one call window between the pages.
#print axioms LeanPdf.Core.Doc.Nav.DestsCache.lookup_fst
#print axioms LeanPdf.Core.Doc.Nav.pageIdx_get
#print axioms LeanPdf.Core.Doc.Nav.DestsCache.pageIndex_eq
#print axioms LeanPdf.Core.Doc.Nav.explicitDestC_eq
#print axioms LeanPdf.Core.Doc.Nav.namedTargetC_eq
#print axioms LeanPdf.Core.Doc.Nav.namedValueC_eq
#print axioms LeanPdf.Core.Doc.Nav.resolveDestC_eq
#print axioms LeanPdf.Shell.Views.Text.extractAll_eq
#print axioms LeanPdf.Shell.Views.Raster.renderDoc_withWindow
-- Task 13.29: content tokenizer resumes after the depth limit.
#print axioms LeanPdf.Core.Content.Ops.runK_ops_le
#print axioms LeanPdf.Core.Content.Ops.runK_ops_le_max
-- Task 13.33: remaining per-call lookups (resource categories given by reference, name-tree
-- caches in the API and the viewer, page-label index).
#print axioms LeanPdf.Core.Content.Run.resEntryF_eq
#print axioms LeanPdf.Core.Content.Run.dictOf_pure
#print axioms LeanPdf.Core.Content.CatCache.build_valid
#print axioms LeanPdf.Core.Content.CatCache.empty_valid
#print axioms LeanPdf.Core.Content.Frame.mkC_valid
#print axioms LeanPdf.Core.Content.Run.FormCache.source_pureFetch
#print axioms LeanPdf.Api.docSource_pureFetch
#print axioms LeanPdf.Core.Doc.Nav.outlineLoopC_eq
#print axioms LeanPdf.Core.Doc.Nav.outline_target
#print axioms LeanPdf.Core.Doc.Nav.filterMapSt_eq
#print axioms LeanPdf.Core.Doc.Nav.rangeFor_zero
#print axioms LeanPdf.Core.Doc.Nav.rangeFor_succ
#print axioms LeanPdf.Core.Doc.Nav.startsArr_get
#print axioms LeanPdf.Core.Doc.Nav.sweep_spec
#print axioms LeanPdf.Core.Doc.Nav.LabelIdx.label_eq
#print axioms LeanPdf.Core.Doc.Nav.pageLabels_eq
#print axioms LeanPdf.Api.Document.pageLabel_eq
#print axioms LeanPdf.Api.outline_eq
#print axioms LeanPdf.Api.annotOfC_eq
#print axioms LeanPdf.Api.pageAnnotations_eq

-- Task 13.19: 64-bit fixed-point paths equal the exact definitions (`@[csimp]`).
#print axioms LeanPdf.Core.Content.fdivW_toInt
#print axioms LeanPdf.Core.Content.rd2W_toInt
#print axioms LeanPdf.Core.Content.rd2W_toInt0
#print axioms LeanPdf.Core.Content.Fixed.clamp_eq_clampW
#print axioms LeanPdf.Core.Content.Fixed.pow10I_eq
#print axioms LeanPdf.Core.Content.Fixed.ofDecimal_eq_ofDecimalW
#print axioms LeanPdf.Core.Content.Fixed.ofW_eq
#print axioms LeanPdf.Core.Content.Fixed.ofW_rd2W
#print axioms LeanPdf.Core.Content.Fixed.mul_eq_mulW
#print axioms LeanPdf.Core.Content.Fixed.rdivW_toInt
#print axioms LeanPdf.Core.Content.Fixed.div_eq_divW
#print axioms LeanPdf.Core.Content.Matrix.apply_eq_applyW
#print axioms LeanPdf.Core.Content.Matrix.mul_eq_mulW
#print axioms LeanPdf.Core.Raster.Fill.gcdW_eq
#print axioms LeanPdf.Core.Raster.Fill.lcmW_eq
#print axioms LeanPdf.Core.Raster.Fill.ofAff?_eq_ofAffW?
#print axioms LeanPdf.Core.Raster.Fill.roundDivW_toInt
#print axioms LeanPdf.Core.Raster.Fill.bezNumW_ofInt
#print axioms LeanPdf.Core.Raster.Fill.bezNum_bound
#print axioms LeanPdf.Core.Raster.Fill.toSub_eq_toSubW
#print axioms LeanPdf.Core.Raster.Fill.bezCoordW_eq
#print axioms LeanPdf.Core.Raster.Fill.bezAt_eq_bezAtW
#print axioms LeanPdf.Core.Raster.Fill.cubicLoopFDW_eq
#print axioms LeanPdf.Core.Raster.Fill.cubicFD_eq_cubicFDW
#print axioms LeanPdf.Spec.FixedFast.compiled_eq_exact
#print axioms LeanPdf.Spec.FixedFast.mul_fast
#print axioms LeanPdf.Spec.FixedFast.apply_fast
#print axioms LeanPdf.Spec.FixedFast.toSub_fast
#print axioms LeanPdf.Spec.FixedFast.bezAt_fast
#print axioms LeanPdf.Spec.FixedFast.apply_guard_of_small
-- Task 13.20: 64-bit rationals in `Geom.Aff.mul` (`@[csimp]`), rounded division by a product in `Stroke.mkSegW`.
#print axioms LeanPdf.Core.Raster.Geom.gcdQ_eq
#print axioms LeanPdf.Core.Raster.Geom.ratQ_eq
#print axioms LeanPdf.Core.Raster.Geom.sratQ_eq
#print axioms LeanPdf.Core.Raster.Geom.absQ64_toNat
#print axioms LeanPdf.Core.Raster.Geom.sratQ_abs
#print axioms LeanPdf.Core.Raster.Geom.small31_num
#print axioms LeanPdf.Core.Raster.Geom.small31_den
#print axioms LeanPdf.Core.Raster.Geom.qmulW_eq
#print axioms LeanPdf.Core.Raster.Geom.qaddW_eq
#print axioms LeanPdf.Core.Raster.Geom.Aff.mul_eq_mulW
#print axioms LeanPdf.Core.Raster.Stroke.rdivFin2_eq
#print axioms LeanPdf.Core.Raster.Stroke.shLoop2_eq
#print axioms LeanPdf.Core.Raster.Stroke.rdiv36f_eq
#print axioms LeanPdf.Spec.FixedFast.aff_compiled_eq_exact
#print axioms LeanPdf.Spec.FixedFast.qmulW_fast
#print axioms LeanPdf.Spec.FixedFast.qaddW_fast
#print axioms LeanPdf.Spec.FixedFast.rdiv36f_exact

-- Task 13.36: radix fallback of the crossing sort; fills within the render work allowance.
#print axioms LeanPdf.Core.Raster.Fill.radixAct_size
#print axioms LeanPdf.Core.Raster.Fill.fastSteps_le
#print axioms LeanPdf.Core.Raster.Fill.fillRowsR_spec
#print axioms LeanPdf.Core.Raster.Fill.fillRowsR_eq
#print axioms LeanPdf.Core.Raster.Fill.fillEdgesCountedR_rect
#print axioms LeanPdf.Core.Raster.Fill.fillEdgesCountedR_size
#print axioms LeanPdf.Core.Raster.Fill.fillEdgesCountedR_steps_le
#print axioms LeanPdf.Core.Raster.Fill.fillEdgesCountedR_eq
#print axioms LeanPdf.Core.Raster.Clip.fillCountedR_rect
#print axioms LeanPdf.Core.Raster.Clip.fillCountedR_steps_le
#print axioms LeanPdf.Core.Raster.Clip.fillCountedR_w_le
#print axioms LeanPdf.Core.Raster.Clip.fillCountedR_h_le
#print axioms LeanPdf.Core.Raster.Clip.fillCountedR_eq
#print axioms LeanPdf.Core.Raster.Clip.level_cost_leR
#print axioms LeanPdf.Core.Raster.Clip.fillCountedR_eq_of_pathCost
-- Phase 13, task 13.46: stroke outline fill charged to the render work allowance (SRC/LEAN/CODE/LeanPdf/Core/Raster/Clip.lean)
#print axioms LeanPdf.Core.Raster.Clip.defaultStroke_size_le
#print axioms LeanPdf.Core.Raster.Clip.strokeFill_steps_le
#print axioms LeanPdf.Core.Raster.Clip.strokeFill_room_eq
#print axioms LeanPdf.Core.Raster.Clip.strokeFill_default_eq
#print axioms LeanPdf.Core.Raster.Clip.strokeMask_steps_le
#print axioms LeanPdf.Core.Raster.Clip.strokeMask_room_eq
-- Phase 13, task 13.51: glyph-run strokes charged to the render work allowance (SRC/LEAN/CODE/LeanPdf/Core/Raster/Clip.lean, SRC/LEAN/CODE/LeanPdf/Core/Raster/Glyph.lean)
#print axioms LeanPdf.Core.Raster.Clip.strokeFillN_steps_le
#print axioms LeanPdf.Core.Raster.Clip.strokeFillN_room_eq
#print axioms LeanPdf.Core.Raster.Clip.strokeFillN_eq_fillEdges
#print axioms LeanPdf.Core.Raster.Glyph.runStrokeEdges_size_le
#print axioms LeanPdf.Core.Raster.Glyph.runStrokeCap_le
#print axioms LeanPdf.Core.Raster.Glyph.runStroke_steps_le
#print axioms LeanPdf.Core.Raster.Glyph.runStroke_room_eq
#print axioms LeanPdf.Core.Raster.Glyph.runStroke_eq
#print axioms LeanPdf.Core.Raster.Clip.renderItem_steps_le
-- Phase 13, task 13.54: stroke outlines built against the render work allowance (SRC/LEAN/CODE/LeanPdf/Core/Raster/Stroke.lean, Clip.lean, Glyph.lean)
#print axioms LeanPdf.Core.Raster.Stroke.Budget.step_ok
#print axioms LeanPdf.Core.Raster.Stroke.solidStep_size
#print axioms LeanPdf.Core.Raster.Stroke.solidEnd_size
#print axioms LeanPdf.Core.Raster.Stroke.solidSub_eq_end
#print axioms LeanPdf.Core.Raster.Stroke.solidFoldC_eq
#print axioms LeanPdf.Core.Raster.Stroke.solidFoldC_ok
#print axioms LeanPdf.Core.Raster.Stroke.solidSubC_eq
#print axioms LeanPdf.Core.Raster.Stroke.solidSubC_ok
#print axioms LeanPdf.Core.Raster.Stroke.dashLoopC_eq
#print axioms LeanPdf.Core.Raster.Stroke.dashLoopC_ok
#print axioms LeanPdf.Core.Raster.Stroke.strokeSubC_eq
#print axioms LeanPdf.Core.Raster.Stroke.strokeSubC_ok
#print axioms LeanPdf.Core.Raster.Stroke.strokeSubsC_eq
#print axioms LeanPdf.Core.Raster.Stroke.strokeSubsC_ok
#print axioms LeanPdf.Core.Raster.Stroke.strokeSubsC_append
#print axioms LeanPdf.Core.Raster.Stroke.pSeg_done
#print axioms LeanPdf.Core.Raster.Stroke.foldl_pSeg_done
#print axioms LeanPdf.Core.Raster.Stroke.streamC_eq
#print axioms LeanPdf.Core.Raster.Stroke.streamC_subpaths
#print axioms LeanPdf.Core.Raster.Stroke.strokeDPathC_eq
#print axioms LeanPdf.Core.Raster.Stroke.strokeDPathC_ok
#print axioms LeanPdf.Core.Raster.Stroke.strokeDPathC_held_le
#print axioms LeanPdf.Core.Raster.Stroke.strokeDPathC_held_le'
#print axioms LeanPdf.Core.Raster.Stroke.samples_pos
#print axioms LeanPdf.Core.Raster.Stroke.strokeDPathR_some
#print axioms LeanPdf.Core.Raster.Stroke.strokeEdgesR_some
#print axioms LeanPdf.Core.Raster.Clip.strokeFillR_steps_le
#print axioms LeanPdf.Core.Raster.Clip.strokeFillR_eq_of_le
#print axioms LeanPdf.Core.Raster.Glyph.runStrokeEdgesR_some


-- Task 13.47: literal-end table (SRC/LEAN/CODE/LeanPdf/Core/Lex.lean) and the lexer callers that resume
-- after an error (CMap.tokenize, the object parser with the table, inline image dictionaries)
#print axioms LeanPdf.Core.Lex.litStr_map_snd
#print axioms LeanPdf.Core.Lex.litEnd_add
#print axioms LeanPdf.Core.Lex.litEntry_eq
#print axioms LeanPdf.Core.Lex.litBuild_inv
#print axioms LeanPdf.Core.Lex.LitTable.look_eq
#print axioms LeanPdf.Core.Lex.nextT_eq
#print axioms LeanPdf.Core.Lex.nextA_eq
#print axioms LeanPdf.Core.Font.CMap.tokenizeAuxT_eq
#print axioms LeanPdf.Core.Font.CMap.tokenize_eq_aux
#print axioms LeanPdf.Core.ObjParse.parseIntTailT_eq
#print axioms LeanPdf.Core.ObjParse.parseObjTokT_eq
#print axioms LeanPdf.Core.ObjParse.parseArrayT_eq
#print axioms LeanPdf.Core.ObjParse.parseDictT_eq
-- Task 13.52: packed literal-end table, `nextU`, `tokenAtT`, malformed-number runs (`badEnd`),
-- the CMap tokenizer's jump, the indirect-object parse with the table, the `objects` view scan
#print axioms LeanPdf.Core.Lex.rd32_wr32_eq
#print axioms LeanPdf.Core.Lex.rd32_wr32_lt
#print axioms LeanPdf.Core.Lex.nextU_eq
#print axioms LeanPdf.Core.Lex.tokenAtT_eq
#print axioms LeanPdf.Core.Lex.parseNumber_none
#print axioms LeanPdf.Core.Lex.classifyRun_of_headOk
#print axioms LeanPdf.Core.Lex.readRun_eq
#print axioms LeanPdf.Core.Lex.next_of_regular
#print axioms LeanPdf.Core.Lex.badLoop_bad
#print axioms LeanPdf.Core.Lex.badEnd_bad
#print axioms LeanPdf.Core.Lex.next_ge
#print axioms LeanPdf.Core.Font.CMap.tokenizeAux_skip
#print axioms LeanPdf.Core.ObjParse.parseObjT_eq
#print axioms LeanPdf.Core.ObjParse.parseObjectT_eq
#print axioms LeanPdf.Core.ObjParse.expectKeywordT_eq
#print axioms LeanPdf.Core.ObjParse.parseStreamBodyWithT_eq
#print axioms LeanPdf.Core.ObjParse.parseIndirectBodyWithT_eq
#print axioms LeanPdf.Core.ObjParse.parseHeaderT_eq
#print axioms LeanPdf.Core.ObjParse.parseIndirectT_eq
#print axioms LeanPdf.Shell.Views.Objects.scanRef_skip
#print axioms LeanPdf.Shell.Views.Objects.scan_eq
#print axioms LeanPdf.Core.Content.Ops.inlineDictT_eq
#print axioms LeanPdf.Core.Content.Ops.inlineImageT_eq
#print axioms LeanPdf.Core.Content.Ops.stepTokT_eq
#print axioms LeanPdf.Core.Content.Ops.stepKT_eq
#print axioms LeanPdf.Core.Content.Ops.runKT_eq
#print axioms LeanPdf.Core.Content.Ops.run_eq_runK
-- Phase 13, task 13.43: the bounded object-stream container cache (SRC/LEAN/CODE/LeanPdf/Core/Doc.lean)
#print axioms LeanPdf.Core.Doc.slotCost_admitSlot_le
#print axioms LeanPdf.Core.Doc.slotDec_admitSlot
#print axioms LeanPdf.Core.Doc.objStmTable_held_le
#print axioms LeanPdf.Core.Doc.objStmTable_get
#print axioms LeanPdf.Core.Doc.Doc.objs_held_le
#print axioms LeanPdf.Core.Doc.Doc.getObjectC_eq
#print axioms LeanPdf.Core.Doc.Doc.resolveC_eq


-- Task 13.48: duplicate CMap codes, the last bfchar entry in file order wins
#print axioms LeanPdf.Core.Font.CMap.keyOf_inj
#print axioms LeanPdf.Core.Font.CMap.binSearch_some
#print axioms LeanPdf.Core.Font.CMap.binSearch_isSome
#print axioms LeanPdf.Core.Font.CMap.mem_buildTable
#print axioms LeanPdf.Core.Font.CMap.buildTable_sorted
#print axioms LeanPdf.Core.Font.CMap.binSearch_buildTable
#print axioms LeanPdf.Core.Font.CMap.CMap.lookupList_eq_spec
#print axioms LeanPdf.Core.Font.CMap.CMap.lookup_eq_spec
#print axioms LeanPdf.Core.Font.CMap.parse_lookup_spec


-- Task 13.34: the resumable content tokenizer is the reference tokenizer
#print axioms LeanPdf.Core.Content.Ops.go_sim
#print axioms LeanPdf.Core.Content.Ops.operand_sim
#print axioms LeanPdf.Core.Content.Ops.stepK_sim
#print axioms LeanPdf.Core.Content.Ops.runK_eq_runRef
#print axioms LeanPdf.Core.Content.Ops.run_eq_runRef
#print axioms LeanPdf.Core.Content.Ops.tokenize_eq_tokenizeRef
-- Task 13.56: every compiled caller of `next`/`tokenAt` runs the allocation-free `nextU`/`tokenAtU` (`@[csimp]`)
#print axioms LeanPdf.Core.Lex.tokenAtU_eq
#print axioms LeanPdf.Core.Lex.tokenAt_eq_tokenAtU
#print axioms LeanPdf.Core.Lex.next_eq_nextU
-- Task 13.56: solid strokes streamed chord by chord (`@[csimp]` strokeDPathC = strokeDPathS)
#print axioms LeanPdf.Core.Raster.Stroke.mkSegs_eq_segAcc
#print axioms LeanPdf.Core.Raster.Stroke.segAcc_push
#print axioms LeanPdf.Core.Raster.Stroke.solidFoldC_append
#print axioms LeanPdf.Core.Raster.Stroke.solidFoldC_single
#print axioms LeanPdf.Core.Raster.Stroke.solidFoldC_snd
#print axioms LeanPdf.Core.Raster.Stroke.SolidS.push_ofPts
#print axioms LeanPdf.Core.Raster.Stroke.SolidS.cubic_ofPts
#print axioms LeanPdf.Core.Raster.Stroke.degenSub_eq_degenAt
#print axioms LeanPdf.Core.Raster.Stroke.SolidS.finish_ofPts
#print axioms LeanPdf.Core.Raster.Stroke.strokeSubsC_single
#print axioms LeanPdf.Core.Raster.Stroke.streamS_eq
#print axioms LeanPdf.Core.Raster.Stroke.strokeDPathS_eq
#print axioms LeanPdf.Core.Raster.Stroke.strokeDPathC_eq_strokeDPathS
-- Task 13.53: the call window of over-share object-stream containers (SRC/LEAN/CODE/LeanPdf/Core/Doc.lean,
-- SRC/LEAN/CODE/LeanPdf/Core/Doc/Nav.lean, SRC/LEAN/CODE/LeanPdf/Api.lean)
#print axioms LeanPdf.Core.Doc.windowTable_held_le
#print axioms LeanPdf.Core.Doc.windowTable_get
#print axioms LeanPdf.Core.Doc.ObjStmWin.over_held_le
#print axioms LeanPdf.Core.Doc.ObjStmWin.dec_eq
#print axioms LeanPdf.Core.Doc.ObjStmIdx.winDec_eq
#print axioms LeanPdf.Core.Doc.ObjStmIdx.withWindow_eq
#print axioms LeanPdf.Core.Doc.Doc.withWindow_eq
#print axioms LeanPdf.Core.Doc.Doc.withWindow_held_le
#print axioms LeanPdf.Core.Doc.Nav.pageLinksW_withWindow
#print axioms LeanPdf.Core.Doc.Nav.outlineW_withWindow
#print axioms LeanPdf.Core.Doc.Nav.outline_eq_outlineW
#print axioms LeanPdf.Api.Document.withWindow_eq
#print axioms LeanPdf.Core.Write.Incremental.firstNew_eq_W
-- Task 13.35: cached frames for annotation appearances, pattern cells and Type 3 charprocs
-- (SRC/LEAN/CODE/LeanPdf/Core/Annot.lean, SRC/LEAN/CODE/LeanPdf/Core/Raster/Tiling.lean, SRC/LEAN/CODE/LeanPdf/Core/Raster/Type3.lean)
#print axioms LeanPdf.Core.Annot.pageFrame_valid
#print axioms LeanPdf.Core.Raster.Tiling.cellFrame_valid
#print axioms LeanPdf.Core.Raster.Type3.glyphFrame_valid
-- Task 13.42: writer and readers share one annotation cap (rule A16, fuzz finding F5)
#print axioms LeanPdf.Core.Write.Annots.fitsCap_iff
#print axioms LeanPdf.Core.Write.Annots.capProblem_eq
#print axioms LeanPdf.Spec.WriteCap.take_cap
#print axioms LeanPdf.Spec.WriteCap.planned_page_cap
#print axioms LeanPdf.Spec.WriteCap.writeUpdate_capped
#print axioms LeanPdf.Spec.WriteCap.writeMarks_cap
#print axioms LeanPdf.Spec.WriteCap.writeMarks_refused
#print axioms LeanPdf.Spec.WriteCap.writeEdits_cap
#print axioms LeanPdf.Spec.WriteCap.writeEdits_refused
-- Task 13.57: object streams in the viewer paths decoded under their share of a call's decode
-- budget; one call window per page call (SRC/LEAN/CODE/LeanPdf/Core/Doc.lean, SRC/LEAN/CODE/LeanPdf/Core/Doc/Nav.lean,
-- SRC/LEAN/CODE/LeanPdf/Core/Text.lean)
#print axioms LeanPdf.Core.Doc.shareLimits_mul_le
#print axioms LeanPdf.Core.Doc.decodeObjStm_data_le
#print axioms LeanPdf.Core.Doc.containerOf_le
#print axioms LeanPdf.Core.Doc.objStmCost_le_share
#print axioms LeanPdf.Core.Doc.objStmTableS_held_le
#print axioms LeanPdf.Core.Doc.objStmTableS_get
#print axioms LeanPdf.Core.Doc.objStmTableS_size
#print axioms LeanPdf.Core.Doc.windowTableS_held_le
#print axioms LeanPdf.Core.Doc.windowTableS_get
#print axioms LeanPdf.Core.Doc.windowTableS_kept
#print axioms LeanPdf.Core.Doc.ObjStmWin.decS_eq
#print axioms LeanPdf.Core.Doc.ObjStmWin.over_decodes
#print axioms LeanPdf.Core.Doc.ObjStmWin.over_heldS_le
#print axioms LeanPdf.Core.Doc.ObjStmIdx.winDecS_eq
#print axioms LeanPdf.Core.Doc.ObjStmIdx.renew_eq
#print axioms LeanPdf.Core.Doc.Doc.getObjectV_eq
#print axioms LeanPdf.Core.Doc.Doc.resolveV_eq
#print axioms LeanPdf.Core.Doc.Doc.objsS_held_le
#print axioms LeanPdf.Core.Doc.Doc.withWindow_decodes
#print axioms LeanPdf.Core.Doc.Nav.labelTable_eq_W
#print axioms LeanPdf.Core.Text.extractDocPage_eq_W
#print axioms LeanPdf.Decimal.normalizeAux_le
#print axioms LeanPdf.Decimal.normalize_le
#print axioms LeanPdf.Core.Lex.parseNumber_long
#print axioms LeanPdf.Core.Lex.numSt_len
#print axioms LeanPdf.Core.Lex.le_runList_length_of_regularFor
#print axioms LeanPdf.Core.Lex.numStart_facts
#print axioms LeanPdf.Core.Lex.tokenOfF_eq
#print axioms LeanPdf.Core.Lex.tokenOf_eq_tokenOfF
#print axioms LeanPdf.Core.Lex.digit_val_le
#print axioms LeanPdf.Core.Lex.readDigits_lt
#print axioms LeanPdf.Core.Lex.splitSign_length
#print axioms LeanPdf.Core.Lex.applySign_natAbs
#print axioms LeanPdf.Core.Lex.takeWhile_dropWhile_length
#print axioms LeanPdf.Core.Lex.parseNumber_bounds
#print axioms LeanPdf.Core.Lex.classifyRun_bounds
#print axioms LeanPdf.Core.Lex.tokenOf_bounds
#print axioms LeanPdf.Core.Lex.tokenAt_bounds
#print axioms LeanPdf.Core.Lex.next_bounds
#print axioms LeanPdf.Core.Lex.nextT_bounds
#print axioms LeanPdf.Core.Lex.nextA_bounds
#print axioms LeanPdf.Core.Lex.tokenAtT_bounds
#print axioms LeanPdf.Core.Lex.lexAll_bounds
#print axioms LeanPdf.Spec.LexEquiv.lexNumber_bounds
#print axioms LeanPdf.Spec.LexEquiv.spec_next_bounds
#print axioms LeanPdf.Spec.LexEquiv.spec_lexAll_bounds
-- Task 13.58: dashed strokes streamed chord by chord (first pass `lenScan`, walk `streamD`)
#print axioms LeanPdf.Core.Raster.Stroke.dashThrough_eq_N
#print axioms LeanPdf.Core.Raster.Stroke.Budget.step_es
#print axioms LeanPdf.Core.Raster.Stroke.dashLoopC_some
#print axioms LeanPdf.Core.Raster.Stroke.dashOne_end
#print axioms LeanPdf.Core.Raster.Stroke.walkL_stop
#print axioms LeanPdf.Core.Raster.Stroke.walkL_fuel
#print axioms LeanPdf.Core.Raster.Stroke.dashLoopC_walk
#print axioms LeanPdf.Core.Raster.Stroke.foldl_chordD_stop
#print axioms LeanPdf.Core.Raster.Stroke.walkL_chords
#print axioms LeanPdf.Core.Raster.Stroke.foldl_chordD_none
#print axioms LeanPdf.Core.Raster.Stroke.DashS.push_ofPts
#print axioms LeanPdf.Core.Raster.Stroke.DashS.cubic_ofPts
#print axioms LeanPdf.Core.Raster.Stroke.DashS.finish_ofPts
#print axioms LeanPdf.Core.Raster.Stroke.totalLen_push
#print axioms LeanPdf.Core.Raster.Stroke.LenS.push_ofPts
#print axioms LeanPdf.Core.Raster.Stroke.LenS.cubic_ofPts
#print axioms LeanPdf.Core.Raster.Stroke.LenS.est_ofPts
#print axioms LeanPdf.Core.Raster.Stroke.LenS.fuel_ofPts
#print axioms LeanPdf.Core.Raster.Stroke.lenScan_eq
#print axioms LeanPdf.Core.Raster.Stroke.streamD_eq
#print axioms LeanPdf.Core.Raster.Stroke.strokeSubsC_map
-- task 13.63: the repair scan's object-stream decode budget
#print axioms LeanPdf.Repair.r6Container_spec
#print axioms LeanPdf.Repair.r6Dec1_spec
#print axioms LeanPdf.Repair.r6Round1_spec
#print axioms LeanPdf.Repair.r6Round2_spec
#print axioms LeanPdf.Repair.r6Raw_decoded
#print axioms LeanPdf.Repair.r6Charge_le
#print axioms LeanPdf.Core.Open.repairOpen_decodes
-- Task 13.60: the writer's per-page and per-object loops through the cached, windowed fetch;
-- one container decode per container in `firstNew`; the cap check before `firstNew`; linear
-- grouping and repetition checks (SRC/LEAN/CODE/LeanPdf/Core/Write/Incremental.lean, Annots.lean)
#print axioms LeanPdf.Core.Write.Incremental.annotItemsC_eq
#print axioms LeanPdf.Core.Write.Incremental.containerDec_eq
#print axioms LeanPdf.Core.Write.Incremental.CSlot.dec_eq
#print axioms LeanPdf.Core.Write.Incremental.CSlot.fetch_eq
#print axioms LeanPdf.Core.Write.Incremental.scanStep_fst
#print axioms LeanPdf.Core.Write.Incremental.foldl_scanStep
#print axioms LeanPdf.Core.Write.Incremental.foldl_byContainer
#print axioms LeanPdf.Core.Write.Incremental.nodupAux_iff
#print axioms LeanPdf.Core.Write.Incremental.nodupNat_eq
#print axioms LeanPdf.Core.Write.Incremental.planUpdateAt_eq
#print axioms LeanPdf.Core.Write.Incremental.planUpdate_eq
#print axioms LeanPdf.Core.Write.Incremental.writeUpdateAt_eq
#print axioms LeanPdf.Core.Write.Annots.dedupTR_eq
#print axioms LeanPdf.Core.Write.Annots.dedup_eq_dedupFast
#print axioms LeanPdf.Core.Write.Annots.pageOrder_eq_dedup
#print axioms LeanPdf.Core.Write.Annots.pageOrder_eq_pageOrderFast
#print axioms LeanPdf.Core.Write.Annots.foldl_buckets_getD
#print axioms LeanPdf.Core.Write.Annots.buckets_getD
#print axioms LeanPdf.Core.Write.Annots.grouped_eq_groupedFast
-- Tasks 29.8c, 29.11a: the plan of an edit by look-ups, what an edit set does to a page's list
#print axioms LeanPdf.Core.Write.Incremental.ObjSet.has_of
#print axioms LeanPdf.Core.Write.Incremental.without_eq_fast
#print axioms LeanPdf.Core.Write.Incremental.allIn_eq_fast
#print axioms LeanPdf.Core.Write.Incremental.supsOk_eq_fast
#print axioms LeanPdf.Core.Write.Annots.buildEditsAt_shapes
#print axioms LeanPdf.Core.Write.Annots.editCount_pageList
#print axioms LeanPdf.Core.Write.Annots.without_length
#print axioms LeanPdf.Core.Write.Annots.editCount_listed
#print axioms LeanPdf.Core.Write.Annots.capStep_congr
#print axioms LeanPdf.Core.Write.Annots.capProblem_congr
#print axioms LeanPdf.Core.Write.Annots.map_ofMarks_editShape
#print axioms LeanPdf.Core.Write.Annots.buildPages_shape
#print axioms LeanPdf.Core.Write.Annots.buildAt_shape
#print axioms LeanPdf.Core.Write.Annots.buildPages_shapePages
#print axioms LeanPdf.Core.Write.Annots.buildAt_buildShape
#print axioms LeanPdf.Core.Write.Annots.shapeEdits_editShape
#print axioms LeanPdf.Core.Write.Annots.writeMarks_eq
#print axioms LeanPdf.Core.Write.Annots.numbered_length
#print axioms LeanPdf.Core.Write.Annots.supDicts_shape
#print axioms LeanPdf.Core.Write.Annots.allSups_shape
#print axioms LeanPdf.Core.Write.Annots.editPages_shape
#print axioms LeanPdf.Core.Write.Annots.buildEditsAt_shape
#print axioms LeanPdf.Core.Write.Annots.editCapProblem_eq
#print axioms LeanPdf.Core.Write.Annots.writeEdits_eq
#print axioms LeanPdf.Core.Lex.regularFor_eq
#print axioms LeanPdf.Core.Lex.kwStart_facts
#print axioms LeanPdf.Core.Lex.nameRun_le_length
#print axioms LeanPdf.Core.Lex.nameAtLeast_of_nameRun
#print axioms LeanPdf.Core.Lex.parseNumber_num
#print axioms LeanPdf.Core.Lex.classifyRun_len
#print axioms LeanPdf.Core.Lex.tokenOf_len
#print axioms LeanPdf.Core.Lex.next_len
#print axioms LeanPdf.Core.Lex.lexAll_len
#print axioms LeanPdf.Spec.LexEquiv.runList_eq
#print axioms LeanPdf.Spec.LexEquiv.nameAtLeast_eq
#print axioms LeanPdf.Spec.RoundTrip.nameAtLeast_of_decodeName
#print axioms LeanPdf.Core.Write.Annots.foldl_bucketsBy_getD
#print axioms LeanPdf.Core.Write.Annots.bucketsBy_getD
#print axioms LeanPdf.Core.Write.Annots.filter_page_freshPopup
#print axioms LeanPdf.Core.Write.Annots.editPagesB_eq
#print axioms LeanPdf.Core.Write.Annots.allSupsL_lookup
#print axioms LeanPdf.Core.Write.Annots.lookup_filter_num
#print axioms LeanPdf.Core.Write.Annots.lookupB_eq
#print axioms LeanPdf.Core.Write.Annots.buildEditsAt_eq_fast
#print axioms LeanPdf.Core.Doc.ObjStmIdx.overDec_eq
#print axioms LeanPdf.byteListGo_eq
#print axioms LeanPdf.byteList_eq_impl
#print axioms LeanPdf.toByteArray_data_toList
#print axioms LeanPdf.data_toList_push
#print axioms LeanPdf.byteList_toByteArray
#print axioms LeanPdf.toByteArray_byteList
#print axioms LeanPdf.length_byteList
#print axioms LeanPdf.Core.Lex.pushOptB_rev
#print axioms LeanPdf.Core.Lex.litStrB_eq
#print axioms LeanPdf.Core.Lex.hexStrB_eq
#print axioms LeanPdf.Core.Lex.tokenOfS_eq
#print axioms LeanPdf.byteList_drop
#print axioms LeanPdf.byteList_take_succ
#print axioms LeanPdf.Core.Text.onesGo_eq
#print axioms LeanPdf.Core.Text.pairs_append_two
#print axioms LeanPdf.Core.Text.pairs_append_one
#print axioms LeanPdf.Core.Text.twosGo_eq
#print axioms LeanPdf.Core.Text.SplitKind.codesOf_eq_impl
#print axioms LeanPdf.Core.Text.advOnes_eq
#print axioms LeanPdf.Core.Text.advTwos_eq
#print axioms LeanPdf.Core.Text.advanceFn_eq_impl
#print axioms LeanPdf.Core.Print.hexGo_eq
#print axioms LeanPdf.Core.Print.hexTok_eq
#print axioms LeanPdf.Core.Print.tokBytes_eq_fast
#print axioms LeanPdf.Api.pdfDocGo_eq
#print axioms LeanPdf.Api.byteList_drop_two
#print axioms LeanPdf.Api.utf16_pair
#print axioms LeanPdf.Api.utf16_high_bad
#print axioms LeanPdf.Api.utf16_high_end
#print axioms LeanPdf.Api.utf16_unit
#print axioms LeanPdf.Api.utf16Go_eq
#print axioms LeanPdf.Api.byteIs_eq
#print axioms LeanPdf.Api.extract_eq_drop
#print axioms LeanPdf.Api.textStringOf_eq_impl
#print axioms LeanPdf.Core.Font.CMap.CodeRange.matches_take
#print axioms LeanPdf.Core.Font.CMap.CodeRange.matchesF_take
#print axioms LeanPdf.Core.Font.CMap.CsIndex.has_take
#print axioms LeanPdf.Core.Font.CMap.CMap.codeLen_take
#print axioms LeanPdf.Core.Font.CMap.sliceList_eq
#print axioms LeanPdf.Core.Font.CMap.CMap.codes_drop
#print axioms LeanPdf.Core.Font.CMap.CMap.codesGo_eq
#print axioms LeanPdf.Core.Font.CMap.CMap.codesOf_eq_impl
#print axioms LeanPdf.Core.Text.advCMap_eq
#print axioms LeanPdf.Core.Text.viewU_two
#print axioms LeanPdf.Core.Text.viewU_one
#print axioms LeanPdf.Core.Text.viewU_nil
#print axioms LeanPdf.Core.Text.ActSrc.left_step
#print axioms LeanPdf.Core.Text.ActSrc.all_step
#print axioms LeanPdf.Core.Text.ActCur.chars_next?
#print axioms LeanPdf.Core.Text.actualSrc_chars
#print axioms LeanPdf.Core.Text.actGlyphI_spec
#print axioms LeanPdf.Core.Text.actGlyphsI_spec
#print axioms LeanPdf.Core.Text.flushCur_eq
#print axioms LeanPdf.Core.Text.actItemI_spec
#print axioms LeanPdf.Core.Text.actualAuxI_spec
#print axioms LeanPdf.Core.Text.closeAllI_eq
#print axioms LeanPdf.Core.Text.shownAux_eq_impl
#print axioms LeanPdf.Core.Text.shownItems_eq_impl

-- Task 13.c6: slice back-reference copy and block Adler-32 (SRC/LEAN/CODE/LeanPdf/Core/Filter/Flate.lean)
#print axioms LeanPdf.Core.Filter.Flate.getElem_push_lt'
#print axioms LeanPdf.Core.Filter.Flate.getElem_push_eq'
#print axioms LeanPdf.Core.Filter.Flate.copyBack_getElem
#print axioms LeanPdf.Core.Filter.Flate.repeatTo_spec
#print axioms LeanPdf.Core.Filter.Flate.copyBack_eq_fast
#print axioms LeanPdf.Core.Filter.Flate.adlerU_eq
#print axioms LeanPdf.Core.Filter.Flate.toUSize_toNat_le
#print axioms LeanPdf.Core.Filter.Flate.adlerGo_end
#print axioms LeanPdf.Core.Filter.Flate.adlerGo_plain
#print axioms LeanPdf.Core.Filter.Flate.adlerU_block
#print axioms LeanPdf.Core.Filter.Flate.adlerBlocks_eq
#print axioms LeanPdf.Core.Filter.Flate.adler32_eq_fast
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
#print axioms LeanPdf.Shell.Effect.chooser_from_trace
#print axioms LeanPdf.Shell.App.Links.openable_web
#print axioms LeanPdf.Shell.Effect.confirmedUri_eq
#print axioms LeanPdf.Shell.Effect.uris_count
#print axioms LeanPdf.Shell.Effect.openUri_confirmed
#print axioms LeanPdf.Shell.Effect.web_address_confirmed
#print axioms LeanPdf.Shell.Effect.web_address_confirmed_tk
#print axioms LeanPdf.Shell.Effect.browser_ops_covered
#print axioms LeanPdf.Shell.Effect.tclStream_safe
#print axioms LeanPdf.Shell.Effect.tcl_words_checked
#print axioms LeanPdf.Shell.Effect.filesTouched_eq_fsOps
#print axioms LeanPdf.Shell.Effect.refusals_eq
#print axioms LeanPdf.Shell.Effect.passive_transparent
#print axioms LeanPdf.Shell.Effect.Live.mon_init
#print axioms LeanPdf.Shell.Effect.Live.mon_after
#print axioms LeanPdf.Shell.Effect.Live.check_eq
#print axioms LeanPdf.Shell.Effect.Live.mon_foldl
#print axioms LeanPdf.Shell.Effect.reach_inv
#print axioms LeanPdf.Shell.Effect.simulate_reach
#print axioms LeanPdf.Shell.Effect.App.reach_allOps
#print axioms LeanPdf.Shell.Effect.App.reach_caps
#print axioms LeanPdf.Shell.Effect.App.AllOps.mono
#print axioms LeanPdf.Shell.Effect.Policy.check_allow
#print axioms LeanPdf.Shell.Effect.other_toolkit_never_issued
#print axioms LeanPdf.Shell.Effect.tk_no_display_op
#print axioms LeanPdf.Shell.Effect.foldl_displays
#print axioms LeanPdf.Shell.Effect.display_ops_local
#print axioms LeanPdf.Shell.Effect.Live.rule_eq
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
-- Task 29.5: the render work allowance of a region render (SRC/LEAN/PROOFS/LeanPdfProof/Spec/RegionWork.lean)
#print axioms LeanPdf.Spec.RegionWork.renderTx_keeps
#print axioms LeanPdf.Spec.RegionWork.renderItemWith_limit
#print axioms LeanPdf.Spec.RegionWork.renderItems_limit
#print axioms LeanPdf.Spec.RegionWork.renderItems_steps
#print axioms LeanPdf.Spec.RegionWork.windowCfg_allowance_le
#print axioms LeanPdf.Spec.RegionWork.renderRegion_steps
#print axioms LeanPdf.Spec.RegionWork.windowPaths_steps_le
#print axioms LeanPdf.Spec.RegionWork.renderPageR_steps
-- Task 29.21: the image work of a page (SRC/LEAN/PROOFS/LeanPdfProof/Spec/ImageWork.lean)
#print axioms LeanPdf.Spec.ImageWork.pay_ok
#print axioms LeanPdf.Spec.ImageWork.loadImages_work
#print axioms LeanPdf.Spec.ImageWork.loadInlineFrom_work
#print axioms LeanPdf.Spec.ImageWork.ccitt_eq
#print axioms LeanPdf.Spec.ImageWork.foldItems_steps_le
#print axioms LeanPdf.Spec.ImageWork.windowItems_steps_le
#print axioms LeanPdf.Spec.Jbig2Work.decodeStructure_cost
#print axioms LeanPdf.Spec.Jbig2Work.decode_le
#print axioms LeanPdf.Quarantine.JPX.decode_le
#print axioms LeanPdf.Quarantine.CCITT.decode_le
#print axioms LeanPdf.Shell.Worker.Protocol.region_le_responseCap
#print axioms LeanPdf.Shell.Worker.Protocol.Request.region?_pixels
#print axioms LeanPdf.Shell.Worker.Protocol.renderRegion_roundtrip
-- Task 29.6: pages and tiles drawn partly
#print axioms LeanPdf.Shell.Worker.Protocol.image_roundtrip
#print axioms LeanPdf.Shell.Worker.Protocol.image_frame_roundtrip
#print axioms LeanPdf.Shell.Worker.Protocol.encNat_size_le
#print axioms LeanPdf.Shell.Worker.Protocol.region_answer_size
#print axioms LeanPdf.Shell.Worker.Protocol.region_answer_roundtrip
#print axioms LeanPdf.Core.Raster.Region.renderRegion_eq_partial
#print axioms LeanPdf.Core.Raster.Region.renderRegionPartial_ok
#print axioms LeanPdf.Shell.Worker.Serve.regionResponse_complete
#print axioms LeanPdf.Shell.Worker.Serve.maxRegionPixels_eq
#print axioms LeanPdf.Shell.Worker.Serve.cacheOk_init
#print axioms LeanPdf.Shell.Worker.Serve.answerRegion_cache
#print axioms LeanPdf.Shell.Worker.Serve.answerRegion_keeps
#print axioms LeanPdf.Shell.Worker.Serve.answer_cacheOk
#print axioms LeanPdf.Shell.Worker.Serve.answer_cache_transparent
#print axioms LeanPdf.Shell.Worker.Serve.answer_region_fresh
#print axioms LeanPdf.Shell.Worker.ClientApp.region_fits_pool
-- Task 29.7a: document facts and attachments through the worker
#print axioms LeanPdf.Shell.Worker.Protocol.Codec.wideNat_ne
#print axioms LeanPdf.Shell.Worker.Protocol.pageFacts_rt
#print axioms LeanPdf.Shell.Worker.Protocol.pageFacts_size
#print axioms LeanPdf.Shell.Worker.Protocol.pageFacts_valid
#print axioms LeanPdf.Shell.Worker.Protocol.pageFacts_annots_size_le
#print axioms LeanPdf.Shell.Worker.Protocol.DestFacts.toDest_ofDest
#print axioms LeanPdf.Shell.Worker.Protocol.OpenFacts.toSettings_ofSettings
#print axioms LeanPdf.Shell.Worker.Protocol.parseN_flatList
#print axioms LeanPdf.Shell.Worker.Protocol.unflatten_flatten
#print axioms LeanPdf.Shell.Worker.Protocol.LayersFacts.toConfig_ofConfig
#print axioms LeanPdf.Shell.Worker.Protocol.StoreFacts.toStore_ofStore
#print axioms LeanPdf.Shell.Worker.Protocol.DocFacts.othersOn_of_saved_nil
#print axioms LeanPdf.Shell.Worker.Protocol.DocFacts.othersOn_le
#print axioms LeanPdf.Shell.Worker.Protocol.nat_size_le
#print axioms LeanPdf.Shell.Worker.Protocol.docFacts_request_roundtrip
#print axioms LeanPdf.Shell.Worker.Protocol.attachment_request_roundtrip
#print axioms LeanPdf.Shell.Worker.Protocol.facts_request_frame_roundtrip
#print axioms LeanPdf.Shell.Worker.Protocol.facts_request_stream
#print axioms LeanPdf.Shell.Worker.Protocol.docFacts_roundtrip
#print axioms LeanPdf.Shell.Worker.Protocol.docFacts_frame_roundtrip
#print axioms LeanPdf.Shell.Worker.Protocol.docFacts_prefix
#print axioms LeanPdf.Shell.Worker.Protocol.attachment_fits
#print axioms LeanPdf.Shell.Worker.Protocol.default_attachments_fit
#print axioms LeanPdf.Shell.Worker.Protocol.attachment_roundtrip
#print axioms LeanPdf.Shell.Worker.Protocol.attachment_frame_roundtrip
#print axioms LeanPdf.Shell.Worker.Protocol.attachment_prefix
#print axioms LeanPdf.Shell.Worker.Protocol.facts_stream
#print axioms LeanPdf.Shell.Worker.Protocol.frameResponse_fits
#print axioms LeanPdf.Shell.Worker.Protocol.frameRequest_fits
#print axioms LeanPdf.Shell.Worker.Serve.entryOfSaved_savedOf
#print axioms LeanPdf.Shell.Worker.Serve.toProtection_protectionOf
#print axioms LeanPdf.Shell.Worker.Serve.toNeeds_needsOf
#print axioms LeanPdf.Shell.Worker.Serve.factsOf_eq
#print axioms LeanPdf.Shell.Worker.Serve.factsOf_pages_length
#print axioms LeanPdf.Shell.Worker.Serve.factsOf_annots
#print axioms LeanPdf.Shell.Worker.Serve.attachmentOf_size
#print axioms LeanPdf.Shell.Worker.Serve.beforeRequest_allOps
-- Task 29.7b: save, strict check and preview through the worker
#print axioms LeanPdf.Shell.App.Save.sameUpTo_iff
#print axioms LeanPdf.Shell.App.Save.isPrefix_eq_spec
#print axioms LeanPdf.Shell.App.Save.checkOutput_eq
#print axioms LeanPdf.Shell.App.Save.build_eq_spec
#print axioms LeanPdf.Shell.App.Save.edits_congr
#print axioms LeanPdf.Shell.App.Save.normalize_congr
#print axioms LeanPdf.Shell.App.Save.verify_congr
#print axioms LeanPdf.Shell.App.Save.checkOutput_congr
-- Task 29.10: the bytes of a save and of the file on disk are compared in place
#print axioms LeanPdf.Shell.App.Save.sameBytes_iff
#print axioms LeanPdf.Shell.App.Save.sameBytes_eq_data
#print axioms LeanPdf.Shell.App.Save.diskState_eq_spec
#print axioms LeanPdf.Shell.App.Save.diskState_same_iff
#print axioms LeanPdf.Shell.Worker.Protocol.icons_ofList_toList
#print axioms LeanPdf.Shell.Worker.Protocol.frameRequest_none_iff
#print axioms LeanPdf.Shell.Worker.Protocol.bytes_len
#print axioms LeanPdf.Shell.Worker.Protocol.saveBuild_request_roundtrip
#print axioms LeanPdf.Shell.Worker.Protocol.strictCheck_request_roundtrip
#print axioms LeanPdf.Shell.Worker.Protocol.preview_request_roundtrip
#print axioms LeanPdf.Shell.Worker.Protocol.saveBuild_size
#print axioms LeanPdf.Shell.Worker.Protocol.strictCheck_size
#print axioms LeanPdf.Shell.Worker.Protocol.saveBuild_fits
#print axioms LeanPdf.Shell.Worker.Protocol.strictCheck_fits
#print axioms LeanPdf.Shell.Worker.Protocol.saveBuild_request_frame_roundtrip
#print axioms LeanPdf.Shell.Worker.Protocol.strictCheck_request_frame_roundtrip
#print axioms LeanPdf.Shell.Worker.Protocol.preview_request_frame_roundtrip
#print axioms LeanPdf.Shell.Worker.Protocol.saveBuild_request_prefix
#print axioms LeanPdf.Shell.Worker.Protocol.strictCheck_request_prefix
#print axioms LeanPdf.Shell.Worker.Protocol.preview_request_prefix
#print axioms LeanPdf.Shell.Worker.Protocol.save_request_stream
#print axioms LeanPdf.Shell.Worker.Protocol.saveUpdate_roundtrip
#print axioms LeanPdf.Shell.Worker.Protocol.checked_roundtrip
#print axioms LeanPdf.Shell.Worker.Protocol.preview_roundtrip
#print axioms LeanPdf.Shell.Worker.Protocol.saveUpdate_fits
#print axioms LeanPdf.Shell.Worker.Protocol.default_saveUpdate_room
#print axioms LeanPdf.Shell.Worker.Protocol.preview_fits
#print axioms LeanPdf.Shell.Worker.Protocol.saveUpdate_frame_roundtrip
#print axioms LeanPdf.Shell.Worker.Protocol.checked_frame_roundtrip
#print axioms LeanPdf.Shell.Worker.Protocol.preview_frame_roundtrip
#print axioms LeanPdf.Shell.Worker.Protocol.saveUpdate_prefix
#print axioms LeanPdf.Shell.Worker.Protocol.checked_prefix
#print axioms LeanPdf.Shell.Worker.Protocol.preview_prefix
#print axioms LeanPdf.Shell.Worker.Protocol.save_stream
#print axioms LeanPdf.Shell.Worker.Serve.factsOf_store
#print axioms LeanPdf.Shell.Worker.Serve.append_extract_of_isPrefix
#print axioms LeanPdf.Shell.Worker.Serve.toStore_marks
#print axioms LeanPdf.Shell.Worker.Serve.buildPlan_isPrefix
#print axioms LeanPdf.Shell.Worker.Serve.saveBuildOf_ofStore
#print axioms LeanPdf.Shell.Worker.Serve.strictCheckOf_ofStore
#print axioms LeanPdf.Shell.Worker.Serve.previewOf_ofStore
#print axioms LeanPdf.Shell.Worker.Serve.saveThrough_eq
#print axioms LeanPdf.Shell.Worker.Serve.saveBuildOf_seed
#print axioms LeanPdf.Shell.Worker.Serve.previewOf_update
#print axioms LeanPdf.Shell.Worker.Serve.previewOf_none
#print axioms LeanPdf.Shell.Worker.Serve.answer_strictCheck
#print axioms LeanPdf.Shell.Worker.Serve.answer_save
#print axioms LeanPdf.Shell.Worker.Serve.editCount_add
#print axioms LeanPdf.Shell.Worker.Serve.capStep_add
#print axioms LeanPdf.Shell.Worker.Serve.capStep_edit
#print axioms LeanPdf.Shell.Worker.Serve.roomOf_file
#print axioms LeanPdf.Shell.Worker.checkReply_error
#print axioms LeanPdf.Shell.Worker.checkReply_ok
#print axioms LeanPdf.Shell.Worker.pool_strictCheck_fits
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
-- Task 29.4a: region renders under the render-work allowance of Phase 13
#print axioms LeanPdf.Core.Raster.Tiling.strokeFill_rect_eq
#print axioms LeanPdf.Core.Raster.Tiling.clipRectIn_eqK
#print axioms LeanPdf.Core.Raster.Region.renderDocPagePartial_eq_prepare
#print axioms LeanPdf.Core.Raster.Region.renderWindowR_origin
#print axioms LeanPdf.Core.Raster.Region.renderRegion_complete
-- Task 29.8a: marks and saving through indexes equal their scanning definitions
#print axioms LeanPdf.Shell.App.Marks.firstOf_get?
#print axioms LeanPdf.Shell.App.Marks.lookup_byKey
#print axioms LeanPdf.Shell.App.Marks.Store.restoreAll_eq
#print axioms LeanPdf.Shell.App.Marks.Store.savedSet_contains
#print axioms LeanPdf.Shell.App.Marks.Store.unsaved_eq_spec
#print axioms LeanPdf.Shell.App.Marks.Store.changedSaved_eq_spec
#print axioms LeanPdf.Shell.App.Marks.Store.idSet_contains
#print axioms LeanPdf.Shell.App.Marks.Store.deletedSaved_eq_spec
#print axioms LeanPdf.Shell.App.Marks.Store.dirty_eq_spec
#print axioms LeanPdf.Shell.App.Marks.Store.load_eq_spec
#print axioms LeanPdf.Shell.App.Marks.noteKey_inj
#print axioms LeanPdf.Shell.App.Marks.Store.commentIndex_find?
#print axioms LeanPdf.Shell.App.Marks.Store.commentIndex_noteOn
#print axioms LeanPdf.Shell.App.Marks.Store.commentIndex_highlightOn
#print axioms LeanPdf.Shell.App.Marks.Store.commentIndex_commentOf
#print axioms LeanPdf.Shell.App.Marks.Store.commentOf_some
#print axioms LeanPdf.Shell.App.Marks.Store.commentOf_unique
#print axioms LeanPdf.Shell.App.Marks.Store.commentColors_get?
#print axioms LeanPdf.Shell.App.Marks.keepLast_perm
#print axioms LeanPdf.Shell.App.Marks.Store.isComment_eq_spec
#print axioms LeanPdf.Shell.App.Marks.Store.markFacts_isSaved
#print axioms LeanPdf.Shell.App.Marks.Store.markFacts_isComment
#print axioms LeanPdf.Shell.App.Marks.Store.allIcons_eq_spec
#print axioms LeanPdf.Shell.App.Marks.clampInto_idem
#print axioms LeanPdf.Shell.App.Marks.placedPoint_icon
#print axioms LeanPdf.Shell.App.Marks.placedPoint_idem
#print axioms LeanPdf.Shell.App.Save.marksOf_eq_spec
#print axioms LeanPdf.Shell.App.Save.gotIndex_get?
#print axioms LeanPdf.Shell.App.Save.verify_eq_spec
#print axioms LeanPdf.Shell.App.Save.normalize_eq_spec
#print axioms LeanPdf.Shell.App.Save.kindKey_beq
#print axioms LeanPdf.Shell.App.Save.edits_eq_spec

-- Task 29.8b: XFDF import and export through indexes equal their definitions by scans
#print axioms LeanPdf.Shell.App.Xfdf.exportRect_point
#print axioms LeanPdf.Shell.App.Xfdf.toXfdf_eq_spec
#print axioms LeanPdf.Shell.App.Xfdf.MarkIndex.Holds.add
#print axioms LeanPdf.Shell.App.Xfdf.MarkIndex.holds_of
#print axioms LeanPdf.Shell.App.Xfdf.cellOf_near
#print axioms LeanPdf.Shell.App.Xfdf.sameContent_key
#print axioms LeanPdf.Shell.App.Xfdf.MarkIndex.has_eq
#print axioms LeanPdf.Shell.App.Xfdf.Importing.Ok.push
#print axioms LeanPdf.Shell.App.Xfdf.Importing.step_eq
#print axioms LeanPdf.Shell.App.Xfdf.importItems_eq_spec

-- Task 29.23: labels, selection bands, layers and the sidebar's wire through indexes equal their scans
#print axioms LeanPdf.Core.Doc.OptionalContent.KeySet.has_eq
#print axioms LeanPdf.Core.Doc.OptionalContent.Indexed.foldl_add
#print axioms LeanPdf.Core.Doc.OptionalContent.State.setOff_eq
#print axioms LeanPdf.Core.Doc.OptionalContent.State.Index.isOn_eq
#print axioms LeanPdf.Core.Doc.OptionalContent.Config.initial_eq_spec
#print axioms LeanPdf.Core.Doc.OptionalContent.dedup_eq_spec
#print axioms LeanPdf.Core.Doc.OptionalContent.isVisibleI_eq
#print axioms LeanPdf.Core.Content.Run.ocVisible_eq
#print axioms LeanPdf.Core.Annot.ocHidden_eq
#print axioms LeanPdf.Shell.App.Links.clampDepths_eq_spec
#print axioms LeanPdf.Shell.App.Links.labels_eq_spec
#print axioms LeanPdf.Shell.App.Links.linkOfC_eq
#print axioms LeanPdf.Shell.App.Links.pageLinks_eq_spec
#print axioms LeanPdf.Shell.App.Select.selBands_eq_spec
#print axioms LeanPdf.Shell.App.Sidebar.layerNameIn_eq
#print axioms LeanPdf.Shell.App.Sidebar.layerRows_eq_spec
#print axioms LeanPdf.Shell.App.Sidebar.LayerFlags.checked_eq
#print axioms LeanPdf.Shell.App.Sidebar.LayerFlags.locked_eq
#print axioms LeanPdf.Shell.Ffi.SidebarApi.numsA_getD

-- Tasks 30.19, 30.20: the primary specs about the lean-gtk viewer are proved. A new one gets two lines.
example : LeanPdfSpec.viewer_effects_monitored := LeanPdf.Proofs.viewer_effects_monitored
example : LeanPdfSpec.privileged_after_gesture := LeanPdf.Proofs.privileged_after_gesture
example : LeanPdfSpec.chooser_grant_is_selection := LeanPdf.Proofs.chooser_grant_is_selection
example : LeanPdfSpec.panel_scene_eq_log := LeanPdf.Proofs.panel_scene_eq_log
example : LeanPdfSpec.viewer_file_requests_allowed := LeanPdf.Proofs.viewer_file_requests_allowed
#print axioms LeanPdf.Proofs.viewer_effects_monitored
#print axioms LeanPdf.Proofs.privileged_after_gesture
#print axioms LeanPdf.Proofs.chooser_grant_is_selection
#print axioms LeanPdf.Proofs.field_text_states_nothing
#print axioms LeanPdf.Proofs.panel_scene_eq_log
#print axioms LeanPdf.Proofs.viewer_file_requests_allowed

-- The lag on a Mac (30.c11): the search for the nearest character and the reader of the wire format in machine
-- numbers equal the exact definitions (`@[csimp]`).
#print axioms LeanPdf.Shell.App.Select.nearest_eq_nearestFast
#print axioms LeanPdf.Shell.App.Select.matchAt_eq_matchAtFast
#print axioms LeanPdf.Shell.FfiView.getI64_eq_getI64Fast
