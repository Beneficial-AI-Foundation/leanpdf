// SelfTestLinks.swift — the self-test's checks of the External link dialog (task 28.19; ledger
// Decision D28 (8)): what it shows, every way out of it, and what is handed to the web browser. No
// Plan.md section (an issue response, ledger Phase 28); the counterpart of the Tk viewer's
// Smoke/Links.lean.
//
// **No run opens a real address**: the test build is compiled without the call that opens one
// (WebOpener), and a recorder stands in for it here and in the smoke session. The dialog is built but
// never shown: its buttons are pressed and key events are sent to its window, which works without
// ordering it in.

import AppKit
import LeanPdfC

/// Records what the app would have opened (WebOpener.standIn).
@MainActor final class OpenRecorder {
    /// The addresses, in the order they were opened.
    private(set) var opened: [String] = []
    /// What the next openings fail with (nil: they succeed).
    var failure: String?

    /// Takes the place of the browser.
    func install() {
        WebOpener.standIn = { [weak self] url in
            self?.opened.append(url.absoluteString)
            return self?.failure
        }
    }
}

extension LinkDialog {
    /// The ways to answer the dialog that the tests use: a button, a key wherever the focus is, or
    /// the end of the sheet without a button.
    static let testWays = ["cancel", "copy", "open", "return", "enter", "escape", "cmd-period", "close"]

    /// A button by its title.
    func button(_ title: String) -> NSButton? { alert.buttons.first { $0.title == title } }

    /// Sends a key press to the dialog's window, as AppKit does for its key window.
    func sendKey(_ characters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) {
        let w = alert.window
        guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                       windowNumber: w.windowNumber, context: nil, characters: characters,
                                       charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
        else { return }
        // Keys with ⌘ go to the key equivalents first, the others to the view with the focus.
        if flags.contains(.command) { _ = w.performKeyEquivalent(with: e) } else { w.sendEvent(e) }
    }

    /// Answers the dialog in one of `testWays`; false for an unknown way or a missing button.
    func leave(_ way: String) -> Bool {
        let titles = ["cancel": "Cancel", "copy": "Copy Address", "open": "Open in Browser"]
        if let t = titles[way] {
            guard let b = button(t) else { return false }
            b.performClick(nil)
            return true
        }
        switch way {
        case "return": sendKey("\r", 36)
        case "enter": sendKey("\u{3}", 76, .numericPad)
        case "escape": sendKey("\u{1B}", 53)
        case "cmd-period": sendKey(".", 47, .command)
        case "close": finish(.cancel) // what `show(on:)` does when the sheet ends
        default: return false
        }
        return true
    }
}

extension SelfTest {
    /// A web address with characters that a shell or a script would act on.
    static let webAddress = "https://example.org/a%20b?x=1&y=2;z=$HOME(c)%41'd*"
    /// The addresses of `linksPDF`, from the top of the page down; the last also in the outline.
    static let linkAddresses = [
        webAddress, "file:///etc/passwd", "http://example.org/\"-new-window",
        "https://example.org/" + String(repeating: "l", count: 5000) + "/end",
        "https://example.org/a[1]|b", webAddress,
    ]

    /// A one-page PDF with one link per address and an outline item to the last one.
    static func linksPDF(_ addresses: [String] = linkAddresses) -> Data {
        func action(_ a: String) -> String {
            let s = a.map { "()\\".contains($0) ? "\\\($0)" : String($0) }.joined()
            return "/A << /S /URI /URI (\(s)) >>"
        }
        let refs = addresses.indices.map { "\($0 + 6) 0 R" }.joined(separator: " ")
        var objs = [
            "<< /Type /Catalog /Pages 2 0 R /Outlines 4 0 R /PageMode /UseOutlines >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Annots [\(refs)] >>",
            "<< /Type /Outlines /First 5 0 R /Last 5 0 R /Count 1 >>",
            "<< /Title (Web page) /Parent 4 0 R \(action(addresses.last ?? "")) >>",
        ]
        for (i, a) in addresses.enumerated() {
            objs.append("<< /Type /Annot /Subtype /Link /Rect [72 \(700 - 60 * i) 372 \(740 - 60 * i)] \(action(a)) >>")
        }
        var body = "%PDF-1.7\n", xref = "xref\n0 \(objs.count + 1)\n0000000000 65535 f \n"
        for (i, o) in objs.enumerated() {
            xref += String(format: "%010d 00000 n \n", body.utf8.count)
            body += "\(i + 1) 0 obj\n\(o)\nendobj\n"
        }
        let start = body.utf8.count
        return Data((body + xref + "trailer\n<< /Size \(objs.count + 1) /Root 1 0 R >>\nstartxref\n\(start)\n%%EOF\n").utf8)
    }

