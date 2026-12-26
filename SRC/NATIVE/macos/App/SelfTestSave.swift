// SelfTestSave.swift — the self-test's checks of task 11.3e2 (Save + XFDF parity): on a copy of
// the input in the self-test's directory (never next to the goldens), Save through the real
// SaveController with scripted dialogs (no alert or panel is ever shown headless): the
// first-overwrite question, the written file (the original bytes a prefix, C7), the reopen
// listing the marks as saved and keeping view mode, zoom, rotation and page (9.r8); a second
// save appending without a question; deleting a saved highlight: the preview (Save.preview)
// no longer shows it (pixels) and the save carries the revision-retention note; an encrypted
// file saved with a fresh seed (and refused without one), the RC4 note; the changed-on-disk
// check (Cancel, and Save As… to another file); the unsaved-marks question's Cancel / Don't
// Save / Save paths and a failed save aborting the close; XFDF export, import (one undo step,
// already present on a second import), a malformed file refused with the store unchanged, and
// the export refused onto a folder. Task 11.3f: the thumbnails follow the preview (rendered from
// it while a saved mark is deleted, from the file again after the undo). Task 28.13: files dropped
// on the window and on the Dock icon (dropToOpen, a stand-in for the drag on a private pasteboard).
// Plan.md §4 S8/C7, §6 Phases 9–12; SRC/DOC/macos-design.md §3 ("Save stays in the GUI process").

import AppKit
import LeanPdfC
import UniformTypeIdentifiers

/// The self-test's answers to the save flow's questions and panels, in order.
@MainActor final class ScriptedDialogs: SaveDialogs {
    /// Keys for `choose` and "yes"/"no" for `yesNo` (none left: Cancel / No).
    var answers: [String] = []
    var saveURLs: [URL?] = []
    var openURLs: [URL?] = []
    /// Takes the answer of the next `choose` later, instead of answering at once (task 29.12b).
    var held: ((@escaping (String) -> Void) -> Void)?
    /// What was asked: title, message and button keys.
    private(set) var asked: [(title: String, message: String, keys: [String])] = []

    func choose(_ title: String, _ message: String, buttons: [DialogButton], dflt: String,
                done: @escaping @MainActor (String) -> Void) {
        asked.append((title, message, buttons.map(\.key)))
        if let h = held {
            held = nil
            h { done($0) }
            return
        }
        done(answers.isEmpty ? "cancel" : answers.removeFirst())
    }

    func yesNo(_ title: String, _ message: String, done: @escaping @MainActor (Bool) -> Void) {
        asked.append((title, message, ["no", "yes"]))
        done((answers.isEmpty ? "no" : answers.removeFirst()) == "yes")
    }

    func saveURL(_ title: String, directory: URL, name: String, type: UTType,
                 done: @escaping @MainActor (URL?) -> Void) {
        asked.append((title, name, []))
        done(saveURLs.isEmpty ? nil : saveURLs.removeFirst())
    }

    func openURL(_ title: String, directory: URL, type: UTType, done: @escaping @MainActor (URL?) -> Void) {
        asked.append((title, "", []))
        done(openURLs.isEmpty ? nil : openURLs.removeFirst())
    }
}

/// The self-test's window stand-in: the page view and its document; the reopen after a save as
/// the window controller does it (keeping the view and the layers).
@MainActor final class SelfTestSaveHost: SaveHost {
    let pages: PageViewController
    var pdf: Document?
    private(set) var reopens = 0

    init(pages: PageViewController) { self.pages = pages }

    func open(_ url: URL) -> Bool {
        guard let d = try? Document(url: url) else { return false }
        pdf = d
        pages.show(d)
        return true
    }

    func reopenAfterSave(_ url: URL, keep: KeptView?, done: @escaping @MainActor (Bool) -> Void) {
        _ = Document.open(url) { [weak self] r in
            guard let self, case .success(let d)? = r else { done(false); return }
            if keep != nil { d.layers = self.pdf?.layers }
            self.pdf = d
            self.pages.show(d, keep: keep)
            self.reopens += 1
            done(true)
        }
    }

    func dropOpening() {}
    func questionsOver() {}
}

extension SelfTest {
    /// Waits for the save, export or import that runs, if any (task 29.12b: in the background).
    static func settle(_ s: SaveController) {
        pump(limit: 120) { s.busy == nil && !s.asking }
        check(s.busy == nil && !s.asking, "a save or XFDF command, or what followed a question, did not end: \(s.busy ?? "")")
    }

    /// Waits for the save and the open that run in a window, if any.
    static func settle(_ wc: DocumentWindowController) {
        settle(wc.saver)
        pump(limit: 60) { wc.opening == nil }
        check(wc.opening == nil, "an open did not end: \(wc.opening?.lastPathComponent ?? "")")
    }

    /// Opens `path` in the window without a question.
    static func reopen(_ wc: DocumentWindowController, _ path: String) {
        wc.reopenAfterSave(URL(fileURLWithPath: path), keep: nil) { _ in }
        settle(wc)
    }

