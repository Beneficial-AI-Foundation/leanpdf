// SelfTestMarks.swift — the self-test's checks of task 11.3e1 (marks parity, on the page):
// the store created from the document's bytes; a highlight from a selection through the real
// pointer path and the bubble (quads = the selection's Select.rangeBoxes, as the Tk viewer's);
// its pixels multiplied into the page; recolouring through the picker; a comment on the
// highlight and notes anchored by Marks.noteAnchor (point vs the selection's quads), saved and
// closed per note_close; free text added, edited, moved and restyled (a slider drag as one undo
// step); ink strokes joining one drawing; the Draw pop-over setting the pen only, never a drawing
// that exists (D28 (1), task 28.4); undo / redo and the dirty state; deleting a highlight with its
// comment; the bubble's items and its dismissal by Escape; the tools' modes, pressed buttons and
// cursors; the delete keys on a selected mark of each kind, new and saved, on an open note, and in
// the texts (D28 (2), task 28.5); the enabled states of the Edit commands; and the saved marks of a file written by
// leanpdf_marks_save_build (into the self-test's directory only) listed as saved when reopened.
// Task 28.9: note icons at the end of their text (D28 (4)): place, size, clicks and drawing at
// 100 % and 125 %, before and after a save and a reopen.
// Task 16.5: the note glyph parsed as exported, the note editor's modes, notes moved by dragging
// their icons (one undo step each), the moved places through Save and reopen.
// Plan.md §6 Phase 11, Phase 16; SRC/DOC/macos-design.md §1–§3. Headless like SelfTest.swift: no window, no
// popover or panel is ever shown (the controllers' state is driven directly).

import AppKit
import LeanPdfC

extension SelfTest {
    private static func marksIndex(_ t: TextController, _ p: Int) -> SelectPage? {
        var done: TextOutcome<SelectPage>? = nil
        t.store.withIndex(p, priority: Int32(LEANPDF_PRIO_CURRENT)) { done = $0 }
        pump(limit: 60) { done != nil }
        if case .ready(let sp)? = done { return sp }
        return nil
    }

    /// The mean colour of a canvas rectangle in a 2x snapshot of the scroll view.
    private static func meanRGB(_ rep: NSBitmapImageRep, _ pv: PageViewController, _ r: CGRect)
        -> (r: CGFloat, g: CGFloat, b: CGFloat)?
    {
        let o = pv.scrollView.contentView.bounds.origin
        let x0 = Int(((r.minX - o.x) * 2).rounded(.up)), x1 = Int(((r.maxX - o.x) * 2).rounded(.down))
        let y0 = Int(((r.minY - o.y) * 2).rounded(.up)), y1 = Int(((r.maxY - o.y) * 2).rounded(.down))
        var sr: CGFloat = 0, sg: CGFloat = 0, sb: CGFloat = 0, n: CGFloat = 0
        for y in stride(from: max(0, y0), to: min(rep.pixelsHigh, y1), by: 1) {
            for x in stride(from: max(0, x0), to: min(rep.pixelsWide, x1), by: 1) {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                sr += c.redComponent
                sg += c.greenComponent
                sb += c.blueComponent
                n += 1
            }
        }
        return n > 0 ? (sr / n, sg / n, sb / n) : nil
    }

    private static func sameBoxes(_ a: [leanpdf_box], _ b: [leanpdf_box]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { MarksModel.same($0, $1) }
    }

    private static func near(_ a: CGFloat, _ b: CGFloat, _ eps: CGFloat = 1e-6) -> Bool { abs(a - b) <= eps }

    static func marksParity(_ doc: Document, _ pv: PageViewController, dir: String, path: String) {
        let mc = pv.marks
        let t = pv.text
        let pb = NSPasteboard(name: NSPasteboard.Name("org.leanpdf.selftest.marks.\(getpid())"))
        defer { pb.releaseGlobally() }
        t.pasteboard = pb
        pv.canvas.scaleOverride = 2
        pv.show(doc)
        waitRenders(pv)
        guard let m = mc.model else {
            check(false, "marks: no store for the document")
            return
        }
        let st0 = m.state
        say("marks: store of \(st0.page_count) pages, \(st0.mark_count) saved marks, dirty \(st0.dirty)")
        check(st0.dirty == 0 && st0.can_undo == 0, "a fresh store is clean")
        check(mc.mode == LEANPDF_MODE_SELECT.rawValue && mc.pressedTool == LEANPDF_TOOL_SELECT.rawValue,
              "the default tool is Select text")
        for c in [LEANPDF_CMD_UNDO, LEANPDF_CMD_REDO, LEANPDF_CMD_HIGHLIGHT, LEANPDF_CMD_ADD_NOTE,
                  LEANPDF_CMD_DELETE_MARK, LEANPDF_CMD_HL_TOOL, LEANPDF_CMD_SHOW_ALL] {
            check(Commands.implemented.contains(Commands.id(c)), "command \(c.rawValue) implemented")
        }
        for c in [LEANPDF_CMD_SAVE, LEANPDF_CMD_SAVE_AS, LEANPDF_CMD_IMPORT_XFDF, LEANPDF_CMD_EXPORT_XFDF] {
            check(Commands.implemented.contains(Commands.id(c)), "command \(c.rawValue) implemented (11.3e2)")
        }
        func enabled(_ c: leanpdf_cmd) -> Bool {
            Chrome.states(DocumentWindowController.context(pdf: doc, pages: pv))?.commandEnabled[Commands.id(c)] ?? false
        }
        check(!enabled(LEANPDF_CMD_UNDO) && !enabled(LEANPDF_CMD_REDO) && !enabled(LEANPDF_CMD_DELETE_MARK)
              && enabled(LEANPDF_CMD_ADD_NOTE) && enabled(LEANPDF_CMD_HL_TOOL),
              "fresh: Undo, Redo, Delete mark disabled; Add note, Highlight tool enabled")
        guard let pr = pv.canvas.rect(ofPage: 0), let tr = pv.canvas.transform(ofPage: 0) else {
            check(false, "marks: page 1 not laid out")
            return
        }
        let vis = pr.intersection(pv.canvas.visibleRect)
        // An empty spot near the visible part's lower right, and one for drawing near its left.
        let empty = CGPoint(x: vis.maxX - 30, y: vis.maxY - 30)
        let inkAt = CGPoint(x: vis.minX + 30, y: vis.maxY - 60)

        var hlId: UInt64? = nil
        var commentId: UInt64? = nil
        if let sp = marksIndex(t, 0), sp.cellCount >= 10 {
            (hlId, commentId) = highlightChecks(mc, t, pv, sp, tr, dir: dir, enabled: enabled)
        } else {
            say("marks: page 1 has no text index with 10 cells: highlight checks skipped")
        }
        noteChecks(mc, t, pv, tr, empty: empty)
        noteGlyphChecks()
        noteModeChecks(mc, tr, at: CGPoint(x: vis.midX + 60, y: vis.maxY - 220))
        noteMoveChecks(mc, pv, tr, vis: vis)
        freeTextChecks(mc, pv, tr, empty: empty)
        inkChecks(mc, pv, tr, at: inkAt, dir: dir)
        undoChecks(mc, m)
        if let hlId, let commentId {
            mc.selectMark(page: 0, at: centreOf(m.find(hlId)?.quads.first), openIt: false)
            check(mc.markSel == hlId, "click selects the highlight")
            check(enabled(LEANPDF_CMD_DELETE_MARK), "Delete mark enabled with a selected mark")
            mc.deleteSelected()
            check(m.find(hlId) == nil && m.find(commentId) == nil, "deleting the highlight removed its comment")
            mc.undoRedo(undo: true)
            check(m.find(hlId) != nil && m.find(commentId) != nil, "undo restored the highlight and its comment")
        }
        deleteKeyChecks(mc, m, pv, doc, "new marks", highlight: hlId != nil)
        savedChecks(mc, pv, doc, dir: dir)
        noteIconDrawChecks()
        endOfTextChecks(pv, dir: dir)
        pv.show(doc)
        waitRenders(pv)
        t.pasteboard = .general
    }

    private static func centreOf(_ b: leanpdf_box?) -> CGPoint {
        guard let b else { return .zero }
        return CGPoint(x: (b.llx + b.urx) / 2, y: (b.lly + b.ury) / 2)
    }

    /// The page's context menu (D28 (7), task 28.12): Copy comes first and copies the selected
    /// text, which the click keeps.
    private static func contextCopyChecks(_ t: TextController, _ pv: PageViewController, at v: CGPoint) {
        guard let before = t.selection, let want = t.copy(), !want.isEmpty else {
            check(false, "context menu: no selected text to copy")
            return
        }
        t.pasteboard.clearContents()
        guard let menu = pv.canvas.contextMenu?(v), let item = menu.items.first else {
            check(false, "the page has no context menu")
            return
        }
        menu.update()
        let title = item.title, enabled = item.isEnabled
        check(title == "Copy" && enabled, "context menu with a selection: first item \(title), enabled \(enabled)")
        if enabled { menu.performActionForItem(at: 0) }
        let got = t.pasteboard.string(forType: .string) ?? ""
        let kept = t.selection
        check(got == want, "the context menu's Copy put \(got.count) characters on the pasteboard, not the \(want.count) selected")
        check(kept?.page == before.page && kept?.first == before.first && kept?.last == before.last,
              "the context menu changed the selection")
        say("context menu: \(menu.items.map(\.title).joined(separator: ", ")); Copy copied \(got.count) characters")
    }

    // MARK: highlight, bubble, picker, comment, pixels, Escape