    /// **The External link dialog** on a document window that is never shown (the module's text).
    static func externalLinks(dir: String) {
        let path = "\(dir)/links.pdf", other = "\(dir)/links-other.pdf"
        guard (try? linksPDF().write(to: URL(fileURLWithPath: path))) != nil,
              (try? textPDF().write(to: URL(fileURLWithPath: other))) != nil else {
            check(false, "links: write \(path)")
            return
        }
        let before = WebOpener.standIn
        defer { WebOpener.standIn = before }
        WebOpener.standIn = nil
        let wc = DocumentWindowController()
        wc.window?.setFrameAutosaveName("")
        wc.window?.isReleasedWhenClosed = false
        wc.window?.contentViewController = nil
        wc.noteRecent = { _ in }
        let pv = wc.pages, t = pv.text
        let pb = NSPasteboard(name: NSPasteboard.Name("org.leanpdf.selftest.links.\(getpid())"))
        defer { pb.releaseGlobally() }
        t.pasteboard = pb
        pv.canvas.scaleOverride = 1
        wc.openFiles([URL(fileURLWithPath: path)])
        settle(wc)
        var got: TextOutcome<PageLinks>? = nil
        t.store.withLinks(0, priority: Int32(LEANPDF_PRIO_CURRENT)) { got = $0 }
        pump(limit: 60) { got != nil }
        guard case .ready(let ls)? = got, ls.links.map(\.text) == linkAddresses else {
            check(false, "links: the generated file's links")
            return
        }
        let web = webAddress, recorder = OpenRecorder()
        func status() -> String { pv.pill.history.last ?? "" }

        /// Checks the address in the dialog that is up, runs `act` in it and leaves it by `way`.
        func answer(_ name: String, _ address: String, _ way: String, _ act: @MainActor (LinkDialog) -> Void = { _ in }) {
            guard let d = t.links.dialog else {
                check(false, "\(name): no dialog")
                return
            }
            let shown = d.field.text.string
            check(shown == address, "\(name): the dialog shows “\(shown.prefix(200))”")
            act(d)
            if ["web address", "file:///etc/passwd", "5000 characters"].contains(name), let v = d.alert.window.contentView,
               let rep = snapshot(v, scale: 2) {
                _ = writePNG(rep, "\(dir)/link-dialog-\(d.field.more != nil ? "long" : LinkDialog.openable(address) ? "web" : "other").png")
            }
            let said = pv.pill.history.count
            check(d.leave(way), "\(name): the dialog has no “\(way)”")
            pump(limit: 20) { pv.pill.history.count > said }
            check(t.links.dialog == nil, "\(name): the dialog is gone")
        }
        /// The same after a click on link `i` of the page.
        func asked(_ name: String, _ i: Int, _ way: String, _ act: @MainActor (LinkDialog) -> Void = { _ in }) {
            let box = ls.links[i].box
            t.links.click(page: 0, x: (box.llx + box.urx) / 2, y: (box.lly + box.ury) / 2)
            pump(limit: 20) { t.links.dialog != nil }
            answer(name, linkAddresses[i], way, act)
        }
        /// Checks everything opened so far.
        func opened(_ name: String, _ want: [String]) {
            check(recorder.opened == want,
                  "\(name): opened \(recorder.opened.map { String($0.prefix(200)) }), expected \(want.count)")
        }

        // 1. The dialog of a web address.
        recorder.install()
        asked("web address", 0, "cancel") { d in
            let titles = d.alert.buttons.map(\.title)
            check(titles == ["Cancel", "Copy Address", "Open in Browser"], "web address: buttons \(titles)")
            let first = d.alert.window.defaultButtonCell?.title ?? "none"
            check(first == "Cancel", "web address: the default button is \(first)")
            let msg = d.alert.informativeText, title = d.alert.messageText
            check(title == "External link" && msg == "This link leads out of the document, to the web "
                  + "address below. The author of the document chose the address, so check it first. Open in Browser "
                  + "hands it to your web browser, another program, which connects to the internet.", "web address: \(msg)")
            let seen = d.field.visible, more = d.field.more != nil
            check(!more && seen.from == 0 && seen.to == 1, "web address: visible \(seen)")
            let items = d.field.text.menu(for: NSEvent())?.items.map(\.title) ?? []
            check(items == ["Copy"], "web address: the text's menu \(items)")
            let drag = TestDrag(files: [other])
            if let w = wc.window as? DocumentWindow {
                let op = drag.drop(on: w).op.rawValue
                check(op == 0, "a file dropped while the dialog is up: operation \(op)")
            }
            drag.release()
            let name = wc.pdf?.url.lastPathComponent ?? "none"
            check(name == "links.pdf", "a file dropped while the dialog is up: \(name) is open")
        }
        check(status() == "external link not followed: \(web)", "Cancel: \(status())")

        // 2. Every way out that opens nothing, with the focus in each place.
        for way in LinkDialog.testWays where way != "open" && way != "copy" {
            for focus in ["nothing", "the text", "Cancel", "Copy Address", "Open in Browser"] {
                let name = "\(way) with the focus on \(focus)"
                asked(name, 0, way) { d in
                    let view: NSView? = focus == "the text" ? d.field.text : d.button(focus)
                    let ok = d.alert.window.makeFirstResponder(view)
                    let there = view == nil || d.alert.window.firstResponder === view
                    check(ok && there, "\(name): the focus did not go there")
                }
                check(status() == "external link not followed: \(web)", "\(name): \(status())")
            }
        }
        asked("Copy", 0, "copy")
        check(status() == "copied the link address to the clipboard (not opened): \(web)", "Copy: \(status())")
        check(pb.string(forType: .string) == web, "Copy: the clipboard")
        opened("after every way out but Open", [])

        // 3. Addresses that cannot be opened.
        for i in [1, 2] {
            let a = linkAddresses[i]
            asked(a, i, "return") { d in
                let titles = d.alert.buttons.map(\.title)
                check(titles == ["Cancel", "Copy Address"], "\(a): buttons \(titles)")
                let msg = d.alert.informativeText
                check(msg == "This link leads out of the document, to the address below. The author of the document "
                      + "chose the address. It can't be opened from here: LeanPDF opens only addresses that start with "
                      + "http:// or https:// and have no quotation mark or backslash. You can copy it.", "\(a): \(msg)")
            }
            var why: String?
            WebOpener.open(a) { why = $0 }
            check(why == "it is not a web address that may be opened", "\(a): the opener refuses it too: \(why ?? "no")")
        }

        // 4. Long addresses.
        let long = linkAddresses[3]
        t.links.confirm("https://example.org/" + String(repeating: "m", count: 500) + "/end")
        if let f = t.links.dialog?.field {
            let seen = f.visible, more = f.more != nil
            check(!more && seen == (0, 1), "500 characters: visible \(seen)")
        }
        asked("5000 characters", 3, "cancel") { d in
            let f = d.field
            let line = f.more?.stringValue ?? "none"
            check(line == "The address has \(long.count) characters and does not fit here: scroll down to read all of it.",
                  "5000 characters: hint \(line)")
            let start = f.visible, bar = f.scroll.verticalScroller?.isHidden == false
            check(start.from == 0 && start.to < 0.5 && bar, "5000 characters: starts at \(start), scroll bar \(bar)")
            for view in [f.text, d.button("Cancel")] as [NSView?] {
                let name = view === f.text ? "in the text" : "on Cancel"
                _ = d.alert.window.makeFirstResponder(view)
                for _ in 0..<20 { d.sendKey("\u{F72D}", 121, .function) }
                let down = f.visible
                check(down.to == 1, "5000 characters: Page Down \(name) ends at \(down)")
                d.sendKey("\u{F729}", 115, .function)
                let home = f.visible
                check(home.from == 0, "5000 characters: Home \(name) goes to \(home)")
                d.sendKey("\u{F72B}", 119, .function)
                let end = f.visible
                check(end.to == 1, "5000 characters: End \(name) goes to \(end)")
                d.sendKey("\u{F729}", 115, .function)
            }
        }
        check(status() == "external link not followed: \(long.prefix(119))…", "5000 characters: \(status())")
        let edge = String(repeating: "a", count: 120)
        check(LinkController.statusAddress(edge) == edge
              && LinkController.statusAddress(edge + "a") == String(repeating: "a", count: 119) + "…",
              "the status shows up to 120 characters")
        opened("before Open", [])

        // 5. Without a stand-in nothing is opened.
        WebOpener.standIn = nil
        asked("no stand-in", 0, "open")
        check(status() == "cannot open the address: the test program opens nothing without a stand-in",
              "no stand-in: \(status())")
        recorder.install()

        // 6. Open in Browser: once, with exactly the shown text.
        asked("Open", 0, "open")
        check(status() == "opened in the browser: \(web)", "Open: \(status())")
        opened("Open", [web])
        asked("a second click asks again", 0, "cancel")
        opened("a second click asks again", [web])
        asked("Open a long address", 3, "open")
        opened("Open a long address", [web, long])
        t.links.confirm(web)
        if let d = t.links.dialog {
            d.button("Open in Browser")?.performClick(nil)
            d.button("Open in Browser")?.performClick(nil)
            _ = d.leave("return")
        }
        var queueDone = false
        DispatchQueue.main.async { queueDone = true }
        pump(limit: 20) { queueDone }
        opened("one dialog answers once", [web, long, web])
        let rows = wc.sidebar.outline.rows.count
        check(rows == 1, "outline item: \(rows) rows")
        if rows == 1 {
            wc.sidebar.outline.activate(0)
            answer("outline item: Return", web, "return")
            opened("outline item: Return", [web, long, web])
            wc.sidebar.outline.activate(0)
            answer("outline item: Open", web, "open")
            opened("outline item: Open", [web, long, web, web])
        }

        // 7. Failures: the browser's, and an address macOS would change.
        recorder.failure = "no program opens it"
        asked("a failure", 0, "open")
        check(status() == "cannot open the address: no program opens it", "a failure: \(status())")
        recorder.failure = nil
        let count = recorder.opened.count
        asked("an address macOS would change", 4, "open")
        check(status() == "cannot open the address: macOS would change its text "
              + "(a character in it would have to be written as %XX)", "an address macOS would change: \(status())")
        check(recorder.opened.count == count, "an address macOS would change was opened")
        for a in [web, "HTTPS://EXAMPLE.ORG/", "https://user:secret@example.org/", "http://[::1]/", "http:///etc/passwd", long] {
            let u = WebOpener.url(for: a)
            let text = u?.absoluteString ?? "none", file = u?.isFileURL ?? true
            check(text == a && !file, "the URL of \(a.prefix(60)): \(text.prefix(60))")
        }
        for a in ["http://x/a[1]", "http://x/a|b", "http://x/^", "http://x/100%", "http://x/%zz", "http://x/{a}",
                  "http://x/`", "http://x/<a>", "http://x/#a#b", "file:///etc/passwd", "/etc/passwd", ""] {
            check(WebOpener.url(for: a) == nil, "a URL for \(a)")
        }

        // 8. Another document takes the dialog down unanswered.
        t.links.confirm(web)
        let up = t.links.dialog, said = pv.pill.history.count
        wc.openFiles([URL(fileURLWithPath: other)], dropped: false) // from Finder, which no dialog stops
        settle(wc)
        let name = wc.pdf?.url.lastPathComponent ?? "none", gone = t.links.dialog == nil
        check(name == "links-other.pdf" && gone, "another document: \(name) is open, the dialog is gone: \(gone)")
        up?.button("Open in Browser")?.performClick(nil)
        queueDone = false
        DispatchQueue.main.async { queueDone = true }
        pump(limit: 20) { queueDone }
        let late = pv.pill.history.dropFirst(said).contains { $0.hasPrefix("opened in the browser") }
        check(recorder.opened.count == count && !late, "another document: the old dialog opened its address")
        let shown = NSApp.windows.filter(\.isVisible).count
        check(shown == 0, "links: \(shown) windows are visible")
        say("external links: \(recorder.opened.count) openings recorded, none real; Cancel, Return, Enter, Escape, ⌘., "
            + "closing and Copy open nothing")
        pv.show(nil)
    }
}
