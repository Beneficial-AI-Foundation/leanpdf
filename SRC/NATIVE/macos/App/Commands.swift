// Commands.swift — which exported commands this shell implements (tasks 11.3b, 11.3c1,
// 11.3c2, 11.3d1, 11.3e1, 11.3e2).
// Plan.md §6 Phase 11; SRC/DOC/macos-design.md §4 (the 11.3c/d/e split). Every Menu.Cmd is in the
// menubar; a command not implemented stays disabled, and `pendingTask` names the task that
// implements it (none left since 11.3e2).

import Foundation
import LeanPdfC

enum Commands {
    static func id(_ c: leanpdf_cmd) -> Int { Int(c.rawValue) }

    /// Commands this shell performs: the scaffold's (11.3b), the zoom and rotation commands
    /// (11.3c1), the view modes, Go to page and Back / Forward (11.3c2), Copy, Select All and
    /// Find (11.3d1; Find next / previous are the key actions, always available with a
    /// document). The sidebar toggle (LEANPDF_CMD_OUTLINE) opens the panels of task 11.3d2
    /// (Sidebar.pick); native full screen is the standard View → Enter Full Screen entry
    /// (MainMenu), not a Menu.Cmd.
    static let implemented: Set<Int> = [
        id(LEANPDF_CMD_OPEN_FILE), id(LEANPDF_CMD_CLOSE), id(LEANPDF_CMD_QUIT),
        id(LEANPDF_CMD_ABOUT), id(LEANPDF_CMD_OUTLINE), id(LEANPDF_CMD_PREV_PAGE),
        id(LEANPDF_CMD_NEXT_PAGE), id(LEANPDF_CMD_FIRST_PAGE), id(LEANPDF_CMD_LAST_PAGE),
        id(LEANPDF_CMD_ZOOM_IN), id(LEANPDF_CMD_ZOOM_OUT), id(LEANPDF_CMD_ACTUAL_SIZE),
        id(LEANPDF_CMD_FIT_PAGE), id(LEANPDF_CMD_FIT_WIDTH), id(LEANPDF_CMD_ROTATE_CW),
        id(LEANPDF_CMD_ROTATE_CCW), id(LEANPDF_CMD_SCROLL_PAGE), id(LEANPDF_CMD_SCROLL_VERTICAL),
        id(LEANPDF_CMD_SPREAD_NONE), id(LEANPDF_CMD_SPREAD_ODD), id(LEANPDF_CMD_SPREAD_EVEN),
        id(LEANPDF_CMD_GOTO_PAGE), id(LEANPDF_CMD_BACK), id(LEANPDF_CMD_FORWARD),
        id(LEANPDF_CMD_COPY), id(LEANPDF_CMD_SELECT_ALL), id(LEANPDF_CMD_FIND),
        // Task 11.3e1: marks on the page, the tools, undo / redo (MarksController).
        id(LEANPDF_CMD_UNDO), id(LEANPDF_CMD_REDO), id(LEANPDF_CMD_HIGHLIGHT),
        id(LEANPDF_CMD_ADD_NOTE), id(LEANPDF_CMD_DELETE_MARK), id(LEANPDF_CMD_HL_TOOL),
        id(LEANPDF_CMD_SHOW_ALL),
        // Task 11.3e2: Save, Save As…, XFDF import and export (SaveController).
        id(LEANPDF_CMD_SAVE), id(LEANPDF_CMD_SAVE_AS), id(LEANPDF_CMD_IMPORT_XFDF),
        id(LEANPDF_CMD_EXPORT_XFDF),
    ]

    /// The commands that only look at the document: they go on while a save, an import or an export
    /// runs, every other one waits (task 29.12b; the Tk viewer's Viewer.busyEvents).
    static let onlyLook: Set<Int> = [
        id(LEANPDF_CMD_ABOUT), id(LEANPDF_CMD_OUTLINE), id(LEANPDF_CMD_PREV_PAGE),
        id(LEANPDF_CMD_NEXT_PAGE), id(LEANPDF_CMD_FIRST_PAGE), id(LEANPDF_CMD_LAST_PAGE),
        id(LEANPDF_CMD_ZOOM_IN), id(LEANPDF_CMD_ZOOM_OUT), id(LEANPDF_CMD_ACTUAL_SIZE),
        id(LEANPDF_CMD_FIT_PAGE), id(LEANPDF_CMD_FIT_WIDTH), id(LEANPDF_CMD_ROTATE_CW),
        id(LEANPDF_CMD_ROTATE_CCW), id(LEANPDF_CMD_SCROLL_PAGE), id(LEANPDF_CMD_SCROLL_VERTICAL),
        id(LEANPDF_CMD_SPREAD_NONE), id(LEANPDF_CMD_SPREAD_ODD), id(LEANPDF_CMD_SPREAD_EVEN),
        id(LEANPDF_CMD_GOTO_PAGE), id(LEANPDF_CMD_BACK), id(LEANPDF_CMD_FORWARD),
    ]

    /// The task that implements a command not implemented yet (nil when implemented).
    static func pendingTask(_ cmd: Int) -> String? {
        if implemented.contains(cmd) { return nil }
        return "11.3d" // none today: every command of the table is implemented
    }
}