    private static func highlightChecks(_ mc: MarksController, _ t: TextController, _ pv: PageViewController,
                                        _ sp: SelectPage, _ tr: PageTransform, dir: String,
                                        enabled: (leanpdf_cmd) -> Bool) -> (UInt64?, UInt64?) {
        guard let m = mc.model else { return (nil, nil) }
        let k = min(15, sp.cellCount - 1)
        func centre(_ b: leanpdf_box) -> CGPoint { tr.view((b.llx + b.urx) / 2, (b.lly + b.ury) / 2) }
        let a = centre(sp.boxes[0]), z = centre(sp.boxes[k])
        let selected = t.selection != nil
        let none = pv.canvas.contextMenu?(a)
        none?.update()
        let off = none?.items.first.map { !$0.isEnabled && $0.title == "Copy" } ?? false
        check(!selected && off, "context menu without a selection: Copy is not there and disabled (selection: \(selected))")
        mc.pointerDown(at: a, clicks: 1, shift: false)
        mc.pointerDragged(at: CGPoint(x: (a.x + z.x) / 2, y: (a.y + z.y) / 2))
        mc.pointerDragged(at: z)
        mc.pointerUp(at: z)
        check(t.selection != nil, "drag through the marks controller selects text")
        let quads = t.selectionBoxes()
        check(!quads.isEmpty, "the selection has highlight boxes")
        check(mc.bubbleKind == Int32(LEANPDF_BUBBLE_FLOAT), "the float bubble shows after a selection")
        let items = mc.bubble.items.map { "\($0.action)\($0.color >= 0 ? "\($0.color)" : "")" }
        say("marks: float bubble \(items.joined(separator: " ")) at \(mc.bubble.frame)")
        check(items == ["highlight0", "highlight1", "highlight2", "highlight3", "highlight4", "comment"],
              "float bubble items \(items)")
        if let sel = t.selection {
            var lastY = -Double.infinity, lastX = -Double.infinity
            for q in quads {
                let r = tr.rect(q)
                if Double(r.maxY) > lastY || (Double(r.maxY) == lastY && Double(r.maxX) > lastX) {
                    lastY = Double(r.maxY)
                    lastX = Double(r.maxX)
                }
            }
            // Bubble.place: the right edge at the last point, clamped into the canvas.
            let w = Double(mc.bubble.frame.width)
            let want = min(max(lastX - w, Double(pv.canvas.bounds.minX)), Double(pv.canvas.bounds.maxX) - w) + w
            check(abs(Double(mc.bubble.frame.maxX) - want) < 0.5,
                  "the bubble's right edge is at the selection's last point (\(mc.bubble.frame.maxX) vs \(want))")
            _ = sel
        }
        contextCopyChecks(t, pv, at: a)
        // Highlight in green through the bubble.
        mc.bubble.press(1)
        let hls = m.list(0).filter { $0.isHighlight }
        check(hls.count == 1, "one highlight after the bubble's Highlight (\(hls.count))")
        guard let hl = hls.first else { return (nil, nil) }
        check(hl.color == Int32(LEANPDF_COLOR_GREEN) && sameBoxes(hl.quads, quads),
              "highlight in green over the selection's quads (Select.rangeBoxes)")
        check(hl.state == Int32(LEANPDF_MARK_NEW), "the highlight is new (unsaved)")
        check(mc.markSel == hl.id && t.selection == nil, "the new highlight is selected, the text selection cleared")
        check(mc.bubbleKind == Int32(LEANPDF_BUBBLE_EDIT), "the edit bubble shows on the selected highlight")
        check(mc.dirty && enabled(LEANPDF_CMD_UNDO) && !enabled(LEANPDF_CMD_REDO),
              "dirty, Undo enabled after the highlight")
        let editItems = mc.bubble.items.map { "\($0.action)" }
        check(editItems == ["color", "comment", "delete"], "edit bubble items \(editItems)")

        // Pixels: the highlight is multiplied into the page in its colour.
        pv.canvas.needsDisplay = true
        if let rep = snapshot(pv.scrollView, scale: 2), let q = hl.quads.first {
            _ = writePNG(rep, "\(dir)/marks-highlight-2x.png")
            let r = pv.canvas.pixelAligned(tr.rect(q)).insetBy(dx: 1, dy: 1)
            if let c = meanRGB(rep, pv, r) {
                say(String(format: "marks: highlight pixels mean r %.2f g %.2f b %.2f", c.r, c.g, c.b))
                check(c.g - c.r > 0.15 && c.g > 0.45, "the highlight's pixels are green")
            } else {
                check(false, "highlight pixels")
            }
        }

        // Recolour through the picker: the colour button opens it, a swatch recolours.
        let depth = m.state.undo_depth
        mc.bubble.press(0)
        check(mc.ui.picker != 0 && !mc.picker.isHidden && mc.picker.items.count == 5, "the colour picker opens")
        mc.picker.press(4)
        check(m.find(hl.id)?.color == Int32(LEANPDF_COLOR_RED) && m.state.undo_depth == depth + 1 && mc.ui.picker == 0,
              "the picker recoloured the highlight red (one undo step)")

        // A comment on the highlight (the edit bubble's Comment): a note on exactly its quads.
        mc.bubble.press(1)
        let notes = m.list(0).filter { $0.isNote }
        check(notes.count == 1, "one note after Comment")
        guard let c = notes.first else { return (hl.id, nil) }
        check(sameBoxes(c.quads, hl.quads) && c.color == Int32(LEANPDF_COLOR_RED),
              "the comment is anchored to the highlight's quads, in its colour (quads \(sameBoxes(c.quads, hl.quads)), colour \(c.color))")
        check(mc.noteOpen == c.id && mc.noteEditing && !mc.noteEditor.isShown,
              "the new comment's editor is open in edit (state only, headless)")
        mc.noteSave("a comment")
        // Store.isComment: a note on exactly a highlight's quads, with text.
        check(m.find(c.id)?.text == "a comment" && m.find(c.id)?.isComment == true && mc.noteOpen == c.id
              && !mc.noteEditing && !mc.noteEditor.isEditing,
              "Save stores the comment and goes back to read-only; it is the highlight's comment")
        // Comment again: the existing comment opens, nothing is added.
        mc.selectMark(page: 0, at: centreOf(hl.quads.first), openIt: false)
        let count = m.state.mark_count
        mc.addNote(at: nil)
        check(m.state.mark_count == count && mc.noteOpen == c.id, "Comment on a commented highlight opens its comment")
        mc.noteCloseWithoutSave(.cancel, shown: "changed draft")
        check(m.find(c.id)?.text == "a comment", "cancelling edits keeps the stored comment")

        // The Highlight tool: a selection is highlighted on release; Escape keeps the tool.
        mc.tool(Int32(LEANPDF_TOOL_HIGHLIGHT.rawValue))
        check(mc.mode == LEANPDF_MODE_HIGHLIGHT.rawValue && mc.ui.tool != 0 && mc.ui.popover != 0,
              "the Highlight button without a selection turns the tool and its pop-over on")
        check(mc.pressedTool == LEANPDF_TOOL_HIGHLIGHT.rawValue, "the Highlight button shows pressed")
        mc.setColor(Int32(LEANPDF_COLOR_BLUE))
        // The drag starts on the first cell past the highlight that is not under its comment's
        // icon (at the end of the highlighted text since D28 (4), so on the next cells): a press on
        // a note icon drags or opens the note and selects no text (Decisions 16.4/16.5).
        let icon = m.find(c.id)?.rect ?? c.rect
        func onIcon(_ b: leanpdf_box) -> Bool {
            guard let r = icon else { return false }
            let x = (b.llx + b.urx) / 2, y = (b.lly + b.ury) / 2
            return x >= r.llx && x <= r.urx && y >= r.lly && y <= r.ury
        }
        let s2 = ((k + 1)..<sp.cellCount).first { !onIcon(sp.boxes[$0]) } ?? k
        let k2 = min(sp.cellCount - 1, s2 + 8)
        say("marks: Highlight tool drag from cell \(s2) to \(k2) (the comment's icon covers cells \(k + 1)..<\(s2))")
        let a2 = centre(sp.boxes[s2]), z2 = centre(sp.boxes[k2])
        let before = m.list(0).filter { $0.isHighlight }.count
        mc.pointerDown(at: a2, clicks: 1, shift: false)
        mc.pointerDragged(at: z2)
        mc.pointerUp(at: z2)
        let after = m.list(0).filter { $0.isHighlight }
        check(after.count == before + 1 && after.last?.color == Int32(LEANPDF_COLOR_BLUE),
              "with the Highlight tool on, the release highlights in the current colour")
        check(mc.escape() && mc.ui.popover == 0 && mc.ui.tool != 0, "Escape closes the pop-over; the tool stays")
        check(mc.markSel == nil && mc.bubbleKind == nil, "Escape dismisses the bubble")
        mc.tool(Int32(LEANPDF_TOOL_SELECT.rawValue))
        check(mc.mode == LEANPDF_MODE_SELECT.rawValue && mc.ui.tool == 0, "Select text turns the Highlight tool off")
        // Only a highlight the tool added is removed (never the commented one checked below).
        if after.count == before + 1, let extra = after.last, extra.id != hl.id { mc.deleteMark(extra.id) }

        // Escape with only a selection: the bubble goes, nothing transient was open.
        mc.pointerDown(at: a, clicks: 2, shift: false)
        mc.pointerUp(at: a)
        pump(limit: 5) { t.selection != nil }
        check(t.selection != nil && mc.bubbleKind == Int32(LEANPDF_BUBBLE_FLOAT), "double click selects a word, the bubble shows")
        check(!mc.escape() && t.selection == nil && mc.bubbleKind == nil, "Escape dismisses the bubble and the selection")

        // Cursor over the highlight: the pointing hand (Toolbar.cursorFor .select .mark).
        t.updateCursor(at: tr.view(centreOf(hl.quads.first).x, centreOf(hl.quads.first).y))
        check(t.cursor == LEANPDF_CURSOR_POINTING_HAND.rawValue, "the cursor over a mark is the pointing hand")
        return (hl.id, c.id)
    }

    // MARK: note icons at the end of their text (task 28.9; D28 (4), issue #11)

    /// The lines of `iconsPDF`: font size and baseline. Two lines give an icon side between the
    /// limits, 9 pt the lower limit and 24 pt the upper one; the last two carry a comment over
    /// two lines.
    private static let iconLines: [(size: Int, y: Int)] = [(12, 700), (15, 650), (9, 610), (24, 560), (12, 500), (12, 484)]

