// SelfTestWait.swift — the self-test of what runs off the main thread (task 29.12b): opening and
// saving while the document worker stalls, on a document window that is never shown. Plan.md §6 Phase
// 11; SRC/DOC/macos-design.md §3 (opening and saving in the background).
//
// A stall is the worker's test hook (Document.testStall): it sleeps before the requests named. A timer
// on the main run loop measures the longest time the main thread did not come back to it; every
// case has the bound `maxBlockMs`, far below the stalls, so that waiting for a worker on the main
// thread fails it. `LEANPDF_SELFTEST_ONLY=waiting` runs only this block.

import AppKit
import Darwin
import LeanPdfC

/// The longest time the main thread kept from its run loop, measured by a timer of 10 ms.
@MainActor final class MainThreadWatch {
    private var timer: Timer?
    private var last = 0.0
    /// The longest gap between two ticks so far (ms).
    private(set) var longest = 0.0

    init() {
        last = Core.nowMs()
        let t = Timer(timeInterval: 0.01, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let now = Core.nowMs()
        longest = max(longest, now - last)
        last = now
    }

    /// Ends the measurement: the time since the last tick counts too.
    func stop() -> Double {
        tick()
        timer?.invalidate()
        timer = nil
        return longest
    }
}

extension SelfTest {
    /// The longest the main thread may be busy at a time in these cases (ms). The stalls are at least
    /// 1500 ms, a stalled request ends after 2000 ms.
    static let maxBlockMs = 1000.0

    static func waiting(dir: String) {
        let d = "\(dir)/waiting"
        try? FileManager.default.removeItem(atPath: d)
        try? FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        let one = "\(d)/one.pdf", two = "\(d)/two.pdf", three = "\(d)/three.pdf"
        for p in [one, two, three] {
            guard (try? textPDF().write(to: URL(fileURLWithPath: p))) != nil else {
                check(false, "waiting: write \(p)")
                return
            }
        }
        let wc = DocumentWindowController()
        wc.window?.setFrameAutosaveName("")
        wc.window?.isReleasedWhenClosed = false
        wc.window?.contentViewController = nil // off the window: no popover can be ordered in
        wc.noteRecent = { _ in }
        wc.modalUp = { false }
        var errors: [String] = []
        wc.showOpenError = { errors.append("\($0) \($1)") }
        let dialogs = ScriptedDialogs()
        wc.saver.dialogs = dialogs
        wc.pages.canvas.scaleOverride = 1
        defer { Document.testStall = nil }
        var worst = 0.0
        /// Runs `body` and checks how long the main thread was busy at a time.
        func watched(_ what: String, _ body: () -> Void) {
            let w = MainThreadWatch()
            body()
            let ms = w.stop()
            worst = max(worst, ms)
            check(ms < maxBlockMs, String(format: "%@: the main thread was busy for %.0f ms at a time", what, ms))
            say(String(format: "waiting: %@: longest main-thread block %.0f ms", what, ms))
        }
        stalledOpens(wc, one: one, two: two, three: three, errors: { errors }, watched)
        stalledSaves(wc, dialogs, one: one, two: two, watched)
        saveThenEdit(wc, dialogs, one: one, watched)
        questionDuringOpen(wc, dialogs, one: one, two: two, three: three, watched)
        releases(wc, one: one, two: two, watched)
        xfdfInBackground(wc, dialogs, dir: d)
        say(String(format: "waiting: longest main-thread block of all cases %.0f ms (bound %.0f ms)", worst, maxBlockMs))
        dialogs.answers = ["dontsave"]
        NotificationCenter.default.post(name: NSWindow.willCloseNotification, object: wc.window)
        check(wc.pdf == nil, "waiting: the window let go of its document")
    }

    private typealias Watched = (String, () -> Void) -> Void

    private static func open(_ wc: DocumentWindowController, _ path: String) {
        wc.open(URL(fileURLWithPath: path))
    }

    private static func name(_ wc: DocumentWindowController) -> String { wc.pdf?.url.lastPathComponent ?? "none" }

    private static func said(_ wc: DocumentWindowController) -> String { wc.pages.pill.history.last ?? "" }