    /// The mean colour of a canvas rectangle in a 2x snapshot of the scroll view.
    private static func meanColor(_ pv: PageViewController, _ r: CGRect) -> (r: CGFloat, g: CGFloat, b: CGFloat)? {
        guard r.minX.isFinite, r.minY.isFinite, r.maxX.isFinite, r.maxY.isFinite, abs(r.minX) < 1e6, abs(r.maxX) < 1e6,
              abs(r.minY) < 1e6, abs(r.maxY) < 1e6, let rep = snapshot(pv.scrollView, scale: 2) else { return nil }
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

    /// The pixels of a thumbnail (to compare two renders).
    private static func thumbBytes(_ img: CGImage?) -> Data? {
        guard let img, let d = img.dataProvider?.data else { return nil }
        return d as Data
    }

    static func fileBytes(_ path: String) -> Data { FileManager.default.contents(atPath: path) ?? Data() }

    /// Waits for the preview of the store's current state and for the renders it asked for.
    private static func waitPreview(_ pv: PageViewController) {
        guard let m = pv.marks.model else { return }
        pump(limit: 60) { pv.marks.preview.isCurrent(m) && !pv.marks.preview.busy }
        waitRenders(pv)
    }

    /// Task 11.3e2 (see the file's comment). `path` the input; everything is written into `dir`.
    static func saveParity(_ pv: PageViewController, dir: String, path: String) {
        let sdir = "\(dir)/save"
        try? FileManager.default.removeItem(atPath: sdir)
        try? FileManager.default.createDirectory(atPath: sdir, withIntermediateDirectories: true)
        let copy = "\(sdir)/copy.pdf"
        guard (try? FileManager.default.copyItem(atPath: path, toPath: copy)) != nil else {
            check(false, "save: copy the input to \(copy)")
            return
        }
        let original = fileBytes(copy)
        let host = SelfTestSaveHost(pages: pv)
        let dialogs = ScriptedDialogs()
        let saver = SaveController(dialogs: dialogs)
        saver.host = host
        pv.canvas.scaleOverride = 2
        guard host.open(URL(fileURLWithPath: copy)), let doc0 = host.pdf, let m0 = pv.marks.model else {
            check(false, "save: open the copy")
            return
        }
        waitRenders(pv)
        check(Commands.implemented.isSuperset(of: [LEANPDF_CMD_SAVE, LEANPDF_CMD_SAVE_AS, LEANPDF_CMD_IMPORT_XFDF,
                                                   LEANPDF_CMD_EXPORT_XFDF].map(Commands.id)),
              "Save, Save As, Import and Export XFDF are implemented")
        let n = doc0.pageCount
        let saved0 = m0.state.mark_count
        say("save: \(URL(fileURLWithPath: path).lastPathComponent), \(n) pages, \(saved0) saved marks, encrypted \(doc0.encrypted)")

        // A view to keep: 150 %, page-at-a-time scrolling when there are pages enough,
        // turned once, on the last page but at most the second.
        pv.setZoom(ZoomModel.percent(150))
        if n > 2 {
            pv.setModes(ViewModes(scroll: LEANPDF_SCROLL_PAGE.rawValue, spread: LEANPDF_SPREAD_NONE.rawValue))
        }
        pv.rotate(clockwise: true)
        let page = min(1, n - 1)
        pv.goTo(page)
        waitRenders(pv)
        guard let keep = pv.keptView, let t = pv.canvas.transform(ofPage: page),
              let pr = pv.canvas.rect(ofPage: page) else {
            check(false, "save: page \(page + 1) not laid out")
            return
        }
        // A band of the page in view (page space), for a red highlight; a point for a note.
        let vis = pr.intersection(pv.canvas.visibleRect)
        say("save: page \(page + 1) at \(pr), visible part \(vis)")
        guard !vis.isNull, vis.width > 40, vis.height > 80 else {
            check(false, "save: page \(page + 1) is not in view (\(vis))")
            return
        }
        let a = CGPoint(x: vis.minX + vis.width * 0.25, y: vis.minY + vis.height * 0.2)
        let b = CGPoint(x: vis.minX + vis.width * 0.75, y: vis.minY + vis.height * 0.2 + 30)
        guard let pa = t.page(a), let pb = t.page(b) else { check(false, "save: page points"); return }
        let band = leanpdf_box(llx: min(pa.x, pb.x), lly: min(pa.y, pb.y), urx: max(pa.x, pb.x), ury: max(pa.y, pb.y))
        let notePt = t.page(CGPoint(x: vis.midX, y: vis.minY + vis.height * 0.6)).map { CGPoint(x: $0.x, y: $0.y) }
        func bandRect() -> CGRect? { pv.canvas.transform(ofPage: page).map { $0.rect(band) } }
        let m0Before = bandRect().flatMap { meanColor(pv, $0) }

        // 1. The first Save asks Overwrite / Save As… / Cancel; Cancel writes nothing.
        guard case .success(let hl) = m0.addHighlight(page: page, color: Int32(LEANPDF_COLOR_RED), quads: [band]),
              case .success = m0.addNote(page: page, color: Int32(LEANPDF_COLOR_YELLOW), text: "self-test note",
                                         anchor: Int32(LEANPDF_ANCHOR_POINT), point: notePt, quads: []) else {
            check(false, "save: add a highlight and a note")
            return
        }
        var result: Bool? = nil
        dialogs.answers = ["cancel"]
        saver.save { result = $0 }
        settle(saver)
        check(result == false && fileBytes(copy) == original && pv.marks.dirty,
              "Cancel at the first overwrite writes nothing")
        check(dialogs.asked.last?.title == "Save" && dialogs.asked.last?.keys == ["saveas", "cancel", "overwrite"],
              "the first overwrite asks Overwrite / Save As… / Cancel: \(dialogs.asked.last.map { "\($0.title) \($0.keys)" } ?? "nothing")")
        check(dialogs.asked.last?.message.contains("Save 2 new or changed mark(s) into copy.pdf?") == true,
              "the overwrite question's text")

        // 2. Overwrite: the file grows by an incremental update, reopened with the marks saved.
        dialogs.answers = ["overwrite"]
        result = nil
        saver.save { result = $0 }
        settle(saver)
        let first = fileBytes(copy)
        check(result == true, "Save into the opened file")
        check(first.count > original.count && first.prefix(original.count) == original,
              "the original bytes are a prefix of the saved file (C7): \(original.count) -> \(first.count)")
        check(host.reopens == 1 && host.pdf !== doc0, "the saved file was reopened")
        guard let m1 = pv.marks.model else { check(false, "save: no store after the reopen"); return }
        let all1 = m1.listAll()
        check(all1.count == Int(saved0) + 2 && all1.allSatisfy(\.isSaved) && m1.state.dirty == 0,
              "after Save the marks are listed as saved (\(all1.count))")
        if let k = pv.keptView {
            check(k.modes == keep.modes && k.zoom.kind == keep.zoom.kind && k.zoom.pct == keep.zoom.pct && k.rotation == keep.rotation && k.page == keep.page,
                  "the reopen keeps mode, zoom, rotation and page (\(k.page + 1), \(k.rotation)°)")
        }
        let st1 = saver.lastStatus
        say("save: \(st1)")
        check(st1.hasPrefix("saved 2 new, changed or deleted mark(s) as an incremental update") &&
              st1.contains("the original bytes unchanged at its start"), "the saved status")
        // Task 17.8: the Files Touched log (a Swift-side log) lists the open and the save of the
        // copy, opened then saved, and its window shows one line per entry.
        let touched = FilesTouched.entries
        let openedAt = touched.firstIndex { $0.kind == .opened && SaveController.samePath($0.path, copy) }
        let savedAt = touched.lastIndex { $0.kind == .saved && SaveController.samePath($0.path, copy) }
        if let o = openedAt, let s = savedAt {
            check(o < s, "files touched: the copy opened (\(o + 1)) before it was saved (\(s + 1))")
        } else {
            check(false, "files touched: the open and the save of copy.pdf are logged (\(touched.count) entries)")
        }
        check(FilesTouched.lines().count == touched.count && FilesTouchedWindow.text().contains("copy.pdf"),
              "files touched: the window lists every entry")
        say("files touched: \(touched.count) entries after the first save")
        if doc0.encrypted {
            let rc4 = path.contains("rc4")
            check(st1.contains("legacy RC4") == rc4, "the RC4 note \(rc4 ? "shown" : "absent")")
        }
        waitRenders(pv)
        let m1Saved = bandRect().flatMap { meanColor(pv, $0) }

        // 3. A second save appends again, without a question (this session wrote the file).
        let asked = dialogs.asked.count
        _ = m1.addNote(page: page, color: Int32(LEANPDF_COLOR_BLUE), text: "second",
                       anchor: Int32(LEANPDF_ANCHOR_POINT), point: notePt.map { CGPoint(x: $0.x + 20, y: $0.y) }, quads: [])
        result = nil
        saver.save { result = $0 }
        settle(saver)
        let second = fileBytes(copy)
        check(result == true && dialogs.asked.count == asked, "the second Save asks nothing")
        check(second.count > first.count && second.prefix(first.count) == first, "the second save appends")

        // 4. Delete the saved highlight: the preview no longer shows it; Save notes the retention.
        guard let m2 = pv.marks.model else { return }
        // Task 11.3f: a sidebar next to the page view, its thumbnails shown.
        let side = SidebarViewController()
        side.view.frame = NSRect(x: 0, y: 0, width: 220, height: 600)
        side.show(host.pdf, pages: pv)
        // The page mode's panel is chosen once the panels' content is there: wait for it first.
        pump(limit: 30) { side.pending == 0 }
        let th = side.thumbnails
        th.scaleOverride = 2
        side.isShown = true
        side.showPanel(LEANPDF_PANEL_THUMBNAILS)
        th.frame = NSRect(x: 0, y: 0, width: 220, height: 560)
        th.scroll.frame = th.bounds
        th.collection.layoutSubtreeIfNeeded()
        let clip = th.scroll.contentView
        if let f = th.itemFrame(page) {
            clip.scroll(to: NSPoint(x: 0, y: max(0, f.minY - 8)))
            th.scroll.reflectScrolledClipView(clip)
        }
        th.updateRenders()
        pump(limit: 60) { th.inflight.isEmpty && th.images[page] != nil }
        let thumbWith = thumbBytes(th.images[page])
        let changesBefore = th.sourceChanges
        let builtBefore = pv.marks.preview.built
        check(m2.delete(hl) == nil, "delete the saved highlight")
        waitPreview(pv)
        check(pv.marks.preview.built > builtBefore && pv.canvas.renderSource != nil,
              "the pages are rendered from the preview after deleting a saved mark")
        check(th.renderSource != nil && th.renderSource === pv.canvas.renderSource && th.sourceChanges > changesBefore,
              "the thumbnails are rendered from the same preview (task 11.3f)")
        pump(limit: 60) { th.inflight.isEmpty && th.images[page] != nil }
        let thumbWithout = thumbBytes(th.images[page])
        check(thumbWith != nil && thumbWithout != nil && thumbWith != thumbWithout,
              "page \(page + 1)'s thumbnail changes when its saved highlight is deleted")
        let m2Deleted = bandRect().flatMap { meanColor(pv, $0) }
        if let before = m0Before, let withHl = m1Saved, let after = m2Deleted {
            say(String(format: "save: band green %.3f (file) -> %.3f (saved highlight) -> %.3f (preview after delete)",
                       before.g, withHl.g, after.g))
            check(before.g - withHl.g > 0.08, "the saved red highlight is rendered")
            check(abs(after.g - before.g) < 0.03, "the preview shows the page without the deleted highlight")
        } else {
            check(false, "save: band snapshots")
        }
        if let rep = snapshot(pv.scrollView, scale: 2) { check(writePNG(rep, "\(sdir)/preview-deleted-2x.png"), "write png") }
        pv.marks.undoRedo(undo: true)
        waitPreview(pv)
        check(pv.canvas.renderSource == nil, "undoing the delete renders from the file again")
        check(th.renderSource == nil, "undoing the delete renders the thumbnails from the file again")
        pump(limit: 60) { th.inflight.isEmpty && th.images[page] != nil }
        check(thumbBytes(th.images[page]) == thumbWith, "page \(page + 1)'s thumbnail shows the saved highlight again")
        say("save: thumbnails follow the preview (\(th.sourceChanges - changesBefore) source changes)")
        // Detached before the save reopens the file.
        side.show(nil, pages: pv)
        pv.canvas.onRenderSource = nil
        pv.text.attachmentAt = nil
        pv.text.onAttachmentIcon = nil
        pv.marks.undoRedo(undo: false)
        waitPreview(pv)
        result = nil
        saver.save { result = $0 }
        settle(saver)
        let st4 = saver.lastStatus
        check(result == true && st4.contains("; note: the 1 deleted mark(s) are still in the file's earlier revision"),
              "Save after deleting a saved mark notes the retention: \(st4)")
        check(pv.marks.model?.find(hl) == nil && pv.canvas.renderSource == nil, "the deleted mark is gone after the reopen")

        // 5. Encrypted: no fresh randomness, no save.
        if doc0.encrypted, let m = pv.marks.model {
            _ = m.addNote(page: page, color: Int32(LEANPDF_COLOR_GREEN), text: "seedless",
                          anchor: Int32(LEANPDF_ANCHOR_POINT), point: notePt, quads: [])
            let before = fileBytes(copy)
            saver.randomBytes = { _ in nil }
            result = nil
            saver.save { result = $0 }
            settle(saver)
            saver.randomBytes = SaveController.secureRandom
            check(result == false && fileBytes(copy) == before && saver.lastStatus.contains("no fresh random bytes"),
                  "an encrypted file is not saved without fresh random bytes")
            result = nil
            saver.save { result = $0 }
            settle(saver)
            check(result == true, "and is saved with them")
        }

        // 6. Changed on disk: Cancel writes nothing; Save As… writes another file.
        if let m = pv.marks.model {
            _ = m.addNote(page: page, color: Int32(LEANPDF_COLOR_PINK), text: "disk",
                          anchor: Int32(LEANPDF_ANCHOR_POINT), point: notePt, quads: [])
            let opened = fileBytes(copy)
            if let fh = FileHandle(forWritingAtPath: copy) {
                fh.seekToEndOfFile()
                fh.write(Data("%changed\n".utf8))
                try? fh.close()
            }
            let modified = fileBytes(copy)
            dialogs.answers = ["cancel"]
            result = nil
            saver.save { result = $0 }
            settle(saver)
            check(result == false && fileBytes(copy) == modified && dialogs.asked.last?.title == "File changed on disk"
                  && dialogs.asked.last?.keys == ["cancel", "saveas"],
                  "a file changed on disk is not overwritten (Cancel)")
            check(saver.lastStatus.hasPrefix("not saved: copy.pdf changed on disk"), "the changed-on-disk status")
            let other = "\(sdir)/other.pdf"
            dialogs.answers = ["saveas"]
            dialogs.saveURLs = [URL(fileURLWithPath: other)]
            result = nil
            saver.save { result = $0 }
            settle(saver)
            let o = fileBytes(other)
            check(result == true && o.count > opened.count && o.prefix(opened.count) == opened,
                  "Save As… after the change writes the document as opened, with the marks, to another file")
            check(host.pdf?.url.lastPathComponent == "other.pdf" && pv.marks.dirty == false, "Save As… opens the written file")
            check(dialogs.asked.last?.title == "Save As" && dialogs.asked.last?.message == "copy-annotated.pdf",
                  "Save As… proposes STEM-annotated.pdf")
        }

        // 7. The unsaved-marks question: Cancel, Don't Save, Save; a failed save aborts.
        if let m = pv.marks.model, let cur = host.pdf?.url.path {
            _ = m.addNote(page: page, color: Int32(LEANPDF_COLOR_YELLOW), text: "unsaved",
                          anchor: Int32(LEANPDF_ANCHOR_POINT), point: notePt, quads: [])
            let disk = fileBytes(cur)
            var go: Bool? = nil
            dialogs.answers = ["cancel"]
            saver.confirmDiscard("closing") { go = $0 }
            settle(saver)
            check(go == false && pv.marks.dirty && saver.lastStatus == "closing cancelled: there are unsaved marks",
                  "Cancel keeps the window open")
            check(dialogs.asked.last?.title == "Unsaved marks" && dialogs.asked.last?.keys == ["dontsave", "cancel", "save"]
                  && dialogs.asked.last?.message.contains("Save them before closing?") == true,
                  "the unsaved-marks question: \(dialogs.asked.last?.message ?? "")")
            go = nil
            dialogs.answers = ["dontsave"]
            saver.confirmDiscard("quitting") { go = $0 }
            settle(saver)
            check(go == true && fileBytes(cur) == disk, "Don't Save goes on and writes nothing")
            chmod(cur, 0o444)
            go = nil
            dialogs.answers = ["save"]
            saver.confirmDiscard("closing") { go = $0 }
            settle(saver)
            check(go == false && fileBytes(cur) == disk && saver.lastStatus.hasSuffix("; closing cancelled"),
                  "a failed Save aborts the close: \(saver.lastStatus)")
            chmod(cur, 0o644)
            go = nil
            let asked7 = dialogs.asked.count
            dialogs.answers = ["save"]
            saver.confirmDiscard("closing") { go = $0 }
            settle(saver)
            check(go == true && !pv.marks.dirty && dialogs.asked.count == asked7 + 1,
                  "Save in the question saves without a second question and goes on")
        }

        // 8. XFDF: export, import into a fresh copy (one undo step), again (already present),
        // a malformed file refused, the export refused onto the opened PDF.
        let xfdf = "\(sdir)/marks.xfdf"
        let exported = pv.marks.model?.state.mark_count ?? 0
        saver.exportXfdf(to: URL(fileURLWithPath: xfdf))
        settle(saver)
        let x = String(decoding: fileBytes(xfdf), as: UTF8.self)
        check(x.contains("<xfdf") && saver.lastStatus == "exported \(exported) mark(s) to marks.xfdf",
              "XFDF export: \(saver.lastStatus)")
        let folder = "\(sdir)/folder.xfdf"
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        saver.exportXfdf(to: URL(fileURLWithPath: folder))
        settle(saver)
        check(saver.lastStatus == "cannot export: folder.xfdf is a folder; choose a file name",
              "the export is refused onto a folder: \(saver.lastStatus)")
        let fresh = "\(sdir)/fresh.pdf"
        try? FileManager.default.copyItem(atPath: path, toPath: fresh)
        guard host.open(URL(fileURLWithPath: fresh)), let mf = pv.marks.model else {
            check(false, "save: open the fresh copy")
            return
        }
        let s0 = mf.state
        dialogs.openURLs = [URL(fileURLWithPath: xfdf)]
        saver.importXfdf()
        settle(saver)
        let s1 = mf.state
        let added = Int(s1.mark_count) - Int(s0.mark_count)
        check(added > 0 && s1.dirty != 0 && s1.undo_depth == s0.undo_depth + 1,
              "XFDF import adds the marks as one undo step (\(added) added)")
        check(saver.lastStatus.hasPrefix("marks.xfdf: \(added) imported, "), "the import status: \(saver.lastStatus)")
        saver.importXfdf(from: URL(fileURLWithPath: xfdf))
        settle(saver)
        check(mf.state.mark_count == s1.mark_count && saver.lastStatus.contains("0 imported, \(added) already present"),
              "a second import adds nothing: \(saver.lastStatus)")
        let bad = "\(sdir)/bad.xfdf"
        try? Data("<notxfdf/>".utf8).write(to: URL(fileURLWithPath: bad))
        let sb = mf.state
        saver.importXfdf(from: URL(fileURLWithPath: bad))
        settle(saver)
        let sa = mf.state
        check(saver.lastStatus.hasPrefix("cannot import bad.xfdf:") && sa.mark_count == sb.mark_count
              && sa.undo_depth == sb.undo_depth && sa.pending == sb.pending,
              "a malformed XFDF file is refused and the store is unchanged: \(saver.lastStatus)")
        pv.marks.undoRedo(undo: true)
        check(mf.state.mark_count == s0.mark_count, "one undo removes the imported marks")
        dialogs.openURLs = []
        saver.importXfdf()
        settle(saver)
        check(saver.lastStatus == "import cancelled", "a cancelled import panel")
        // Task 17.8: the export and the import are in the Files Touched log too.
        check(FilesTouched.entries.contains { $0.kind == .exported && SaveController.samePath($0.path, xfdf) }
              && FilesTouched.entries.contains { $0.kind == .imported && SaveController.samePath($0.path, xfdf) },
              "files touched: the XFDF export and import are logged")
        say("save: \(dialogs.asked.count) questions and panels answered by script")
        pv.show(nil)
    }
}

// MARK: - files dropped on the window (task 28.13)

/// A stand-in for the drag AppKit reports: files or text on a private pasteboard (never the drag
/// pasteboard), and AppKit's calls in their order. No real drag, no event.
@MainActor final class TestDrag: NSObject, NSDraggingInfo {
    private static var count = 0
    let draggingPasteboard: NSPasteboard
    let draggingSequenceNumber: Int
    var draggingSourceOperationMask: NSDragOperation = .every
    var draggingSource: Any?
    var draggingDestinationWindow: NSWindow?
    var draggingLocation = NSPoint.zero
    var draggedImageLocation = NSPoint.zero
    nonisolated var draggedImage: NSImage? { nil }
    var draggingFormation = NSDraggingFormation.default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 0
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }

    init(_ objects: [NSPasteboardWriting]) {
        Self.count += 1
        draggingSequenceNumber = Self.count
        draggingPasteboard = NSPasteboard(name: NSPasteboard.Name("org.leanpdf.drop.\(getpid()).\(Self.count)"))
        draggingPasteboard.clearContents()
        draggingPasteboard.writeObjects(objects)
        super.init()
    }

    convenience init(files: [String]) { self.init(files.map { NSURL(fileURLWithPath: $0) }) }

    func slideDraggedImage(to screenPoint: NSPoint) {}
    nonisolated override func namesOfPromisedFilesDropped(atDestination dropDestination: URL) -> [String]? { nil }
    func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions, for view: NSView?,
                                classes classArray: [AnyClass],
                                searchOptions: [NSPasteboard.ReadingOptionKey: Any],
                                using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    func resetSpringLoading() {}

    /// The pointer comes over `w` and the button is released there: the operation shown, and
    /// whether the drop was taken (a refused drag is never dropped, as in AppKit).
    func drop(on w: DocumentWindow) -> (op: NSDragOperation, taken: Bool) {
        draggingDestinationWindow = w
        _ = w.draggingEntered(self)
        let op = w.draggingUpdated(self)
        guard op != [] else { return (op, false) }
        return (op, w.prepareForDragOperation(self) && w.performDragOperation(self))
    }