    /// A one-page PDF, 612 x 792, with "needle in a haystack" in Helvetica on each of `iconLines`.
    static func iconsPDF() -> Data {
        let c = iconLines.map { "BT /F1 \($0.size) Tf 72 \($0.y) Td (needle in a haystack) Tj ET" }.joined(separator: "\n")
        let objs = [
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 /MediaBox [0 0 612 792] >>",
            "<< /Type /Page /Parent 2 0 R /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>",
            "<< /Length \(c.utf8.count) >>\nstream\n\(c)\nendstream",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>",
        ]
        var body = "%PDF-1.7\n"
        var table = "xref\n0 6\n0000000000 65535 f \n"
        for (i, o) in objs.enumerated() {
            table += String(format: "%010d 00000 n \n", body.utf8.count)
            body += "\(i + 1) 0 obj\n\(o)\nendobj\n"
        }
        let x = body.utf8.count
        body += table + "trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n\(x)\n%%EOF\n"
        return Data(body.utf8)
    }

    /// The comments of page 1 against D28 (4) and exit item 4, with the page's text boxes: their
    /// texts are `texts` in creation order; each icon is a square of 4/5 of the height of its end
    /// box (the lowest line of its anchor), 8 to 14 units, 1 unit right of the end of the text and
    /// centred on it, inside the text's height (when that is at least the side) and the page; no
    /// two icons overlap; a click on each icon opens its own note. Returns what is wrong (empty:
    /// nothing). Saved numbers are rounded to 1/1000, hence the tolerance.
    static func endOfTextComments(_ pv: PageViewController, _ sp: SelectPage, texts: [String]) -> [String] {
        let mc = pv.marks
        let eps = 1.0 / 500
        guard let model = mc.model, let tr = pv.canvas.transform(ofPage: 0) else { return ["page 1 is not shown"] }
        let comments = model.list(0).filter { $0.isComment }.sorted { $0.id < $1.id }
        guard comments.map(\.text) == texts else { return ["the comments are \(comments.map(\.text))"] }
        var problems: [String] = []
        var icons: [leanpdf_box] = []
        for comment in comments {
            let name = comment.text
            guard let r = comment.rect, let bottom = comment.quads.map(\.lly).min(),
                  let end = comment.quads.filter({ $0.lly < bottom + 1 }).max(by: { $0.urx < $1.urx }) else {
                problems.append("\(name): no icon or no anchor")
                continue
            }
            let height = end.ury - end.lly
            let side = min(14, max(8, height * 4 / 5))
            if !sp.boxes.contains(where: { abs($0.urx - end.urx) < eps && $0.lly < end.ury && $0.ury > end.lly }) {
                problems.append("\(name): its anchor does not end at a character")
            }
            if abs(r.llx - (end.urx + 1)) > eps {
                problems.append("\(name): the icon is \(r.llx - end.urx) units from the end of the text, not 1")
            }
            if abs(r.urx - r.llx - side) > eps || abs(r.ury - r.lly - side) > eps {
                problems.append("\(name): the icon is \(r.urx - r.llx) x \(r.ury - r.lly), not \(side)")
            }
            if abs((r.lly + r.ury) - (end.lly + end.ury)) > 2 * eps {
                problems.append("\(name): the icon is not centred on its text")
            }
            if side <= height, r.lly < end.lly - eps || r.ury > end.ury + eps {
                problems.append("\(name): the icon leaves the text's height")
            }
            if comment.iconMoved { problems.append("\(name): the icon counts as dragged") }
            if r.llx < 0 || r.lly < 0 || r.urx > 612 || r.ury > 792 { problems.append("\(name): the icon leaves the page") }
            if icons.contains(where: { min($0.urx, r.urx) - max($0.llx, r.llx) > eps && min($0.ury, r.ury) - max($0.lly, r.lly) > eps }) {
                problems.append("\(name): the icon overlaps another one")
            }
            icons.append(r)
            let v = tr.view((r.llx + r.urx) / 2, (r.lly + r.ury) / 2)
            mc.pointerDown(at: v, clicks: 1, shift: false)
            mc.pointerUp(at: v)
            if mc.markSel != comment.id || mc.noteOpen != comment.id || mc.noteEditor.text != name {
                problems.append("\(name): a click on the icon does not open it")
            }
            mc.noteCloseWithoutSave(.cancel, shown: name)
        }
        _ = mc.escape()
        return problems
    }