    @discardableResult
    private static func addNote(_ wc: DocumentWindowController, _ text: String) -> Bool {
        let r = wc.pages.marks.model?.addNote(page: 0, color: Int32(LEANPDF_COLOR_YELLOW), text: text,
                                              anchor: Int32(LEANPDF_ANCHOR_POINT), point: CGPoint(x: 100, y: 500), quads: [])
        if case .success? = r { return true }
        return false
    }

    private static func texts(_ wc: DocumentWindowController) -> [String] {
        wc.pages.marks.model?.listAll().map(\.text) ?? []
    }

    /// The texts of the marks saved in a file.
    private static func texts(in path: String) -> [String] {
        let was = Document.testStall
        Document.testStall = nil
        defer { Document.testStall = was }
        guard let doc = try? Document(url: URL(fileURLWithPath: path)), let m = try? MarksModel(document: doc) else { return ["?"] }
        return m.listAll().map(\.text)
    }

    /// An open that stalls: the window goes on with its document, the open ends at the deadline with a
    /// message; the next file opens at once, also while the first still stalls.
    private static func stalledOpens(_ wc: DocumentWindowController, one: String, two: String, three: String,
                                     errors: @escaping () -> [String], _ watched: Watched) {
        let pv = wc.pages
        // With no document yet the page area says what happens.
        Document.testStall = .init(ms: 1500, on: "openDoc", deadlineMs: 20_000)
        watched("a slow first open") {
            open(wc, one)
            pump(limit: 0.6) { false }
            let label = pv.emptyLabel.stringValue, sub = wc.window?.subtitle ?? ""
            check(label == "opening one.pdf..." && sub == label && wc.pdf == nil, "waiting: a slow first open says “\(label)”, “\(sub)”")
            settle(wc)
        }
        check(name(wc) == "one.pdf" && pv.pill.activity == nil, "waiting: the slow file is open: \(name(wc))")
        let want = "opening two.pdf: please wait until it has finished"
        for kind in ["openDoc", "docFacts"] {
            Document.testStall = .init(ms: 8000, on: kind, deadlineMs: 2000)
            let before = errors().count, doc = wc.pdf
            watched("an open stalled in \(kind)") {
                let t0 = Core.nowMs()
                open(wc, two)
                pump(limit: 0.5) { false }
                check(wc.pdf === doc && pv.pill.activity == "opening two.pdf...", "waiting, \(kind): \(name(wc)) stays, “\(pv.pill.activity ?? "")”")
                wc.run(Commands.id(LEANPDF_CMD_LAST_PAGE))
                wc.run(Commands.id(LEANPDF_CMD_ZOOM_IN))
                check(pv.canvas.currentPage == 2, "waiting, \(kind): the old document can be paged (page \(pv.canvas.currentPage + 1))")
                pv.text.selectAll()
                pump(limit: 5) { pv.text.selection != nil }
                let sel = pv.text.selection != nil
                check(sel, "waiting, \(kind): its text can be selected")
                // Its marks cannot be changed: they would go with it.
                pv.marks.highlight(nil)
                check(said(wc) == want && texts(wc).isEmpty, "waiting, \(kind), highlight: “\(said(wc))”, \(texts(wc).count) marks")
                pv.marks.addNote(at: nil)
                pv.marks.ftOpen(id: nil, page: 0, pos: .zero, text: "", size: 12, rgb: 0)
                let stored = addNote(wc, "lost?")
                check(!stored && texts(wc).isEmpty && pv.marks.ftEdit == nil, "waiting, \(kind): no mark is made on the old document")
                let ran = wc.run(Commands.id(LEANPDF_CMD_IMPORT_XFDF))
                check(ran && said(wc) == want, "waiting, \(kind), import: “\(said(wc))”")
                settle(wc)
                let ms = Core.nowMs() - t0
                check(ms > 1900 && ms < 7900, String(format: "waiting, %@: ended after %.0f ms", kind, ms))
            }
            let e = errors().last ?? ""
            check(errors().count == before + 1
                  && e == "“two.pdf” could not be opened. cannot open: the document took too long (no answer within 2 s; its worker was stopped)",
                  "waiting, \(kind): “\(e)”")
            check(wc.pdf === doc && addNote(wc, "kept"), "waiting, \(kind): the old document is open and can be edited")
            pv.marks.undoRedo(undo: true)
        }
        // B while A stalls; A never arrives.
        Document.testStall = .init(ms: 3000, on: "openDoc", deadlineMs: 20_000)
        watched("B while A stalls") {
            open(wc, two)
            pump(limit: 0.3) { false }
            Document.testStall = nil
            let n = errors().count, t0 = Core.nowMs()
            open(wc, three)
            settle(wc)
            let ms = Core.nowMs() - t0
            check(name(wc) == "three.pdf" && ms < 2500, String(format: "waiting, B while A stalls: %@ after %.0f ms", name(wc), ms))
            pump(limit: 3.5) { false }
            check(name(wc) == "three.pdf" && errors().count == n, "waiting: A was dropped (\(name(wc)), \(errors().count - n) errors)")
        }
    }