    func release() { draggingPasteboard.releaseGlobally() }
}

extension SelfTest {
    /// **Drop to open** (task 28.13, D28 (3)) on a document window that is never shown: the rules,
    /// the window as the destination, Finder and the Dock icon, the text views. Generated files
    /// only; the scripted dialogs answer, and no file becomes a recent document.
    static func dropToOpen(dir: String) {
        let d = "\(dir)/drop"
        try? FileManager.default.removeItem(atPath: d)
        try? FileManager.default.createDirectory(atPath: "\(d)/folder.pdf", withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(atPath: "\(d)/plain", withIntermediateDirectories: true)
        let one = "\(d)/one.pdf", two = "\(d)/TWO.PDF", three = "\(d)/three.pdf", notes = "\(d)/notes.txt"
        let bare = "\(d)/bare", folder = "\(d)/folder.pdf"
        for p in [one, two, three, bare] {
            guard (try? textPDF().write(to: URL(fileURLWithPath: p))) != nil else {
                check(false, "drop: write \(p)")
                return
            }
        }
        try? Data("text".utf8).write(to: URL(fileURLWithPath: notes))
        try? FileManager.default.createSymbolicLink(atPath: "\(d)/link.pdf", withDestinationPath: one)

        let wc = DocumentWindowController()
        guard let window = wc.window as? DocumentWindow, let root = window.contentView else {
            check(false, "drop: the document window is no DocumentWindow")
            return
        }
        window.setFrameAutosaveName("")
        window.isReleasedWhenClosed = false
        let dialogs = ScriptedDialogs()
        wc.saver.dialogs = dialogs
        var recent: [String] = []
        wc.noteRecent = { recent.append($0.lastPathComponent) }
        check(!wc.modalUp(), "drop: no sheet and no dialog is up")
        var sheet = false
        wc.modalUp = { sheet }
        let pv = wc.pages, mc = pv.marks
        pv.canvas.scaleOverride = 1
        func name() -> String { wc.pdf?.url.lastPathComponent ?? "none" }
        func status() -> String { pv.pill.history.last ?? "" }
        func urls(_ ps: [String]) -> [URL] { ps.map { URL(fileURLWithPath: $0) } }

        dropTextViews(wc, window, root)
        // Off the window as in the smoke session: no popover can be ordered in.
        window.contentViewController = nil

        // 1. The rules, through the one function.
        let said = pv.pill.history.count
        wc.openFiles([])
        settle(wc)
        check(wc.pdf == nil && pv.pill.history.count == said, "drop, no files: nothing happens")
        wc.openFiles(urls([one]))
        settle(wc)
        check(name() == "one.pdf" && dialogs.asked.isEmpty, "drop, a PDF: \(name()) is open")
        let d1 = wc.pdf
        /// The files are refused with `why` and the open document stays.
        func refused(_ what: String, _ files: [URL], _ why: String) {
            let was = wc.pdf, asked = dialogs.asked.count
            wc.openFiles(files)
            settle(wc)
            let got = status(), same = wc.pdf === was && dialogs.asked.count == asked
            check(got == why && same, "drop, \(what): the status “\(got)”, expected “\(why)”; document kept, no question: \(same)")
        }
        refused("another name", urls([notes]), "cannot open notes.txt: not a PDF file")
        refused("a PDF without the name", urls([bare]), "cannot open bare: not a PDF file")
        refused("a folder named .pdf", urls([folder]), "cannot open folder.pdf: it is a folder")
        refused("a folder", urls(["\(d)/plain"]), "cannot open plain: it is a folder")
        refused("the open file", urls([one]), "one.pdf is already open")
        refused("the open file by a link", urls(["\(d)/link.pdf"]), "link.pdf is already open")
        refused("several, no PDF", urls([notes, folder, bare]), "cannot open notes.txt: not a PDF file; 2 other files ignored")
        refused("the open file and others", urls([notes, one, two]), "one.pdf is already open; 2 other files ignored")
        let tricky = URL(fileURLWithPath: "\(d)/a\u{202E}b\nc\u{1b}\u{2028}d.txt")
        refused("a name with controls", [tricky], "cannot open a b c  d.txt: not a PDF file")
        check(IdentityLine.text(for: URL(fileURLWithPath: "/a\u{202E}b\nc\u{1b}d.txt")).contains(" a b c d.txt "),
              "drop: the identity line cleans a name the same way")
        let long = FileDrop.shown(URL(fileURLWithPath: "/" + String(repeating: "x", count: 5000)))
        check(long.count == FileDrop.maxName, "drop: a name is shown with \(long.count) characters")
        check(wc.pdf === d1, "drop: the refused files left the document")
        wc.openFiles(urls([two]))
        settle(wc)
        check(name() == "TWO.PDF", "drop, X.PDF: \(name()) is open")
        wc.openFiles(urls([notes, folder, one, two, three]))
        settle(wc)
        check(name() == "one.pdf" && status() == "opened one.pdf; 4 other files ignored", "drop, several: \(name()), “\(status())”")
        check(recent == ["one.pdf", "TWO.PDF", "one.pdf"], "drop: the files opened are noted as recent: \(recent)")
        say("drop: the rules checked; “\(status())”")

        // 2. The window as the destination: the operation shown, and the load after the drop's end.
        func drag(_ what: String, _ files: [String], _ want: NSDragOperation) {
            let was = wc.pdf, asked = dialogs.asked.count
            let t = TestDrag(files: files)
            defer { t.release() }
            let r = t.drop(on: window)
            let op = r.op.rawValue, taken = r.taken, badge = t.numberOfValidItemsForDrop
            check(op == want.rawValue && taken == (want != []), "drag, \(what): operation \(op), expected \(want.rawValue); taken \(taken)")
            if want != [] { check(badge == 1, "drag, \(what): the badge says \(badge)") }
            check(wc.pdf === was && dialogs.asked.count == asked, "drag, \(what): nothing is asked or loaded before the drop has returned")
            mainQueueDone(wc)
        }
        drag("two PDFs", [two, three], .copy)
        check(name() == "TWO.PDF" && status() == "opened TWO.PDF; 1 other file ignored", "drag, two PDFs: \(name()), “\(status())”")
        drag("text file", [notes], [])
        check(name() == "TWO.PDF" && status() == "cannot open notes.txt: not a PDF file", "drag, text file: \(name()), “\(status())”")
        drag("folder", [folder], [])
        drag("the open file", [two], [])
        drag("nothing", [], [])
        sheet = true
        let quiet = pv.pill.history.count
        drag("a PDF while a sheet is up", [one], [])
        wc.openFiles(urls([one]))
        settle(wc)
        let late = TestDrag(files: [one])
        check(!window.performDragOperation(late), "drag: the drop itself is refused while a sheet is up")
        mainQueueDone(wc)
        check(name() == "TWO.PDF" && pv.pill.history.count == quiet, "drop while a sheet is up: \(name()) stays, no status")
        sheet = false
        // A sheet that comes up between the drop and the opening.
        check(window.performDragOperation(late), "drag: taken without a sheet")
        sheet = true
        mainQueueDone(wc)
        check(name() == "TWO.PDF", "drop: a sheet that came up before the opening refuses it")
        sheet = false
        late.release()
        let own = TestDrag(files: [one])
        own.draggingSource = window
        let ownOp = own.drop(on: window).op.rawValue
        own.draggingSource = nil
        own.draggingSourceOperationMask = .move
        let moveOp = own.drop(on: window).op.rawValue
        check(ownOp == 0 && moveOp == 0, "drag: the window's own drags and a move-only drag are refused (\(ownOp), \(moveOp))")
        own.release()
        let many = TestDrag((0...FileDrop.maxFiles).map { NSURL(fileURLWithPath: "/none/\($0).pdf") })
        let t0 = Core.nowMs()
        let manyOp = many.drop(on: window).op.rawValue
        let ms = Core.nowMs() - t0
        check(manyOp == 0 && status() == "cannot open \(FileDrop.maxFiles + 1) files at once", "drag, too many files: \(manyOp), “\(status())”")
        many.release()
        let most = TestDrag((0..<FileDrop.maxFiles).map { NSURL(fileURLWithPath: "/none/\($0).txt") })
        let t1 = Core.nowMs()
        _ = most.drop(on: window)
        let ms1 = Core.nowMs() - t1
        most.release()
        say(String(format: "drag: the window answers copy or none, the load waits; %d files refused in %.0f ms, %d looked at in %.0f ms",
                   FileDrop.maxFiles + 1, ms, FileDrop.maxFiles, ms1))

        // 3. Unsaved marks: Cancel, Don't Save, Save.
        /// Adds a note, drops `file` and answers the question.
        func unsaved(_ answer: String, _ file: String) {
            guard let m = mc.model else { check(false, "drop, \(answer): no marks store"); return }
            _ = m.addNote(page: 0, color: Int32(LEANPDF_COLOR_YELLOW), text: "unsaved",
                          anchor: Int32(LEANPDF_ANCHOR_POINT), point: CGPoint(x: 100, y: 500), quads: [])
            let asked = dialogs.asked.count
            dialogs.answers = [answer]
            drag("unsaved marks, \(answer)", [file], .copy)
            let q = dialogs.asked.last
            let ok = dialogs.asked.count == asked + 1 && q?.title == "Unsaved marks"
                && q?.message.contains("before opening another file?") == true
            check(ok, "drop, unsaved marks, \(answer): the question “\(q?.message ?? "none")”")
        }
        let disk = fileBytes(two)
        let d2 = wc.pdf
        unsaved("cancel", one)
        check(wc.pdf === d2 && mc.model?.state.mark_count == 1 && mc.dirty, "drop, Cancel: \(name()) and its mark stay")
        check(status() == "opening another file cancelled: there are unsaved marks", "drop, Cancel: “\(status())”")
        refused("the open file with unsaved marks", urls([two]), "TWO.PDF is already open")
        refused("another name with unsaved marks", urls([notes]), "cannot open notes.txt: not a PDF file")
        unsaved("dontsave", one)
        check(name() == "one.pdf" && !mc.dirty && fileBytes(two) == disk, "drop, Don't Save: \(name()) is open, nothing was written")
        unsaved("save", two)
        check(name() == "TWO.PDF" && marks(in: one) == 1, "drop, Save: \(name()) is open, \(marks(in: one)) mark in one.pdf")

        // 4. An open text box and an open note are settled before the question.
        mc.ftOpen(id: nil, page: 0, pos: CGPoint(x: 100, y: 600), text: "", size: 12, rgb: 0)
        mc.freeTextString = "typed"
        refused("another name with an open text box", urls([notes]), "cannot open notes.txt: not a PDF file")
        check(mc.ftEdit != nil && mc.freeTextString == "typed", "drop: a refused file leaves the text box open")
        dialogs.answers = ["cancel"]
        drag("an open text box", [three], .copy)
        check(name() == "TWO.PDF" && mc.ftEdit == nil && mc.model?.listAll().map(\.text) == ["typed"],
              "drop, open text box, Cancel: the text is a mark (\(mc.model?.listAll().map(\.text) ?? []))")
        dialogs.answers = ["save"]
        drag("a text box's mark", [three], .copy)
        check(name() == "three.pdf" && marks(in: two) == 1, "drop, open text box, Save: \(name()), \(marks(in: two)) mark in TWO.PDF")
        guard let m3 = mc.model,
              case .success(let note) = m3.addNote(page: 0, color: Int32(LEANPDF_COLOR_YELLOW), text: "",
                                                   anchor: Int32(LEANPDF_ANCHOR_POINT), point: CGPoint(x: 100, y: 500), quads: []) else {
            check(false, "drop: add a note")
            return
        }
        mc.openNote(note)
        mc.noteEditor.text = "typed note"
        check(mc.noteEditing, "drop: the new note is in edit mode")
        dialogs.answers = ["cancel"]
        drag("an open note", [one], .copy)
        check(name() == "three.pdf" && mc.noteOpen == nil && m3.listAll().map(\.text) == ["typed note"],
              "drop, open note, Cancel: closed with its text (\(m3.listAll().map(\.text)))")
        dialogs.answers = ["dontsave"]
        drag("a note's mark", [one], .copy)
        check(name() == "one.pdf", "drop, open note, Don't Save: \(name())")
        say("drop: unsaved marks (Cancel, Don't Save, Save), an open text box and an open note checked; \(dialogs.asked.count) questions")

        dockOpen(wc, dialogs, one: one, two: two, notes: notes, bare: bare, folder: folder)
        closeWithOpenText(wc, dialogs, window, file: three)
        check(!window.isVisible, "drop: the window is not shown")
        pv.show(nil)
    }

    /// Waits until the main queue has run what was put on it before this call (a drop opens its file
    /// from there), and for the open or save that started: a fixed time is too short on a busy machine, as CI showed.
    private static func mainQueueDone(_ wc: DocumentWindowController) {
        var done = false
        DispatchQueue.main.async { done = true }
        let ms = pump(limit: 10) { done }
        check(done, "the main queue did not get to its work in \(Int(ms)) ms")
        settle(wc)
    }

    /// Close, Quit, File > Open, Save and Save As… while text is being typed in a free-text box (task 28.c4): the
    /// text becomes a mark before the question, which Cancel answers, so nothing is lost. The first
    /// three on a document without other changes, where a box that is not committed gives no question at all.
    private static func closeWithOpenText(_ wc: DocumentWindowController, _ dialogs: ScriptedDialogs, _ window: DocumentWindow,
                                          file: String) {
        let mc = wc.pages.marks
        let app = AppDelegate(initialPath: file)
        app.present = { _ in }
        var replies: [Bool] = []
        app.replyToQuit = { replies.append($0) }
        app.finishLaunch(wc)
        settle(wc)
        /// Opens a text box, or a new note, and types `text` into it.
        func type(_ text: String, note: Bool) {
            if note {
                let id = mc.model?.addNote(page: 0, color: Int32(LEANPDF_COLOR_YELLOW), text: "", anchor: Int32(LEANPDF_ANCHOR_POINT),
                                           point: CGPoint(x: 200, y: 500), quads: [])
                if case .success(let id)? = id { mc.openNote(id) }
                if !mc.noteEditing { mc.noteEvent(Int32(LEANPDF_NOTE_EV_EDIT_BUTTON)) }
                mc.noteEditor.text = text
            } else {
                mc.ftOpen(id: nil, page: 0, pos: CGPoint(x: 100, y: 600), text: "", size: 12, rgb: 0)
                mc.freeTextString = text
            }
        }
        for note in [false, true] {
            let open = note ? "an open note" : "an open text box"
            func typed(_ what: String, _ verb: String, _ act: () -> Bool) {
                dialogs.answers = ["dontsave"]
                reopen(wc, file)
                let clean = !mc.dirty, had = mc.model?.listAll().count ?? -1
                type("typed, \(what)", note: note)
                let asked = dialogs.asked.count
                dialogs.answers = ["cancel"]
                let waits = act()
                mainQueueDone(wc)
                let new = dialogs.asked.count - asked
                let q = dialogs.asked.last?.message ?? ""
                let texts = mc.model?.listAll().map(\.text) ?? []
                check(clean && waits && new == 1 && q.contains("before \(verb)?"), "\(what) with \(open): \(new) questions, waits \(waits)")
                check(wc.pdf != nil && mc.ftEdit == nil && mc.noteOpen == nil && texts.count == had + 1 && texts.contains("typed, \(what)"),
                      "\(what) with \(open), Cancel: the marks are \(texts)")
            }
            typed("Close", "closing") { !wc.windowShouldClose(window) }
            typed("Quit", "quitting") { app.applicationShouldTerminate(NSApp) == .terminateLater }
            let said = replies
            replies = []
            check(said == [false], "Quit with \(open), Cancel: the app was told \(said)")
            typed("Open", "opening another file") {
                app.perform(Commands.id(LEANPDF_CMD_OPEN_FILE))
                return true
            }
            dialogs.answers = ["dontsave"]
            reopen(wc, file)
            // Save and Save As… reopen the file: the text must be in it. With another unsaved mark, as
            // a document without changes has nothing to save.
            let copy = file + ".save.pdf", other = file + ".saveas.pdf"
            for f in [copy, other] { try? FileManager.default.removeItem(atPath: f) }
            guard (try? FileManager.default.copyItem(atPath: file, toPath: copy)) != nil else {
                check(false, "close: cannot copy \(file)")
                return
            }
            for (what, cmd, out) in [("Save", LEANPDF_CMD_SAVE, copy), ("Save As", LEANPDF_CMD_SAVE_AS, other)] {
                reopen(wc, copy)
                let had = mc.model?.listAll().count ?? -1
                _ = mc.model?.addNote(page: 0, color: Int32(LEANPDF_COLOR_YELLOW), text: "a note, \(what)",
                                      anchor: Int32(LEANPDF_ANCHOR_POINT), point: CGPoint(x: 100, y: 500), quads: [])
                type("typed, \(what)", note: note)
                wc.updateChrome()
                dialogs.answers = ["overwrite"]
                dialogs.saveURLs = [URL(fileURLWithPath: other)]
                let ran = wc.run(Commands.id(cmd))
                mainQueueDone(wc)
                let saved = marks(in: out), texts = mc.model?.listAll().map(\.text) ?? []
                check(ran && saved == had + 2 && texts.contains("typed, \(what)"),
                      "\(what) with \(open): ran \(ran), \(saved) marks in the file, expected \(had + 2); shown \(texts)")
            }
            // The export of annotations, then a cancelled Save, which leaves a note open for reading.
            reopen(wc, file)
            let xfdf = file + ".typed.xfdf"
            try? FileManager.default.removeItem(atPath: xfdf)
            type("typed, Export", note: note)
            wc.updateChrome()
            dialogs.saveURLs = [URL(fileURLWithPath: xfdf)]
            let ran = wc.run(Commands.id(LEANPDF_CMD_EXPORT_XFDF))
            mainQueueDone(wc)
            let xml = (try? String(contentsOfFile: xfdf, encoding: .utf8)) ?? ""
            check(ran && xml.contains("typed, Export"), "Export with \(open): ran \(ran), the text is not in the file (\(xml.count) characters)")
            if note {
                dialogs.answers = ["dontsave"]
                reopen(wc, file)
                type("typed, cancelled", note: true)
                wc.updateChrome()
                dialogs.answers = ["cancel"]
                _ = wc.run(Commands.id(LEANPDF_CMD_SAVE))
                mainQueueDone(wc)
                let texts = mc.model?.listAll().map(\.text) ?? []
                check(mc.noteOpen != nil && !mc.noteEditing && texts.contains("typed, cancelled"),
                      "Save with an open note, Cancel: open \(mc.noteOpen != nil), editing \(mc.noteEditing), the marks are \(texts)")
            }
        }
        dialogs.answers = []
        dialogs.saveURLs = []
        reopen(wc, file)
        say("close: Close, Quit, File > Open, Save, Save As and Export take the text of an open text box or note")
    }

    /// The marks in a file.
    private static func marks(in path: String) -> Int {
        guard let doc = try? Document(url: URL(fileURLWithPath: path)), let m = try? MarksModel(document: doc) else { return -1 }
        return m.listAll().count
    }

    /// The Dock icon, Finder and `open -a` (`application(_:open:)`), before and after the end of the
    /// launch. `wc` shows one.pdf.
    private static func dockOpen(_ wc: DocumentWindowController, _ dialogs: ScriptedDialogs, one: String, two: String,
                                 notes: String, bare: String, folder: String) {
        func name() -> String { wc.pdf?.url.lastPathComponent ?? "none" }
        func status() -> String { wc.pages.pill.history.last ?? "" }
        func urls(_ ps: [String]) -> [URL] { ps.map { URL(fileURLWithPath: $0) } }
        let app = AppDelegate(initialPath: nil)
        var shown = 0
        app.present = { _ in shown += 1 }
        app.application(NSApp, open: urls([notes, two]))
        settle(wc)
        check(name() == "one.pdf" && shown == 0, "Dock, before the launch has finished: \(name()) is open, nothing shown")
        app.finishLaunch(wc)
        settle(wc)
        check(name() == "TWO.PDF" && status() == "opened TWO.PDF; 1 other file ignored", "Dock, at the end of the launch: \(name()), “\(status())”")
        let was = wc.pdf, asked = dialogs.asked.count
        app.application(NSApp, open: urls([two]))
        settle(wc)
        check(wc.pdf === was && shown == 1, "Dock, the open file: not opened again, the window comes to the front (\(shown))")
        app.application(NSApp, open: urls([folder]))
        settle(wc)
        check(wc.pdf === was && status() == "cannot open folder.pdf: it is a folder", "Dock, a folder: “\(status())”")
        app.application(NSApp, open: [])
        settle(wc)
        check(wc.pdf === was && dialogs.asked.count == asked && shown == 2, "Dock, no files: nothing happens (\(shown))")
        let up = wc.modalUp
        wc.modalUp = { true }
        app.application(NSApp, open: urls([one, notes]))
        settle(wc)
        wc.modalUp = up
        check(name() == "one.pdf" && status() == "opened one.pdf; 1 other file ignored", "Dock, several while the open panel is up: \(name()), “\(status())”")
        app.application(NSApp, open: urls([bare]))
        settle(wc)
        check(name() == "bare", "Dock, a PDF without the name (open -a): \(name()) is open")
        _ = wc.pages.marks.model?.addNote(page: 0, color: Int32(LEANPDF_COLOR_YELLOW), text: "unsaved",
                                          anchor: Int32(LEANPDF_ANCHOR_POINT), point: CGPoint(x: 100, y: 500), quads: [])
        dialogs.answers = ["cancel"]
        app.application(NSApp, open: urls([one]))
        settle(wc)
        check(name() == "bare" && dialogs.asked.count == asked + 1, "Dock, unsaved marks, Cancel: \(name()) stays")
        dialogs.answers = ["dontsave"]
        app.application(NSApp, open: urls([one]))
        settle(wc)
        check(name() == "one.pdf", "Dock, unsaved marks, Don't Save: \(name()) is open")
        say("Dock: application(_:open:) checked before and after the launch; the window brought to the front \(shown) times")
    }

    /// The views of the window: only a FileDropTextView is registered for files, and none takes one
    /// as text: the fields' editor and the free-text box hand it to the window, the note editor (in
    /// its popover's window) refuses it. Dragged text still goes into them.
    private static func dropTextViews(_ wc: DocumentWindowController, _ window: DocumentWindow, _ root: NSView) {
        window.layoutIfNeeded()
        let fileTypes: Set<String> = [NSPasteboard.PasteboardType.fileURL.rawValue, "NSFilenamesPboardType",
                                      NSPasteboard.PasteboardType.URL.rawValue, "Apple URL pasteboard type"]
        var views = 0, fields: [NSTextField] = [], takers: [String] = []
        func walk(_ v: NSView) {
            views += 1
            if let f = v as? NSTextField, f.isEditable { fields.append(f) }
            if !(v is FileDropTextView), !fileTypes.isDisjoint(with: v.registeredDraggedTypes.map(\.rawValue)) {
                takers.append(String(describing: type(of: v)))
            }
            for s in v.subviews { walk(s) }
        }
        walk(root.superview ?? root)
        check(takers.isEmpty, "drop: views that would take a file before the window: \(takers)")
        check(fields.count == 2, "drop: the page field and the search field are in the window (\(fields.count))")
        var editors: [(String, NSTextView)] = [("free-text box", wc.pages.marks.freeText.textView),
                                               ("note editor", wc.pages.marks.noteEditor.textView)]
        for f in fields {
            let kind = f is NSSearchField ? "search field" : "page field"
            f.isEnabled = true
            window.makeFirstResponder(f)
            guard let ed = f.currentEditor() as? NSTextView else {
                check(false, "drop: the \(kind) took no focus")
                continue
            }
            editors.append((kind, ed))
            fileDrop(kind, ed, window)
        }
        window.makeFirstResponder(nil)
        for (kind, v) in editors.prefix(2) { fileDrop(kind, v, window) }
        say("drop: \(views) views, none registered for files but the text editors; \(editors.map(\.0).joined(separator: ", ")) take no path")
    }

    /// A text file and a PDF dropped on the text view `v` put no text in it; the window answers for
    /// it (`.copy` for the PDF) when `v` is in the document window. Text is dropped as before.
    private static func fileDrop(_ kind: String, _ v: NSTextView, _ window: DocumentWindow) {
        check(v is FileDropTextView, "drop: the \(kind)'s text view is a FileDropTextView")
        let editable = v.isEditable
        v.isEditable = true
        v.string = "abc"
        let inWindow = v.window === window
        for (file, want) in [("/none/x.txt", false), ("/none/x.pdf", inWindow)] {
            let t = TestDrag(files: [file])
            // Finder also offers the name as text.
            t.draggingPasteboard.pasteboardItems?.first?.setString("the name", forType: .string)
            let op = v.draggingEntered(t).rawValue, moved = v.draggingUpdated(t).rawValue
            let expected = want ? NSDragOperation.copy.rawValue : 0
            check(op == expected && moved == expected, "drop, \(kind), \(file): operation \(op), \(moved), expected \(expected)")
            // Refused by the text view also when AppKit would ask for the drop.
            if !want { check(!v.prepareForDragOperation(t) && !v.performDragOperation(t), "drop, \(kind), \(file): refused") }
            v.draggingExited(t)
            let s = v.string
            check(s == "abc", "drop, \(kind), \(file): the text is “\(s)”")
            t.release()
        }
        let text = TestDrag(["dragged" as NSString])
        let op = v.draggingEntered(text).rawValue
        v.draggingExited(text)
        check(op != 0, "drop, \(kind): dragged text is taken (\(op))")
        text.release()
        v.string = ""
        v.isEditable = editable
    }
}
