// AppDelegate.swift — application life cycle: menubar, the document window, files from Finder
// and `open -a`, About and Quit (task 11.3b); the unsaved-marks question before quitting and
// before opening another file (task 11.3e2); files from Finder and the Dock icon by the rules of a
// drop (task 28.13). Plan.md §6 Phase 11; SRC/DOC/macos-design.md §2
// (application menu, NSOpenPanel, the bundle's open-with).

import AppKit
import LeanPdfC

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation,
    LeanPdfCommandTarget
{
    /// The running delegate (window controllers forward app-level commands to it).
    static weak var shared: AppDelegate?

    private var controller: DocumentWindowController?
    private var launched = false
    private var pending: [URL] = []
    private let initialPath: String?
    /// Brings a document window to the front (the self-test, which shows none, replaces it).
    var present: (DocumentWindowController) -> Void = { $0.showWindow(nil) }
    /// Tells AppKit whether to quit after the questions (the self-test replaces it).
    var replyToQuit: (Bool) -> Void = { NSApp.reply(toApplicationShouldTerminate: $0) }

    init(initialPath: String?) {
        self.initialPath = initialPath
        super.init()
        AppDelegate.shared = self
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let (menu, _) = MainMenu.build() else {
            Sheets.error("LeanPDF cannot start", detail: "The menu tables could not be read from the core.", on: nil)
            NSApp.terminate(nil)
            return
        }
        NSApp.mainMenu = menu
        if let problem = Core.configureWorker() {
            Sheets.error("LeanPDF cannot render documents", detail: problem, on: nil)
        }
        let wc = ensureWindow()
        present(wc)
        NSApp.activate()
        finishLaunch(wc)
    }

    /// The end of the launch: `wc` is the document window, and what the app was started with opens
    /// in it, else the open panel asks.
    func finishLaunch(_ wc: DocumentWindowController) {
        controller = wc
        launched = true
        if !pending.isEmpty {
            wc.openFiles(pending, dropped: false)
        } else if let path = initialPath {
            wc.open(URL(fileURLWithPath: path))
        } else {
            Sheets.openPDF(on: wc.window) { url in wc.open(url) }
        }
        pending = []
    }

    /// Files from Finder, the Dock or `open -a LeanPDF FILE` (one window: one file), by the rules
    /// of a drop on the window (DocumentWindowController.openFiles, D28 (3)) with two differences:
    /// a file without a `.pdf` name opens when there is no other, and an open sheet (the open panel
    /// of an empty window) does not refuse them.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard !urls.isEmpty else { return }
        if !launched {
            pending = urls
            return
        }
        let wc = ensureWindow()
        wc.openFiles(urls, dropped: false)
        present(wc)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// ⌘Q with unsaved marks: each document window asks Save / Don't Save / Cancel in turn
    /// (Viewer: confirmDiscard "quitting"); Cancel, or a failed save, keeps the app running. Text
    /// being typed becomes a mark first, so that it is asked about.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if let c = controller, c.pages.refusesUse() { // a save, an export or an import runs (task 29.12b)
            present(c)
            return .terminateCancel
        }
        controller?.settleEdits()
        let windows = [controller].compactMap { $0 }.filter { $0.window != nil && $0.pages.marks.dirty }
        guard !windows.isEmpty else {
            controller?.dropOpening()
            return .terminateNow
        }
        askInTurn(windows[...]) { [weak self] go in
            if go { self?.controller?.dropOpening() }
            self?.replyToQuit(go)
        }
        return .terminateLater
    }

    /// Asks each window in turn; stops at the first that does not go on.
    private func askInTurn(_ ws: ArraySlice<DocumentWindowController>, done: @escaping @MainActor (Bool) -> Void) {
        guard let first = ws.first else { done(true); return }
        present(first)
        first.confirmQuit { [weak self] go in
            if go, let self { self.askInTurn(ws.dropFirst(), done: done) } else { done(false) }
        }
    }

    private func ensureWindow() -> DocumentWindowController {
        if let c = controller, c.window != nil { return c }
        let c = DocumentWindowController()
        controller = c
        return c
    }

    /// Application-level commands (Open, Quit, About), also when no window is open.
    func perform(_ cmd: Int) {
        switch cmd {
        case Commands.id(LEANPDF_CMD_OPEN_FILE):
            let wc = ensureWindow()
            present(wc)
            if wc.pages.refusesUse() { return }
            // The unsaved-marks question comes before the panel (Viewer.openDialog).
            wc.settleEdits()
            wc.saver.confirmDiscard("opening another file") { [weak wc] go in
                guard go, let wc else { return }
                Sheets.openPDF(on: wc.window) { [weak wc] url in wc?.openConfirmed(url) }
            }
        case Commands.id(LEANPDF_CMD_QUIT):
            NSApp.terminate(nil)
        case Commands.id(LEANPDF_CMD_ABOUT):
            // Task 19.8 (LIN-5): the version is Menu.appVersion, not the bundle's (the build
            // number is left out); the credits name the licence and link the source and store.
            NSApp.orderFrontStandardAboutPanel(options: [
                .applicationName: Chrome.appName(),
                .applicationVersion: Chrome.appVersion(),
                .version: "",
                .credits: Self.aboutCredits(Chrome.aboutDetail()),
            ])
        default:
            break // not an application-level command
        }
    }

    /// The About panel's credits (Menu.aboutCredits): small system text, every `https://` URL
    /// in it a link (task 19.8).
    static func aboutCredits(_ text: String) -> NSAttributedString {
        let s = NSMutableAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.labelColor,
        ])
        let ns = text as NSString
        var from = 0
        while from < ns.length {
            let r = ns.range(of: "https://", range: NSRange(location: from, length: ns.length - from))
            if r.location == NSNotFound { break }
            var end = r.location
            while end < ns.length, let u = UnicodeScalar(ns.character(at: end)),
                  !CharacterSet.whitespacesAndNewlines.contains(u) { end += 1 }
            let range = NSRange(location: r.location, length: end - r.location)
            if let url = URL(string: ns.substring(with: range)) { s.addAttribute(.link, value: url, range: range) }
            from = end
        }
        return s
    }

    @objc func performLeanPdfCommand(_ sender: Any?) {
        let cmd = (sender as? NSMenuItem)?.tag ?? -1
        if isEnabled(cmd) { perform(cmd) }
    }

    @objc func performLeanPdfAction(_ sender: Any?) {}

    /// Without a document window: the exported rule for "no document" (Open, Quit, About).
    private func isEnabled(_ cmd: Int) -> Bool {
        guard Commands.implemented.contains(cmd), let st = Chrome.states(leanpdf_ctx()),
              cmd >= 0, cmd < st.commandEnabled.count else { return false }
        return st.commandEnabled[cmd]
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == MainMenu.commandSelector { return isEnabled(item.tag) }
        if item.action == MainMenu.actionSelector { return false }
        return true
    }
}