    /// A save that stalls in either worker: looking goes on, everything else is told to wait, and it
    /// ends at the deadline with nothing written and the marks kept.
    private static func stalledSaves(_ wc: DocumentWindowController, _ dialogs: ScriptedDialogs, one: String, two: String,
                                     _ watched: Watched) {
        let pv = wc.pages, app = AppDelegate(initialPath: two)
        app.present = { _ in }
        Document.testStall = nil
        app.finishLaunch(wc)
        settle(wc)
        for (kind, why) in [("saveBuild", "the document took too long (no answer within 2 s; its worker was stopped)"),
                            ("strictCheck", "checking the saved file took too long")] {
            Document.testStall = .init(ms: 8000, on: kind, deadlineMs: 2000)
            reopen(wc, one)
            Document.testStall = nil
            let disk = fileBytes(one), asked = dialogs.asked.count
            check(addNote(wc, "stalled"), "waiting, \(kind): add a note")
            wc.updateChrome()
            let want = "saving to \(one): please wait until it has finished"
            watched("a save stalled in \(kind)") {
                wc.run(Commands.id(LEANPDF_CMD_SAVE))
                check(wc.saver.busy == "saving to \(one)", "waiting, \(kind): the save runs (\(wc.saver.busy ?? "nothing"))")
                wc.run(Commands.id(LEANPDF_CMD_LAST_PAGE))
                wc.run(Commands.id(LEANPDF_CMD_ZOOM_IN))
                pump(limit: 0.3) { false }
                check(pv.canvas.currentPage == 2, "waiting, \(kind): the pages can be turned (page \(pv.canvas.currentPage + 1))")
                @MainActor func refused(_ what: String, _ act: @MainActor () -> Void) {
                    pv.pill.show("-")
                    act()
                    let got = said(wc)
                    check(got == want, "waiting, \(kind), \(what): “\(got)”")
                }
                for (what, cmd) in [("Save", LEANPDF_CMD_SAVE), ("Save As", LEANPDF_CMD_SAVE_AS), ("Import", LEANPDF_CMD_IMPORT_XFDF),
                                    ("Export", LEANPDF_CMD_EXPORT_XFDF), ("Open", LEANPDF_CMD_OPEN_FILE), ("Close", LEANPDF_CMD_CLOSE),
                                    ("Quit", LEANPDF_CMD_QUIT), ("Undo", LEANPDF_CMD_UNDO),
                                    ("Add note", LEANPDF_CMD_ADD_NOTE), ("Select All", LEANPDF_CMD_SELECT_ALL), ("Find", LEANPDF_CMD_FIND)] {
                    refused(what) { wc.run(Commands.id(cmd)) }
                }
                refused("Highlight") { pv.marks.highlight(nil) }
                refused("the close button") { check(!wc.windowShouldClose(wc.window ?? NSWindow()), "waiting, \(kind): the window would close") }
                refused("quitting") {
                    check(app.applicationShouldTerminate(NSApp) == .terminateCancel, "waiting, \(kind): the app would quit")
                }
                refused("a file from Finder") { app.application(NSApp, open: [URL(fileURLWithPath: two)]) }
                refused("a press") { pv.marks.pointerDown(at: CGPoint(x: 100, y: 100), clicks: 1, shift: false) }
                pv.marks.pointerUp(at: CGPoint(x: 100, y: 100))
                if let w = wc.window as? DocumentWindow {
                    let t = TestDrag(files: [two])
                    refused("a drop") {
                        let r = t.drop(on: w)
                        let op = r.op.rawValue, taken = r.taken
                        check(op == 0 && !taken, "waiting, \(kind): the window would take a file")
                    }
                    t.release()
                }
                check(!addNote(wc, "late") && texts(wc) == ["stalled"], "waiting, \(kind): the marks are \(texts(wc))")
                settle(wc)
            }
            let end = said(wc)
            check(end == "cannot save to one.pdf: \(why)", "waiting, \(kind): “\(end)”")
            let left = (try? FileManager.default.contentsOfDirectory(atPath: (one as NSString).deletingLastPathComponent)) ?? []
            check(fileBytes(one) == disk && !left.contains { $0.hasSuffix(".tmp") } && dialogs.asked.count == asked,
                  "waiting, \(kind): nothing was written, nothing asked")
            check(name(wc) == "one.pdf" && texts(wc) == ["stalled"] && pv.marks.dirty && addNote(wc, "after"),
                  "waiting, \(kind): the mark is still there and unsaved, and marks can be made again")
        }
    }

