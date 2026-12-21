import Challenge.Definitions.SPECS_FOR_HUMANS.Correctness.UndoAndRedo

namespace LeanPdf.Proofs

/-- After a successful Redo, an immediate Undo restores the notes and both lists of undo and redo steps, whatever state the history was in. Both viewers call History.redo and History.undo. The restored history ends any group of edits and sets its last snapshot to the original notes, even if the previous snapshot disagreed with them. The theorem covers the pure notes store and history. Event handling and the rest of the viewer state are outside the model. -/
theorem undo_redo : LeanPdfSpec.undo_redo := sorry

/-- If the history agrees with the current notes and Undo succeeds, an immediate Redo restores the notes and the sealed history exactly. This covers History.undo and History.redo on the pure notes store and history. The rest of the viewer's state and its event handling are outside this model. -/
theorem redo_undo : LeanPdfSpec.redo_undo := sorry

end LeanPdf.Proofs