    /// The colour of the pixel at view point `v` moved by (dx, dy) pixels, in a 2x snapshot of
    /// the scroll view (nil: outside it).
    private static func pixel(_ rep: NSBitmapImageRep, _ pv: PageViewController, _ v: CGPoint, _ dx: Int = 0, _ dy: Int = 0)
        -> (r: CGFloat, g: CGFloat, b: CGFloat)?
    {
        let o = pv.scrollView.contentView.bounds.origin
        let x = Int(((v.x - o.x) * 2).rounded(.down)) + dx, y = Int(((v.y - o.y) * 2).rounded(.down)) + dy
        guard x >= 0, y >= 0, x < rep.pixelsWide, y < rep.pixelsHigh,
              let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return nil }
        return (c.redComponent, c.greenComponent, c.blueComponent)
    }

    /// The comments' icons as drawn: the outline of the glyph is at the four sides of the icon's
    /// box (so the glyph is scaled to it), and no dashed line of any note crosses an icon, though
    /// the anchor of a later note starts inside an earlier note's icon.
    private static func endOfTextPixels(_ pv: PageViewController, _ what: String, png: String) {
        guard let m = pv.marks.model, let tr = pv.canvas.transform(ofPage: 0), let g = NoteIcon.glyph else {
            check(false, "end of text, \(what): page 1 is not shown")
            return
        }
        pv.canvas.needsDisplay = true
        guard let rep = snapshot(pv.scrollView, scale: 2) else {
            check(false, "end of text, \(what): no snapshot")
            return
        }
        check(writePNG(rep, png), "write \(png)")
        /// The colour of the dashed lines, #C99A00.
        func gold(_ c: (r: CGFloat, g: CGFloat, b: CGFloat)) -> Bool {
            abs(c.r - 0.79) < 0.12 && abs(c.g - 0.60) < 0.12 && c.b < 0.2
        }
        let notes = m.list(0).filter { $0.isComment }.sorted { $0.id < $1.id }
        var edges = 0, covered = 0, lines = 0, crossings = 0
        for (i, n) in notes.enumerated() {
            guard let r = n.rect else { continue }
            let k = (r.urx - r.llx) / Double(g.side)
            // Points of the body's outline, in the glyph's box, away from its text lines. A line 1.14
            // pixels wide (8 units) can lie half on each of two pixels: then both are 0.6 light;
            // the yellow fill is 0.87.
            for (x, y) in [(0.5, 6.0), (13.5, 6.0), (7.0, 0.5), (6.0, 13.5)] {
                let v = tr.view(r.llx + x * k, r.lly + y * k)
                let near = (-1...1).flatMap { dx in (-1...1).compactMap { dy in pixel(rep, pv, v, dx, dy) } }
                if near.contains(where: { ($0.r + $0.g + $0.b) / 3 < 0.65 }) { edges += 1 }
            }
            let box = tr.rect(r).insetBy(dx: 1, dy: 1)
            for y in stride(from: box.minY, to: box.maxY, by: 0.5) {
                for x in stride(from: box.minX, to: box.maxX, by: 0.5) {
                    if let c = pixel(rep, pv, CGPoint(x: x, y: y)), gold(c) { covered += 1 }
                }
            }
            for q in n.quads {
                let b = tr.rect(q)
                for x in stride(from: b.minX, to: b.maxX, by: 0.5) {
                    if (-2...2).contains(where: { dy in pixel(rep, pv, CGPoint(x: x, y: b.maxY), 0, dy).map { gold($0) } ?? false }) {
                        lines += 1
                    }
                }
            }
            for later in notes[(i + 1)...] {
                for q in later.quads where q.llx > r.llx && q.llx < r.urx && q.lly < r.ury && q.ury > r.lly { crossings += 1 }
            }
        }
        say("marks: end of text, \(what): \(edges) of \(4 * notes.count) icon sides outlined, \(lines) dash samples, "
            + "\(crossings) anchors start inside an earlier icon, \(covered) dash pixels on icons")
        check(edges == 4 * notes.count, "end of text, \(what): each icon's glyph fills the icon's box")
        check(lines > 0 && crossings > 0, "end of text, \(what): the page has dashed lines that meet an earlier icon")
        check(covered == 0, "end of text, \(what): the dashed lines of all notes are drawn below the icons")
    }

    /// D28 (4) in the app (task 28.9): on `iconsPDF`, "needle" and "in" of four lines and a text
    /// over two lines are highlighted by the pointer and commented; place, size, clicks
    /// (endOfTextComments) and pixels (endOfTextPixels) at 100 % and 125 %, then the same after a
    /// save and a reopen.
    private static func endOfTextChecks(_ pv: PageViewController, dir: String) {
        let mc = pv.marks
        let path = "\(dir)/icons.pdf"
        guard (try? iconsPDF().write(to: URL(fileURLWithPath: path))) != nil,
              let doc = try? Document(url: URL(fileURLWithPath: path)) else {
            check(false, "end of text: no fixture")
            return
        }
        let zoom = pv.canvas.zoomChoice
        defer { pv.setZoom(zoom) }
        func show(_ percent: UInt32) -> SelectPage? {
            pv.setZoom(ZoomModel.percent(percent))
            pv.show(page: 0, .dest(left: nil, top: nil))
            waitRenders(pv)
            return marksIndex(pv.text, 0)
        }
        pv.show(doc)
        guard let sp = show(100), let m = mc.model, let tr = pv.canvas.transform(ofPage: 0) else {
            check(false, "end of text: the fixture has no text index")
            return
        }
        // The cells of each line, in reading order: "needle" from 0, "in" from 7, "haystack" from 12.
        let cells = iconLines.map { l in
            sp.boxes.indices.filter { sp.boxes[$0].lly < Double(l.y) + 1 && sp.boxes[$0].ury > Double(l.y) + 1 }
        }
        guard cells.allSatisfy({ $0.count == 20 }) else {
            check(false, "end of text: characters per line \(cells.map(\.count)), expected 20")
            return
        }
        func at(_ line: Int, _ i: Int) -> CGPoint {
            let c = centreOf(sp.boxes[cells[line][i]])
            return tr.view(Double(c.x), Double(c.y))
        }
        // All highlights first: the icon of "needle" lies on "in", and a press on it opens the note.
        for line in 0..<4 {
            for i in [0, 7] {
                mc.pointerDown(at: at(line, i), clicks: 2, shift: false)
                mc.pointerUp(at: at(line, i))
                pump(limit: 5) { pv.text.selection != nil }
                mc.highlight(Int32(LEANPDF_COLOR_YELLOW))
            }
        }
        mc.pointerDown(at: at(4, 12), clicks: 1, shift: false)
        mc.pointerDragged(at: at(5, 2))
        mc.pointerDragged(at: at(5, 5))
        mc.pointerUp(at: at(5, 5))
        mc.highlight(Int32(LEANPDF_COLOR_YELLOW))
        let highlights = m.list(0).filter { $0.isHighlight }.sorted { $0.id < $1.id }
        check(highlights.count == 9 && highlights.last?.quads.count == 2,
              "end of text: nine highlights, the last over two lines (\(highlights.count), \(highlights.last?.quads.count ?? 0))")
        let texts = highlights.indices.map { "comment \($0 + 1)" }
        for (h, text) in zip(highlights, texts) {
            if case .failure(let e) = m.addComment(h.id, text: text) { check(false, "end of text: \(text): \(e.message)") }
        }
        _ = mc.escape()
        let sides = m.list(0).filter { $0.isComment }.compactMap(\.rect).map { String(format: "%.2f", $0.urx - $0.llx) }
        let heights = highlights.compactMap(\.quads.last).map { String(format: "%.2f", $0.ury - $0.lly) }
        say("marks: end of text: text heights \(heights.joined(separator: " ")), icon sides \(sides.joined(separator: " "))")

        func checks(_ what: String) {
            for percent in [UInt32(100), 125] {
                guard let index = show(percent) else {
                    check(false, "end of text, \(what), \(percent) %: no text index")
                    continue
                }
                let problems = endOfTextComments(pv, index, texts: texts)
                say("marks: end of text, \(what), \(percent) %: \(texts.count) comments, \(problems.count) problems")
                check(problems.isEmpty, "end of text, \(what), \(percent) %: \(problems.joined(separator: "; "))")
                endOfTextPixels(pv, "\(what), \(percent) %", png: "\(dir)/icons-\(what)-\(percent).png")
            }
        }
        checks("new")
        guard let saved = savedCopy(m, "\(dir)/icons-saved.pdf") else { return }
        pv.show(saved)
        checks("reopened")
    }

    /// NoteIcon.draw alone, for icons of 8, 10 and 14 units at 100 % on a 1x and a 2x screen: the
    /// glyph fills its box and stays within a pixel of it, and its outline is at least one pixel
    /// wide, so it stays dark (as the Tk viewer's lines).
    private static func noteIconDrawChecks() {
        for scale in [1, 2] {
            for side in [8.0, 10.0, 14.0] {
                let n = 24 * scale
                guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
                                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                      let cg = NSGraphicsContext(bitmapImageRep: rep)?.cgContext else {
                    check(false, "note icon: no bitmap")
                    return
                }
                let s = CGFloat(scale)
                cg.setFillColor(NSColor.white.cgColor)
                cg.fill(CGRect(x: 0, y: 0, width: n, height: n))
                // The canvas's coordinates: points, y down; page y up from 24 at the top.
                cg.translateBy(x: 0, y: CGFloat(n))
                cg.scaleBy(x: s, y: -s)
                NoteIcon.draw(box: leanpdf_box(llx: 4, lly: 4, urx: 4 + side, ury: 4 + side),
                              PageTransform(ox: 0, oy: 24, ax: 1, ay: 0, bx: 0, by: -1),
                              color: MarksPalette.color(Int32(LEANPDF_COLOR_YELLOW)), cg: cg, pixel: 1 / s)
                cg.flush()
                func light(_ x: Int, _ y: Int) -> CGFloat {
                    guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { return 1 }
                    return (c.redComponent + c.greenComponent + c.blueComponent) / 3
                }
                var x0 = n, x1 = 0, y0 = n, y1 = 0
                for y in 0..<n {
                    for x in 0..<n where light(x, y) < 0.97 {
                        x0 = min(x0, x)
                        x1 = max(x1, x + 1)
                        y0 = min(y0, y)
                        y1 = max(y1, y + 1)
                    }
                }
                let left = 4 * scale, right = (4 + Int(side)) * scale
                let top = (20 - Int(side)) * scale, bottom = 20 * scale
                // The left outline, half way up; the lower text line, at 5/14 of the side.
                let row = (top + bottom) / 2
                let outline = (left - 1...left + 2).map { light($0, row) }.min() ?? 1
                let column = left + Int(5 * side / 14 * Double(scale))
                let lineRow = bottom - Int((4.5 * side / 14 * Double(scale)).rounded(.up))
                let text = (lineRow - 1...lineRow + 1).map { light(column, $0) }.min() ?? 1
                say(String(format: "marks: note icon of %.0f units at %dx: pixels %d-%d x %d-%d, darkest outline %.2f, text line %.2f",
                           side, scale, x0, x1, y0, y1, outline, text))
                let fits = [(x0, left), (x1, right), (y0, top), (y1, bottom)].allSatisfy { abs($0.0 - $0.1) <= 1 }
                check(fits, "note icon of \(side) units at \(scale)x fills its box")
                check(outline < 0.5 && text < 0.6, "note icon of \(side) units at \(scale)x: its lines are at least a pixel wide")
            }
        }
    }

    // MARK: notes (Marks.noteAnchor; note_close)

    private static func noteChecks(_ mc: MarksController, _ t: TextController, _ pv: PageViewController,
                                   _ tr: PageTransform, empty: CGPoint) {
        guard let m = mc.model, let q = tr.page(empty) else { return }
        let click = CGPoint(x: q.x, y: q.y)
        // The rules: a click inside the selection's boxes comments on it, elsewhere a point.
        let box = leanpdf_box(llx: q.x - 5, lly: q.y - 5, urx: q.x + 5, ury: q.y + 5)
        check(MarksModel.noteAnchor(sel: [box], click: click) == Int32(LEANPDF_ANCHOR_QUADS)
              && MarksModel.noteAnchor(sel: [box], click: CGPoint(x: q.x + 50, y: q.y)) == Int32(LEANPDF_ANCHOR_POINT)
              && MarksModel.noteAnchor(sel: [box], click: nil) == Int32(LEANPDF_ANCHOR_QUADS)
              && MarksModel.noteAnchor(sel: [], click: nil) == Int32(LEANPDF_ANCHOR_NONE),
              "note anchoring rules (Marks.noteAnchor)")
        t.setSelection(nil)
        _ = mc.escape()
        // A note at a point (the context menu's Add note… at an empty spot).
        mc.addNote(at: empty)
        guard let id = mc.noteOpen, let n = m.find(id) else {
            check(false, "Add note at a point opened no note")
            return
        }
        check(n.isNote && n.quads.isEmpty && n.point.map { near($0.x, click.x, 1e-3) && near($0.y, click.y, 1e-3) } == true,
              "the note is anchored at the clicked point")
        // Closing a new note without text deletes it (Store.onUnsavedClose).
        mc.noteCloseWithoutSave(.away, shown: "")
        check(m.find(id) == nil, "an empty new note closed without Save is removed")
        mc.addNote(at: empty)
        if let draft = mc.noteOpen {
            mc.noteEditor.text = "discard on escape"
            check(mc.escape() && mc.noteOpen == nil && m.find(draft) == nil && mc.noteEditor.text.isEmpty,
                  "Escape discards a new draft")
        } else {
            check(false, "no editor for the Escape test")
        }
        mc.addNote(at: empty)
        if let id2 = mc.noteOpen {
            mc.noteCloseWithoutSave(.away, shown: "typed, not saved")
            check(m.find(id2)?.text == "typed, not saved", "a new note's typed text is kept when it closes")
            // Escape closes the note editor first (the topmost transient); it opened read-only.
            mc.openNote(id2)
            check(mc.noteOpen == id2 && !mc.noteEditing, "a note with a text opens read-only")
            mc.noteEditor.text = "edits"
            check(mc.escape() && mc.noteOpen == nil && m.find(id2)?.text == "typed, not saved",
                  "Escape closes the read-only note editor and keeps the stored text")
            mc.deleteMark(id2)
        }
    }

    // MARK: notes, task 16.5: the icon's glyph, the editor's modes, moving by dragging

    /// The note glyph (leanpdf_marks_note_glyph, Core.Write.Annots.noteGlyph) parsed into
    /// NSBezierPaths: one element per exported segment, at exactly the exported points, inside
    /// the icon's box; its side is the tools' note size.
    private static func noteGlyphChecks() {
        guard let g = NoteIcon.glyph else {
            check(false, "note glyph: not exported or not parsed")
            return
        }
        say("marks: note glyph side \(g.side), body \(g.texts[0])")
        check(Double(g.side) == MarksPalette.params?.note_size && g.side == 14 && g.outline > 0 && g.lineWidth > 0
              && g.foldShade > 0 && g.foldShade < 1, "the glyph's numbers (side 14 = the note size)")
        for (path, text, name) in [(g.body, g.texts[0], "body"), (g.fold, g.texts[1], "fold"), (g.lines, g.texts[2], "lines")] {
            guard let segs = NoteIcon.segments(text) else {
                check(false, "note glyph \(name): the path text does not parse")
                continue
            }
            // NSBezierPath follows a closePath element with an implicit moveTo to the subpath's
            // start, and elementCount counts it: such a move is no exported segment (an
            // exported `M` after a `Z` is matched as usual).
            var elems: [Int] = []
            for i in 0..<path.elementCount {
                if path.element(at: i) == .moveTo, i > 0, path.element(at: i - 1) == .closePath,
                   elems.count >= segs.count || segs[elems.count].op != "M" { continue }
                elems.append(i)
            }
            var same = elems.count == segs.count
            var inside = true
            var pts = [NSPoint](repeating: .zero, count: 3)
            for (i, sg) in segs.enumerated() where same {
                _ = pts.withUnsafeMutableBufferPointer { path.element(at: elems[i], associatedPoints: $0.baseAddress) }
                // move / line: the point; curve: control 1, control 2, end; close: none
                let want: [NSPoint] = stride(from: 0, to: sg.nums.count, by: 2).map {
                    NSPoint(x: sg.nums[$0], y: sg.nums[$0 + 1])
                }
                for (k, p) in want.enumerated() {
                    if pts[k] != p { same = false }
                    if p.x < 0 || p.y < 0 || p.x > g.side || p.y > g.side { inside = false }
                }
            }
            if !same { say("marks: note glyph \(name): \(path.elementCount) path elements, \(elems.count) matched") }
            check(same && inside, "note glyph \(name): \(segs.count) segments parsed as exported, inside the box")
        }
        check(g.texts[0].hasSuffix("Z") && g.texts[1].hasSuffix("Z") && !g.texts[2].contains("Z"),
              "the body and the fold are closed, the lines are not")
        check(NoteIcon.segments("L 1 2") == nil && NoteIcon.segments("M 1") == nil && NoteIcon.segments("M 1 x") == nil
              && NoteIcon.path("M 0 0 Q 1 1") == nil, "a malformed path text is refused")
    }

    /// The note editor's modes through the controller (Shell.App.Note, leanpdf_marks_note_event):
    /// a new note opens in edit; Return saves and goes back to read-only; Return and ⌘Return do
    /// nothing read-only; a double click enters edit; ⌘Return inserts a newline; Escape discards
    /// the edits (back to read-only, the stored text shown); Escape on the window (the topmost
    /// transient) in edit only leaves edit; the Edit button; a click away saves and closes; a note
    /// with a text opens read-only; Delete deletes and closes; Escape, Cancel or the close button
    /// on a new note in edit discards it (D24).
    private static func noteModeChecks(_ mc: MarksController, _ tr: PageTransform, at v: CGPoint) {
        guard let m = mc.model else { return }
        func ev(_ e: Int32) { mc.noteEditor.report(e) }
        mc.addNote(at: v)
        guard let id = mc.noteOpen else {
            check(false, "modes: Add note opened no editor")
            return
        }
        check(mc.noteEditing && mc.noteEditor.isEditing && mc.noteMode == Int32(LEANPDF_NOTE_MODE_EDIT),
              "modes: a new note opens in edit")
        mc.noteEditor.text = "first"
        ev(Int32(LEANPDF_NOTE_EV_ENTER))
        check(m.find(id)?.text == "first" && mc.noteOpen == id && !mc.noteEditing && !mc.noteEditor.isEditing,
              "modes: Return saves and goes back to read-only")
        let depth = m.state.undo_depth
        ev(Int32(LEANPDF_NOTE_EV_ENTER))
        ev(Int32(LEANPDF_NOTE_EV_NEWLINE))
        check(!mc.noteEditing && mc.noteEditor.text == "first" && m.state.undo_depth == depth,
              "modes: Return and ⌘Return do nothing read-only")
        ev(Int32(LEANPDF_NOTE_EV_DOUBLE_CLICK))
        check(mc.noteEditing && mc.noteEditor.isEditing, "modes: a double click enters edit")
        mc.noteEditor.text = "first"
        ev(Int32(LEANPDF_NOTE_EV_NEWLINE))
        check(mc.noteEditing && mc.noteEditor.text.contains("\n") && mc.noteEditor.text.count == 6
              && m.find(id)?.text == "first",
              "modes: ⌘Return inserts a newline, nothing is saved (\(mc.noteEditor.text.debugDescription))")
        mc.noteEditor.text = "changed"
        ev(Int32(LEANPDF_NOTE_EV_ESCAPE))
        check(!mc.noteEditing && mc.noteOpen == id && mc.noteEditor.text == "first" && m.find(id)?.text == "first",
              "modes: Escape discards the edits and goes back to read-only")
        ev(Int32(LEANPDF_NOTE_EV_EDIT_BUTTON))
        check(mc.noteEditing, "modes: the Edit button enters edit")
        mc.noteEditor.text = "edited"
        check(mc.escape() && mc.noteOpen == id && !mc.noteEditing && mc.noteEditor.text == "first",
              "modes: Escape on the window in edit only leaves edit (the editor stays open)")
        ev(Int32(LEANPDF_NOTE_EV_DOUBLE_CLICK))
        mc.noteEditor.text = "second"
        ev(Int32(LEANPDF_NOTE_EV_CLICK_AWAY))
        check(mc.noteOpen == nil && m.find(id)?.text == "second" && !mc.noteEditor.isShown,
              "modes: a click away in edit saves and closes")
        mc.openNote(id)
        check(mc.noteOpen == id && !mc.noteEditing && mc.noteEditor.text == "second",
              "modes: a note with a text opens read-only, showing it")
        ev(Int32(LEANPDF_NOTE_EV_DELETE_BUTTON))
        check(mc.noteOpen == nil && m.find(id) == nil, "modes: Delete deletes the note and closes")
        // D24 (issue #9): an explicit cancellation of a new note in edit (Escape, Cancel, the
        // close button) discards it whatever was typed; nothing is saved.
        for (e, name) in [(LEANPDF_NOTE_EV_ESCAPE, "Escape"), (LEANPDF_NOTE_EV_CANCEL_BUTTON, "Cancel"),
                          (LEANPDF_NOTE_EV_CLOSE_BUTTON, "the close button")] {
            mc.addNote(at: v)
            guard let draft = mc.noteOpen, mc.noteEditing else {
                check(false, "modes: Add note opened no editor in edit (\(name))")
                continue
            }
            mc.noteEditor.text = "typed, then cancelled"
            ev(Int32(e))
            check(mc.noteOpen == nil && m.find(draft) == nil && mc.noteEditor.text.isEmpty,
                  "modes: \(name) on a new note in edit discards it")
        }
        _ = tr
    }

    /// Moving notes by dragging their icons through the pointer path (Store.moveNote): a drag
    /// moves a point note's point by the distance dragged, in one undo step, without opening its
    /// editor; a click on the icon opens it and moves nothing; a note on quads keeps its quads
    /// and moves only its icon (moved, with a leader line); undo puts it back, redo moves it
    /// again. Both stay for the save and reopen of savedChecks.
    private static func noteMoveChecks(_ mc: MarksController, _ pv: PageViewController, _ tr: PageTransform,
                                       vis: CGRect) {
        guard let m = mc.model, let q = tr.page(CGPoint(x: vis.midX, y: vis.maxY - 100)) else { return }
        _ = mc.escape()
        guard case .success(let pn) = m.addNote(page: 0, color: Int32(LEANPDF_COLOR_GREEN), text: "dragged",
                                                anchor: Int32(LEANPDF_ANCHOR_POINT),
                                                point: CGPoint(x: q.x, y: q.y), quads: []),
              let n0 = m.find(pn), let r0 = n0.rect, let p0 = n0.point else {
            check(false, "move: no note to drag")
            return
        }
        func centre(_ r: leanpdf_box) -> CGPoint { tr.view((r.llx + r.urx) / 2, (r.lly + r.ury) / 2) }
        func drag(from a: CGPoint, by d: CGVector) {
            mc.pointerDown(at: a, clicks: 1, shift: false)
            for k in 1...3 {
                mc.pointerDragged(at: CGPoint(x: a.x + d.dx * CGFloat(k) / 3, y: a.y + d.dy * CGFloat(k) / 3))
            }
            mc.pointerUp(at: CGPoint(x: a.x + d.dx, y: a.y + d.dy))
        }
        let a = centre(r0)
        let depth = m.state.undo_depth
        drag(from: a, by: CGVector(dx: 30, dy: 0))
        if let n1 = m.find(pn), let p1 = n1.point, let pa = tr.page(a), let pb = tr.page(CGPoint(x: a.x + 30, y: a.y)) {
            let dx = CGFloat(pb.x - pa.x), dy = CGFloat(pb.y - pa.y)
            check(near(p1.x - p0.x, dx, 1e-3) && near(p1.y - p0.y, dy, 1e-3) && m.state.undo_depth == depth + 1
                  && mc.noteOpen == nil && mc.markSel == pn && n1.state == Int32(LEANPDF_MARK_NEW),
                  "move: the drag moved the note by 30 pt in one undo step (\(p1.x - p0.x), \(p1.y - p0.y); expected \(dx), \(dy); undo \(depth) -> \(m.state.undo_depth)), no editor opened")
        } else {
            check(false, "move: the dragged note is gone")
        }
        // A click on the icon (within the click slop) opens the note and moves nothing.
        if let r1 = m.find(pn)?.rect {
            let c1 = centre(r1)
            let d1 = m.state.undo_depth
            mc.pointerDown(at: c1, clicks: 1, shift: false)
            mc.pointerDragged(at: CGPoint(x: c1.x + 1, y: c1.y))
            mc.pointerUp(at: CGPoint(x: c1.x + 1, y: c1.y))
            check(mc.noteOpen == pn && !mc.noteEditing && m.state.undo_depth == d1
                  && MarksModel.sameRect(m.find(pn)?.rect, r1),
                  "move: a click on the icon opens the note read-only and moves nothing")
            // Task 16.c2: a press on the open note's own icon is no click-away (the popover's
            // transient dismissal asks keepsNote); a press elsewhere is one. A second click on
            // the icon keeps the editor open, read-only.
            check(mc.keepsNote(at: c1) && !mc.keepsNote(at: CGPoint(x: vis.midX - 200, y: vis.maxY - 40)),
                  "icon: a press on the open note's icon keeps its editor, a press elsewhere does not")
            mc.pointerDown(at: c1, clicks: 1, shift: false)
            mc.pointerUp(at: c1)
            check(mc.noteOpen == pn && !mc.noteEditing && m.state.undo_depth == d1,
                  "icon: a second click on the open note's icon keeps it open, read-only")
            // A double click on the icon: the first click opens read-only, the second press
            // (clicks 2) edits it.
            mc.noteCloseWithoutSave(.cancel, shown: mc.noteEditor.text)
            mc.pointerDown(at: c1, clicks: 1, shift: false)
            mc.pointerUp(at: c1)
            let firstOpen = mc.noteOpen == pn && !mc.noteEditing
            mc.pointerDown(at: c1, clicks: 2, shift: false)
            mc.pointerUp(at: c1)
            check(firstOpen && mc.noteOpen == pn && mc.noteEditing && mc.noteEditor.isEditing
                  && m.find(pn)?.text == "dragged" && m.state.undo_depth == d1,
                  "icon: a double click on a note's icon opens it in edit")
            // A double click on the icon of a closed note (its first click lost) opens it in edit.
            mc.noteCloseWithoutSave(.cancel, shown: mc.noteEditor.text)
            mc.pointerDown(at: c1, clicks: 2, shift: false)
            mc.pointerUp(at: c1)
            check(mc.noteOpen == pn && mc.noteEditing && m.find(pn)?.text == "dragged",
                  "icon: a double click on a closed note's icon opens it in edit")
            mc.noteCloseWithoutSave(.cancel, shown: mc.noteEditor.text)
            check(mc.noteOpen == nil && m.find(pn)?.text == "dragged", "icon: the note closes unchanged")
        }
        // A note on quads: only its icon moves; its leader line.
        guard let qa = tr.page(CGPoint(x: vis.midX - 140, y: vis.maxY - 170)),
              let qb = tr.page(CGPoint(x: vis.midX - 80, y: vis.maxY - 160)) else { return }
        let box = leanpdf_box(llx: min(qa.x, qb.x), lly: min(qa.y, qb.y), urx: max(qa.x, qb.x), ury: max(qa.y, qb.y))
        guard case .success(let qn) = m.addNote(page: 0, color: Int32(LEANPDF_COLOR_PINK), text: "on quads",
                                                anchor: Int32(LEANPDF_ANCHOR_QUADS), point: nil, quads: [box]),
              let qr0 = m.find(qn)?.rect else {
            check(false, "move: no note on quads")
            return
        }
        check(m.find(qn)?.iconMoved == false && m.find(qn)?.leader != nil, "move: a new note on quads is unmoved")
        let d2 = m.state.undo_depth
        drag(from: centre(qr0), by: CGVector(dx: 0, dy: -40))
        if let n = m.find(qn), let qr = n.rect {
            check(n.iconMoved && n.quads.count == 1 && MarksModel.same(n.quads[0], box) && !MarksModel.same(qr, qr0)
                  && n.leader != nil && m.state.undo_depth == d2 + 1,
                  "move: the note on quads keeps its quads, its icon moved (leader line), one undo step")
        } else {
            check(false, "move: the note on quads is gone")
        }
        pv.canvas.needsDisplay = true
        mc.undoRedo(undo: true)
        check(m.find(qn)?.iconMoved == false && MarksModel.sameRect(m.find(qn)?.rect, qr0),
              "move: undo puts the icon back")
        mc.undoRedo(undo: false)
        check(m.find(qn)?.iconMoved == true, "move: redo moves it again")
        _ = mc.escape()
    }

    // MARK: free text

    private static func freeTextChecks(_ mc: MarksController, _ pv: PageViewController, _ tr: PageTransform,
                                       empty: CGPoint) {
        guard let m = mc.model else { return }
        mc.tool(Int32(LEANPDF_TOOL_TEXT.rawValue))
        check(mc.mode == LEANPDF_MODE_TEXT.rawValue && mc.pressedTool == LEANPDF_TOOL_TEXT.rawValue && mc.ui.ed_pop != 0,
              "Add text: the mode, its button and its pop-over")
        pv.text.updateCursor(at: empty)
        check(pv.text.cursor == LEANPDF_CURSOR_IBEAM.rawValue, "the Add text cursor is the I-beam")
        let at = CGPoint(x: empty.x - 120, y: empty.y - 60)
        mc.pointerDown(at: at, clicks: 1, shift: false)
        mc.pointerUp(at: at)
        check(mc.ftEdit != nil && !mc.freeText.isHidden, "a click places a text box")
        mc.freeTextString = "Boxed"
        mc.commitFreeText()
        guard let ft = m.list(0).last, ft.isFreeText else {
            check(false, "no free text after the commit")
            return
        }
        check(ft.text == "Boxed" && ft.size == mc.ui.ft_size && mc.markSel == ft.id, "free text added with the pop-over's size")
        if let p = tr.page(at), let pt = ft.point {
            check(near(pt.x, p.x, 1e-3) && near(pt.y, p.y, 1e-3), "the box's corner is at the click")
        }
        // Edit in place: a double click opens it with its text.
        guard let r = ft.rect else { return }
        let mid = tr.view((r.llx + r.urx) / 2, (r.lly + r.ury) / 2)
        mc.pointerDown(at: mid, clicks: 2, shift: false)
        mc.pointerUp(at: mid)
        check(mc.ftEdit?.id == ft.id && mc.freeTextString == "Boxed", "a double click edits the text box")
        mc.freeTextString = "Boxed 2"
        mc.commitFreeText()
        check(m.find(ft.id)?.text == "Boxed 2", "the edited text is stored")
        // Move by dragging: one translate on release.
        let depth = m.state.undo_depth
        mc.pointerDown(at: mid, clicks: 1, shift: false)
        check(mc.markSel == ft.id, "a press on the text box selects it (\(String(describing: mc.markSel)) at \(mid), box \(r))")
        mc.pointerDragged(at: CGPoint(x: mid.x + 15, y: mid.y))
        mc.pointerDragged(at: CGPoint(x: mid.x + 30, y: mid.y))
        mc.pointerUp(at: CGPoint(x: mid.x + 30, y: mid.y))
        // The page-space distance of 30 view points to the right (the page may be rotated).
        if let p0 = ft.point, let p1 = m.find(ft.id)?.point, let a = tr.page(mid),
           let b = tr.page(CGPoint(x: mid.x + 30, y: mid.y)) {
            let dx = CGFloat(b.x - a.x), dy = CGFloat(b.y - a.y)
            check(near(p1.x - p0.x, dx, 1e-3) && near(p1.y - p0.y, dy, 1e-3) && m.state.undo_depth == depth + 1,
                  "the drag moved the text box by 30 pt (\(p1.x - p0.x), \(p1.y - p0.y) page units, expected \(dx), \(dy); undo \(depth) -> \(m.state.undo_depth))")
        }
        // The Add text pop-over applies to the selected text box (D28, P0 (c)); a slider drag
        // (several steps) is one undo step.
        if let b0 = m.find(ft.id) {
            let d2 = m.state.undo_depth
            mc.slide(row: 1, value: b0.size + 2, ended: false)
            mc.slide(row: 1, value: b0.size + 4, ended: false)
            mc.slide(row: 1, value: b0.size + 5, ended: true)
            check(m.find(ft.id)?.size == b0.size + 5 && m.state.undo_depth == d2 + 1 && mc.markSel == ft.id,
                  "a font size drag changes the selected text box in one undo step")
            mc.undoRedo(undo: true)
            check(m.find(ft.id) == b0 && m.state.undo_depth == d2, "undo restores the font size")
            let c = penColour(2)
            mc.editorColor(c)
            check(rgb(m.find(ft.id)) == c && m.state.undo_depth == d2 + 1,
                  "a colour of the Add text pop-over recolours the selected text box")
            mc.undoRedo(undo: true)
            check(m.find(ft.id) == b0 && m.state.undo_depth == d2, "undo restores the text box's colour")
        }
        // An open text box takes both too.
        mc.pointerDown(at: at, clicks: 1, shift: false)
        mc.pointerUp(at: at)
        let open = mc.ftEdit != nil
        mc.editorColor(penColour(3))
        mc.slide(row: 1, value: 18, ended: true)
        check(open && mc.ftEdit?.rgb == penColour(3) && mc.ftEdit?.size == 18,
              "an open text box takes the pop-over's colour and size")
        _ = mc.escape()
        mc.tool(Int32(LEANPDF_TOOL_TEXT.rawValue))
        check(mc.mode == LEANPDF_MODE_SELECT.rawValue, "the Add text button again ends the mode")
    }

    // MARK: ink

    private static func inkChecks(_ mc: MarksController, _ pv: PageViewController, _ tr: PageTransform,
                                  at: CGPoint, dir: String) {
        guard let m = mc.model else { return }
        mc.tool(Int32(LEANPDF_TOOL_DRAW.rawValue))
        check(mc.mode == LEANPDF_MODE_DRAW.rawValue && mc.pressedTool == LEANPDF_TOOL_DRAW.rawValue, "Draw mode")
        pv.text.updateCursor(at: at)
        check(pv.text.cursor == LEANPDF_CURSOR_CROSSHAIR.rawValue, "the Draw cursor is the crosshair")
        let red: UInt32 = MarksPalette.editorColors.count > 1 ? MarksPalette.editorColors[1] : 0xD70022
        mc.editorColor(red)
        mc.slide(row: 1, value: 4, ended: true)
        func stroke(_ dy: CGFloat) {
            let p0 = CGPoint(x: at.x, y: at.y + dy)
            mc.pointerDown(at: p0, clicks: 1, shift: false)
            for i in 1...6 { mc.pointerDragged(at: CGPoint(x: p0.x + CGFloat(i) * 10, y: p0.y)) }
            mc.pointerUp(at: CGPoint(x: p0.x + 60, y: p0.y))
        }
        let depth = m.state.undo_depth
        stroke(0)
        guard let ink = m.list(0).last, ink.isInk else {
            check(false, "no drawing after a stroke")
            return
        }
        check(ink.strokes.count == 1 && ink.size == 4 && ink.opacity == mc.ui.ink_opacity && mc.inkSession == ink.id,
              "one stroke, the pop-over's thickness and opacity")
        stroke(12)
        check(m.find(ink.id)?.strokes.count == 2 && m.list(0).filter({ $0.isInk }).count == 1
              && m.state.undo_depth == depth + 2,
              "the second stroke joins the drawing (one undo step per stroke)")
        // Pixels: the stroke in the chosen colour.
        pv.canvas.needsDisplay = true
        if let rep = snapshot(pv.scrollView, scale: 2) {
            _ = writePNG(rep, "\(dir)/marks-ink-2x.png")
            let r = CGRect(x: at.x + 20, y: at.y - 1, width: 20, height: 2)
            if let c = meanRGB(rep, pv, r) {
                say(String(format: "marks: ink pixels mean r %.2f g %.2f b %.2f", c.r, c.g, c.b))
                check(c.r > 0.6 && c.g < 0.35 && c.b < 0.4, "the stroke's pixels are red")
            }
        }
        _ = mc.escape()
        check(mc.inkSession == nil && mc.mode == LEANPDF_MODE_DRAW.rawValue, "Escape ends the drawing session, the mode stays")
        stroke(30)
        check(m.list(0).filter({ $0.isInk }).count == 2, "after Escape a stroke starts a new drawing")
        penChecks(mc, m, oldest: ink.id, at: at)
        mc.tool(Int32(LEANPDF_TOOL_SELECT.rawValue))
    }

    // MARK: the pen (task 28.4, D28 (1))

    /// Colour `i` of the Add text / Draw pop-over.
    private static func penColour(_ i: Int) -> UInt32 {
        let cs = MarksPalette.editorColors
        return cs[i % cs.count]
    }

    private static func rgb(_ mk: Mark?) -> UInt32? {
        mk.map { UInt32($0.rgb.r) << 16 | UInt32($0.rgb.g) << 8 | UInt32($0.rgb.b) }
    }

    /// Runs `act`, a change in the Draw pop-over: the pen changes; every mark, the selection (a
    /// drawing), the undo and redo depths and the unsaved state stay as they were.
    private static func penChange(_ mc: MarksController, _ m: MarksModel, _ what: String, _ act: () -> Void) {
        func pen() -> [UInt32] { [mc.ui.ink_rgb, mc.ui.ink_thick, mc.ui.ink_opacity] }
        let marks = m.listAll(), sel = mc.markSel, st = m.state, p0 = pen()
        act()
        let s1 = m.state
        check(pen() != p0, "pen, \(what): the pop-over sets the pen")
        check(m.listAll() == marks, "pen, \(what): every mark stays as it was")
        check(sel != nil && mc.markSel == sel && mc.selectedMark?.isInk == true,
              "pen, \(what): the drawing stays selected")
        check(s1.undo_depth == st.undo_depth && s1.redo_depth == st.redo_depth && s1.dirty == st.dirty,
              "pen, \(what): no undo step (undo \(st.undo_depth) -> \(s1.undo_depth))")
    }

    /// Draws a stroke at view point `v`: with `joins`, it joins the last mark; else it is a mark
    /// of its own with the pen's settings. The other marks stay; one undo step.
    private static func penStroke(_ mc: MarksController, _ m: MarksModel, _ what: String, at v: CGPoint,
                                  joins: Bool = false) {
        let old = m.listAll(), depth = m.state.undo_depth
        mc.pointerDown(at: v, clicks: 1, shift: false)
        for i in 1...6 { mc.pointerDragged(at: CGPoint(x: v.x + CGFloat(i) * 10, y: v.y)) }
        mc.pointerUp(at: CGPoint(x: v.x + 60, y: v.y))
        let new = m.listAll()
        let kept = joins ? Array(old.dropLast()) : old
        guard let mk = new.last, mk.isInk, new.count == kept.count + 1 else {
            check(false, "pen, \(what): \(joins ? "the stroke joins the drawing" : "the stroke is a mark of its own") "
                  + "(\(old.count) -> \(new.count) marks)")
            return
        }
        let id = joins ? old.last?.id : mk.id
        check(mk.id == id && mk.strokes.count == (joins ? (old.last?.strokes.count ?? 0) + 1 : 1),
              "pen, \(what): \(joins ? "the stroke joins the drawing" : "the stroke is a mark of its own")")
        check(rgb(mk) == mc.ui.ink_rgb && mk.size == mc.ui.ink_thick && mk.opacity == mc.ui.ink_opacity
              && mc.markSel == mk.id && mc.inkSession == mk.id,
              "pen, \(what): the stroke's drawing has the pen's settings and is selected")
        check(Array(new.dropLast()) == kept && m.state.undo_depth == depth + 1,
              "pen, \(what): the other marks stay, one undo step")
    }

    /// Selects the drawing `id` by a click at view point `v` on it with Draw off, then Draw on.
    private static func penSelect(_ mc: MarksController, _ what: String, _ id: UInt64, at v: CGPoint) {
        mc.tool(Int32(LEANPDF_TOOL_SELECT.rawValue))
        _ = mc.escape()
        mc.pointerDown(at: v, clicks: 1, shift: false)
        mc.pointerUp(at: v)
        mc.tool(Int32(LEANPDF_TOOL_DRAW.rawValue))
        check(mc.markSel == id && mc.mode == LEANPDF_MODE_DRAW.rawValue, "pen, \(what): selected, Draw on")
    }

    /// The Draw pop-over sets the pen for later strokes and never changes a drawing: after a
    /// stroke, after Draw off and on, with an older drawing selected (savedChecks: with one saved
    /// in the file). Called in Draw mode, the session's drawing just below `at`, where `oldest`
    /// has its first stroke; the new drawings go up the page from there.
    private static func penChecks(_ mc: MarksController, _ m: MarksModel, oldest: UInt64, at: CGPoint) {
        func up(_ k: Int) -> CGPoint { CGPoint(x: at.x, y: at.y - 8 - 22 * CGFloat(k)) }
        // Below the session's drawing, so that its box does not cover the oldest one (a click takes
        // the topmost box).
        penStroke(mc, m, "same settings", at: CGPoint(x: at.x, y: at.y + 42), joins: true)
        penChange(mc, m, "colour") { mc.editorColor(penColour(2)) }
        penStroke(mc, m, "colour", at: up(1))
        penChange(mc, m, "thickness") {
            mc.slide(row: 1, value: 6, ended: false)
            mc.slide(row: 1, value: 8, ended: false)
            mc.slide(row: 1, value: 9, ended: true)
        }
        penStroke(mc, m, "thickness", at: up(2))
        penChange(mc, m, "opacity") {
            mc.slide(row: 2, value: 80, ended: false)
            mc.slide(row: 2, value: 50, ended: true)
        }
        penStroke(mc, m, "opacity", at: up(3))
        penStroke(mc, m, "opacity, again", at: up(4), joins: true)
        // Draw off and on: the last drawing is still selected.
        mc.tool(Int32(LEANPDF_TOOL_DRAW.rawValue))
        check(mc.mode == LEANPDF_MODE_SELECT.rawValue, "the Draw button again ends the mode")
        mc.tool(Int32(LEANPDF_TOOL_DRAW.rawValue))
        penChange(mc, m, "Draw off and on") {
            mc.editorColor(penColour(3))
            mc.slide(row: 1, value: 3, ended: true)
            mc.slide(row: 2, value: 100, ended: true)
        }
        penStroke(mc, m, "Draw off and on", at: up(5))
        // An older drawing selected.
        penSelect(mc, "older drawing", oldest, at: CGPoint(x: at.x + 30, y: at.y))
        penChange(mc, m, "older drawing") {
            mc.editorColor(penColour(4))
            mc.slide(row: 1, value: 6, ended: true)
            mc.slide(row: 2, value: 75, ended: true)
        }
        penStroke(mc, m, "older drawing", at: up(6))
        say("marks: pen: \(m.listAll().filter(\.isInk).count) drawings after the pen checks")
    }

    // MARK: undo / redo

    private static func undoChecks(_ mc: MarksController, _ m: MarksModel) {
        let all = m.listAll()
        let st = m.state
        say("marks: \(all.count) marks, undo depth \(st.undo_depth), pending \(st.pending)")
        var n = 0
        while m.state.can_undo != 0 && n < 200 {
            mc.undoRedo(undo: true)
            n += 1
        }
        let clean = m.state
        check(clean.dirty == 0 && m.listAll().isEmpty && clean.can_redo != 0,
              "undo all: clean, no marks (\(m.listAll().count)), redo possible")
        var k = 0
        while m.state.can_redo != 0 && k < 200 {
            mc.undoRedo(undo: false)
            k += 1
        }
        check(k == n && m.listAll() == all && m.state.dirty != 0, "redo all restores every mark (\(k) of \(n) steps)")
    }

    // MARK: saved marks (a file written by leanpdf_marks_save_build, reopened)

    /// Writes the store with leanpdf_marks_save_build to `out` and opens the file; nil (and a
    /// failed check) when that fails.
    private static func savedCopy(_ m: MarksModel, _ out: String) -> Document? {
        var r = leanpdf_save_result()
        var err: UnsafeMutablePointer<CChar>? = nil
        var seed = [UInt8](repeating: 7, count: 64)
        let rc = leanpdf_marks_save_build(m.handle, &seed, seed.count, "D:20261124120000Z", 0, &r, &err)
        guard rc == Int32(LEANPDF_SAVE_OK), let bytes = r.bytes else {
            check(false, "save build: \(rc) \(Core.take(err) ?? "")")
            return nil
        }
        if let err { free(err) }
        let data = Data(bytes: bytes, count: r.size)
        leanpdf_free_save_result(&r)
        guard (try? data.write(to: URL(fileURLWithPath: out))) != nil else {
            check(false, "write \(out)")
            return nil
        }
        do {
            return try Document(url: URL(fileURLWithPath: out))
        } catch {
            check(false, "reopen \(out): \(error.message)")
            return nil
        }
    }

    private static func savedChecks(_ mc: MarksController, _ pv: PageViewController, _ doc: Document, dir: String) {
        guard let m = mc.model else { return }
        let count = m.listAll().count
        // The notes' places (task 16.5: moved notes survive Save and reopen).
        let places = m.listAll().filter(\.isNote).map { ($0.text, $0.rect, $0.iconMoved) }
        guard let saved = savedCopy(m, "\(dir)/marks-saved.pdf") else { return }
        pv.show(saved)
        waitRenders(pv)
        guard let m2 = mc.model else {
            check(false, "no store for the saved file")
            return
        }
        let ms = m2.listAll()
        say("marks: saved file: \(ms.count) marks listed, states \(Set(ms.map(\.state)))")
        check(ms.count == count && ms.allSatisfy({ $0.state == Int32(LEANPDF_MARK_SAVED) }) && m2.state.dirty == 0,
              "the saved file's \(count) marks are listed as saved (\(ms.count))")
        let back = ms.filter(\.isNote)
        let kept = places.allSatisfy { (text, rect, moved) in
            back.contains { n in
                guard n.text == text, n.iconMoved == moved, let a = n.rect, let b = rect else { return false }
                return abs(a.llx - b.llx) < 1e-3 && abs(a.lly - b.lly) < 1e-3 && abs(a.urx - b.urx) < 1e-3
                    && abs(a.ury - b.ury) < 1e-3
            }
        }
        check(kept && places.contains { $0.2 },
              "the notes reopen at their places, a moved note's icon moved (\(places.count) notes)")
        if let h = ms.first(where: { $0.isHighlight }) {
            _ = m2.recolor(h.id, Int32(LEANPDF_COLOR_PINK))
            check(m2.find(h.id)?.state == Int32(LEANPDF_MARK_SAVED_CHANGED) && mc.dirty,
                  "a recoloured saved highlight is saved-changed, the document dirty")
            mc.undoRedo(undo: true)
            check(!mc.dirty, "undo back to the file's state is clean")
        }
        // The pen never changes a drawing saved in the file (D28 (1)).
        if let ink = ms.first(where: { $0.isInk && $0.page == 0 }), let s = ink.strokes.first, !s.isEmpty,
           let tr = pv.canvas.transform(ofPage: 0) {
            let p = s[s.count / 2]
            let v = tr.view(Double(p.x), Double(p.y))
            penSelect(mc, "saved drawing", ink.id, at: v)
            penChange(mc, m2, "saved drawing") {
                mc.editorColor(penColour(5))
                mc.slide(row: 1, value: 2, ended: true)
                mc.slide(row: 2, value: 50, ended: true)
            }
            penStroke(mc, m2, "saved drawing", at: CGPoint(x: v.x + 90, y: v.y))
            mc.undoRedo(undo: true)
            check(m2.listAll() == ms && !mc.dirty, "pen, saved drawing: undo of the stroke leaves the file's marks, clean")
            mc.tool(Int32(LEANPDF_TOOL_SELECT.rawValue))
        } else {
            check(false, "pen: no saved drawing on page 1")
        }
        deleteKeyChecks(mc, m2, pv, saved, "saved marks", highlight: ms.contains(where: \.isHighlight))
        check(m2.listAll() == ms && !mc.dirty, "delete keys, saved marks: undone, the file's marks, clean")
        pv.show(doc)
        waitRenders(pv)
    }

    // MARK: the delete keys (task 28.5, D28 (2))

    /// Selects mark `mk` by a click's path (the topmost mark under a point of it); false when other
    /// marks cover it.
    private static func select(_ mc: MarksController, _ mk: Mark) -> Bool {
        var at = mk.quads.map { centreOf($0) }
        if let r = mk.rect { at.append(centreOf(r)) }
        for s in mk.strokes { at += s.map { CGPoint(x: Double($0.x), y: Double($0.y)) } }
        return at.contains { mc.selectMark(page: mk.page, at: $0, openIt: false) && mc.markSel == mk.id }
    }

    /// ⌫ and fn+⌫ sent to the views' `keyDown`, on the marks as they are (undone after each step):
    /// the page view's delete the selected mark of each kind; with a note's editor open read-only
    /// they delete that note, from its text view and from the page view (also with another mark
    /// selected); in the note's edit mode and in the free-text box they edit the text.
    private static func deleteKeyChecks(_ mc: MarksController, _ m: MarksModel, _ pv: PageViewController,
                                        _ doc: Document, _ what: String, highlight: Bool) {
        _ = mc.escape()
        // As DocumentWindowController.run: an enabled command runs. A key never goes on to
        // super.keyDown here (it would beep).
        var commands = 0
        pv.canvas.onKeyCommand = { cmd in
            let on = Chrome.states(DocumentWindowController.context(pdf: doc, pages: pv))?.commandEnabled[cmd] ?? false
            if on, DocumentWindowController.perform(cmd, pages: pv) { commands += 1 }
            return true
        }
        defer { pv.canvas.onKeyCommand = nil }
        let all = m.listAll()
        func undone(_ name: String) {
            mc.undoRedo(undo: true)
            check(m.listAll() == all, "\(name): undo restores the marks")
        }
        var done = 0
        let kinds: [(String, (Mark) -> Bool)] = [("highlight", \.isHighlight), ("note", \.isNote),
                                                 ("free text", \.isFreeText), ("drawing", \.isInk)]
        for (kind, isKind) in kinds where kind != "highlight" || highlight {
            for (k, ev) in deleteKeys {
                let name = "\(k), \(what), \(kind)"
                guard let mk = all.first(where: { isKind($0) && select(mc, $0) }) else {
                    check(false, "\(name): no mark to select")
                    continue
                }
                let depth = m.state.undo_depth
                pv.canvas.keyDown(with: ev)
                check(m.find(mk.id) == nil && mc.markSel == nil && m.state.undo_depth == depth + 1,
                      "\(name): the selected mark is deleted in one undo step")
                undone(name)
                done += 1
            }
        }
        _ = mc.escape()
        let before = commands
        for (k, ev) in deleteKeys {
            pv.canvas.keyDown(with: ev)
            check(m.listAll() == all && commands == before, "\(k), \(what): nothing happens with no mark selected")
        }

        // A note's editor.
        guard let note = all.last(where: { $0.isNote && !$0.isComment && !$0.text.isEmpty }),
              let other = all.first(where: { !$0.isNote && select(mc, $0) }) else {
            check(false, "delete keys, \(what): no note with a text and another mark")
            return
        }
        for (k, ev) in deleteKeys {
            let name = "\(k), \(what), open note"
            mc.openNote(note.id)
            check(mc.noteOpen == note.id && !mc.noteEditing, "\(name): opened read-only")
            mc.noteEditor.textView.keyDown(with: ev)
            check(m.find(note.id) == nil && mc.noteOpen == nil, "\(name): its text view's key deletes it")
            undone(name)
            mc.openNote(note.id)
            check(select(mc, other), "\(name): another mark selected")
            pv.canvas.keyDown(with: ev)
            check(m.find(note.id) == nil && mc.noteOpen == nil && m.find(other.id) != nil,
                  "\(name): the page view's key deletes the note, not the selected mark")
            undone(name)
            done += 2
        }
        // The repeats of a held key delete nothing: one press, one mark.
        for (k, ev) in deleteKeys(held: true) {
            mc.openNote(note.id)
            check(select(mc, other), "\(k) held, \(what): another mark selected")
            mc.noteEditor.textView.keyDown(with: ev)
            pv.canvas.keyDown(with: ev)
            check(m.listAll() == all && mc.noteOpen == note.id, "\(k) held, \(what), open note: a repeat deletes nothing")
            _ = mc.escape()
            check(select(mc, other), "\(k) held, \(what): a mark selected")
            pv.canvas.keyDown(with: ev)
            check(m.listAll() == all, "\(k) held, \(what), selected mark: a repeat deletes nothing")
        }
        _ = mc.escape()
        let depth = m.state.undo_depth
        mc.openNote(note.id)
        mc.noteEvent(Int32(LEANPDF_NOTE_EV_EDIT_BUTTON))
        _ = select(mc, other)
        for (k, ev) in deleteKeys {
            pv.canvas.keyDown(with: ev)
            check(mc.noteEditing && mc.noteOpen == note.id && m.listAll() == all,
                  "\(k), \(what), note in edit mode: the page view's key deletes no mark")
        }
        let noteText = mc.noteEditor.textView
        editKeys("\(what), note in edit mode", noteText)
        check(mc.noteEditing && mc.noteOpen == note.id && m.listAll() == all && m.state.undo_depth == depth,
              "delete keys, \(what), note in edit mode: no mark changes")
        mc.noteEvent(Int32(LEANPDF_NOTE_EV_ESCAPE))
        _ = mc.escape()

        // The free-text box, open on a text box of the page (selected, as after a double click).
        if let ft = all.first(where: { $0.isFreeText && select(mc, $0) }), let p = ft.point {
            mc.ftOpen(id: ft.id, page: ft.page, pos: p, text: ft.text, size: ft.size, rgb: rgb(ft) ?? 0)
            editKeys("\(what), free-text box", mc.freeText.textView)
            check(mc.ftEdit?.id == ft.id && m.listAll() == all && m.state.undo_depth == depth,
                  "delete keys, \(what), free-text box: no mark changes")
            mc.freeTextString = ft.text
            _ = mc.escape()
        } else {
            check(false, "delete keys, \(what): no free text to edit")
        }
        check(m.listAll() == all, "delete keys, \(what): the marks are as before")
        say("marks: delete keys, \(what): \(done) deletions undone; the note's edit mode and the free-text box edit")
    }

    /// The delete keys edit the text of `view`: with the caret in "abcd" after b, ⌫ takes b and fn+⌫ c.
    private static func editKeys(_ what: String, _ view: NSTextView) {
        view.string = "abcd"
        view.setSelectedRange(NSRange(location: 2, length: 0))
        for (k, want) in zip(deleteKeys, ["acd", "ad"]) {
            view.keyDown(with: k.event)
            check(view.string == want, "\(k.name), \(what): the text is “\(view.string)”, expected “\(want)”")
        }
    }
}