    /// A slow save that works: the view the user went to meanwhile stays; a stroke being drawn is saved
    /// with the rest; then edits, and a second save that has everything.
    private static func saveThenEdit(_ wc: DocumentWindowController, _ dialogs: ScriptedDialogs, one: String, _ watched: Watched) {
        let pv = wc.pages, mc = pv.marks
        Document.testStall = .init(ms: 1500, on: "saveBuild,openDoc", deadlineMs: 20_000)
        reopen(wc, one)
        addNote(wc, "first")
        mc.tool(Int32(LEANPDF_TOOL_DRAW.rawValue))
        if let r = pv.canvas.rect(ofPage: 0) {
            mc.pointerDown(at: CGPoint(x: r.minX + 40, y: r.minY + 60), clicks: 1, shift: false)
            mc.pointerDragged(at: CGPoint(x: r.minX + 90, y: r.minY + 80))
        }
        check(mc.inkStroke != nil, "waiting: a stroke is being drawn")
        wc.updateChrome()
        dialogs.answers = ["overwrite"]
        watched("a slow save") {
            wc.run(Commands.id(LEANPDF_CMD_SAVE))
            if let r = pv.canvas.rect(ofPage: 0) {
                mc.pointerDragged(at: CGPoint(x: r.minX + 140, y: r.minY + 60))
                mc.pointerUp(at: CGPoint(x: r.minX + 140, y: r.minY + 60))
            }
            pump(limit: 0.3) { false }
            pv.setZoom(ZoomModel.percent(75))
            wc.run(Commands.id(LEANPDF_CMD_NEXT_PAGE))
            check(wc.saver.busy != nil && !addNote(wc, "late"), "waiting: the save runs and no mark is made")
            settle(wc)
        }
        check(said(wc).hasPrefix("saved 2 new, changed or deleted mark(s)"), "waiting, a slow save: “\(said(wc))”")
        mc.tool(Int32(LEANPDF_TOOL_SELECT.rawValue))
        let kinds = mc.model?.listAll().map(\.isInk) ?? [], page = pv.canvas.currentPage, pct = pv.canvas.zoomChoice.pct
        check(kinds.sorted { !$0 && $1 } == [false, true] && !mc.dirty, "waiting: the note and the drawing are saved (\(kinds))")
        check(page == 1 && pct == 75, "waiting: the view is where the user went during the save (page \(page + 1), \(pct) %)")
        let first = fileBytes(one)
        check(addNote(wc, "second"), "waiting: an edit after the save")
        wc.updateChrome()
        Document.testStall = nil
        watched("a second save") {
            wc.run(Commands.id(LEANPDF_CMD_SAVE))
            settle(wc)
        }
        let all = texts(in: one).filter { !$0.isEmpty }
        check(all.sorted() == ["first", "second"] && fileBytes(one).prefix(first.count) == first,
              "waiting: the file has both notes (\(all)), appended")
    }

    /// The unsaved-marks question while another file is opening: the file that arrives waits for the
    /// answer; Save gives the open up.
    private static func questionDuringOpen(_ wc: DocumentWindowController, _ dialogs: ScriptedDialogs, one: String, two: String,
                                           three: String, _ watched: Watched) {
        defer { dialogs.held = nil }
        for answer in ["cancel", "save"] {
            Document.testStall = nil
            dialogs.held = nil
            reopen(wc, two)
            let had = texts(wc).count
            addNote(wc, "kept, \(answer)")
            Document.testStall = .init(ms: 1500, on: "openDoc", deadlineMs: 20_000)
            dialogs.answers = ["dontsave"]
            open(wc, three)
            Document.testStall = nil
            var asked: ((String) -> Void)?
            dialogs.held = { asked = $0 }
            watched("a question during an open, \(answer)") {
                let closes = wc.windowShouldClose(wc.window ?? NSWindow())
                pump(limit: 3) { false }
                let up = asked != nil
                check(!closes && up && name(wc) == "two.pdf", "waiting, question: \(name(wc)) stays while it is up")
                asked?(answer)
                pump(limit: 60) { !wc.saver.asking && wc.opening == nil && (answer == "save" || name(wc) == "three.pdf") }
                settle(wc)
            }
            if answer == "cancel" {
                check(name(wc) == "three.pdf", "waiting, question, Cancel: \(name(wc)) is open")
            } else {
                let saved = texts(in: two)
                check(saved.count == had + 1 && saved.contains("kept, save"), "waiting, question, Save: the file has \(saved)")
                check(name(wc) != "three.pdf", "waiting, question, Save: the open was given up (\(name(wc)))")
            }
        }
    }

    /// A document replaced while its worker is in the middle of something: its end is not waited for.
    private static func releases(_ wc: DocumentWindowController, one: String, two: String, _ watched: Watched) {
        Document.testStall = .init(ms: 6000, on: "render", deadlineMs: 20_000)
        reopen(wc, one)
        Document.testStall = nil
        pump(limit: 0.5) { false }
        check(wc.pages.canvas.pendingCount > 0, "waiting: the old document is being rendered")
        watched("letting go of a busy document") { reopen(wc, two) }
        check(name(wc) == "two.pdf", "waiting: \(name(wc)) is open")
        // That end is quick more often than not, so the time alone does not show where it is waited
        // for. With the queue of the releases held, the old worker must still be there.
        pump(limit: 3) { false }
        let n = workers()
        Core.releases.suspend()
        reopen(wc, one)
        pump(limit: 1) { false }
        let held = workers()
        Core.releases.resume()
        pump(limit: 20) { workers() == n }
        let after = workers()
        check(held == n + 1 && after == n, "waiting: workers before a change of document \(n), with the releases held \(held), then \(after)")
    }

    /// The child processes of this one (the document workers).
    private static func workers() -> Int {
        var pids = [pid_t](repeating: 0, count: 256)
        return max(0, Int(proc_listchildpids(getpid(), &pids, Int32(pids.count * MemoryLayout<pid_t>.size))))
    }

    /// XFDF export and import run on the save queue: both are still running when the call returns.
    private static func xfdfInBackground(_ wc: DocumentWindowController, _ dialogs: ScriptedDialogs, dir: String) {
        let file = URL(fileURLWithPath: "\(dir)/marks.xfdf")
        addNote(wc, "exported")
        let n = texts(wc).count
        wc.saver.exportXfdf(to: file)
        let exporting = wc.saver.busy ?? "nothing"
        check(exporting == "exporting to \(file.path)" && !addNote(wc, "late"), "waiting, export: \(exporting)")
        settle(wc)
        check(said(wc) == "exported \(n) mark(s) to marks.xfdf", "waiting, export: “\(said(wc))”")
        wc.pages.marks.undoRedo(undo: true)
        // Text being typed stays through an import.
        wc.pages.marks.ftOpen(id: nil, page: 0, pos: CGPoint(x: 100, y: 600), text: "typing", size: 12, rgb: 0)
        wc.saver.importXfdf(from: file)
        let importing = wc.saver.busy ?? "nothing"
        wc.pages.marks.commitFreeText()
        check(importing == "importing marks.xfdf" && wc.pages.marks.ftEdit != nil, "waiting, import: \(importing), the text box stays open")
        settle(wc)
        check(said(wc).hasPrefix("marks.xfdf: 1 imported") && texts(wc).contains("exported"), "waiting, import: “\(said(wc))”")
        wc.pages.marks.commitFreeText()
        check(texts(wc).contains("typing"), "waiting, import: the text typed meanwhile is a mark (\(texts(wc)))")
    }
}
