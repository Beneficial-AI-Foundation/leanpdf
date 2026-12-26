// DocumentWindowController.swift — the document window: unified toolbar, split view with the
// sidebar and the page area, command routing and enabled states (task 11.3b); the zoom and
// rotation commands, the zoom drop-down and the page view's keys (task 11.3c1); view modes and
// spreads, the page field, back/forward, open settings, the subtitle `page k/n · zoom`, the
// titlebar flags for repaired and encrypted files (task 11.3c2); Copy, Select All, Find and Find
// next / previous, the search field and the external-link sheet's window (task 11.3d1); the
// sidebar's panels, the page mode's panel, native full screen with the identity line (task
// 11.3d2, SidebarViewController, FullScreen.swift); Save, Save As…, XFDF import / export, the
// unsaved-marks question on close and on opening another file, the reopen after Save keeping
// the view (task 11.3e2, SaveController); files dropped on the window (task 28.13, FileDrop.swift);
// opening in the background, and what waits for a save or an open (task 29.12b).
// Plan.md §6 Phase 11; SRC/DOC/macos-design.md §2 (window with full-size content view, unified
// toolbar, title = document name with proxy icon; NSSplitViewController sidebar) and §3
// decision 1 (enabled rules from the exported Menu.Ctx table).

import AppKit
import LeanPdfC

final class DocumentWindowController: NSWindowController, NSWindowDelegate, NSMenuItemValidation,
    NSToolbarItemValidation, LeanPdfCommandTarget, ZoomPresetTarget, ViewChoiceTarget, MarksCommandTarget,
    SaveHost
{
    let pages = PageViewController()
    let sidebar = SidebarViewController()
    private let split = NSSplitViewController()
    private var sidebarItem: NSSplitViewItem?
    private var chromeToolbar: DocumentToolbar?
    /// The open PDF (not NSWindowController.document, which is for NSDocument).
    private(set) var pdf: Document?
    private var states: ChromeStates?
    private var flagsAccessory: NSTitlebarAccessoryViewController?
    /// The 12.5 identity line in full screen (task 11.3d2).
    private var identity: IdentityLine?
    /// The document's `/PageMode /FullScreen` put the window in full screen: leaving applies
    /// `/NonFullScreenPageMode` to the sidebar (Viewer.setFullScreen).
    private var documentFullScreen = false
    /// Save, Save As…, XFDF and the unsaved-marks question (task 11.3e2), with sheets on this
    /// window.
    private(set) var saver = SaveController(dialogs: SheetDialogs(window: { nil }))
    /// The unsaved-marks question was answered for this close (the next close goes through).
    private var closeConfirmed = false
    /// Whether a sheet or a dialog is up (the External link dialog also when the self-test only
    /// builds it): a file dropped then is refused (the self-test, which shows none, replaces it).
    lazy var modalUp: () -> Bool = { [weak self] in
        self?.window?.attachedSheet != nil || NSApp.modalWindow != nil || self?.pages.text.links.dialog != nil
    }
    /// Notes an opened file as recent (the self-test and the smoke session replace it: their files
    /// are not the user's).
    var noteRecent: (URL) -> Void = { NSDocumentController.shared.noteNewRecentDocumentURL($0) }
    /// Shows why a file could not be opened: its title and the reason (the tests, which show no
    /// sheet, replace it).
    lazy var showOpenError: (String, String) -> Void = { [weak self] title, detail in
        Sheets.error(title, detail: detail, on: self?.window)
    }

    /// An open that runs (task 29.12b), until its document is shown, it fails or it is given up.
    private final class PendingOpen {
        let url: URL
        /// The view to keep: the reopen after a save.
        let keep: KeptView?
        let started = Core.nowMs()
        /// Runs once with whether the document is shown.
        let done: @MainActor (Bool) -> Void
        var id: leanpdf_request_id = 0
        /// The outcome, when it came while a question about the shown document was up.
        var arrived: Result<Document, Document.OpenError>?

        init(_ url: URL, keep: KeptView?, done: @escaping @MainActor (Bool) -> Void) {
            self.url = url
            self.keep = keep
            self.done = done
        }
    }
    private var pending: PendingOpen?
    /// The file being opened (nil: none).
    var opening: URL? { pending?.url }

    /// The editor of the window's text fields: a file dropped on one opens, no path is typed.
    private lazy var fieldText: FileDropTextView = {
        let t = FileDropTextView(frame: .zero)
        t.isFieldEditor = true
        return t
    }()

    init() {
        let window = DocumentWindow(
            contentRect: NSRect(x: 0, y: 0, width: 980, height: 1000),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: true)
        window.title = Chrome.appName()
        window.toolbarStyle = .unified
        window.titlebarSeparatorStyle = .automatic
        window.minSize = NSSize(width: 480, height: 360)
        window.tabbingMode = .disallowed // window tabs are a later issue (#13)
        super.init(window: window)
        window.delegate = self
        window.registerForDraggedTypes([.fileURL]) // DocumentWindow: the whole window (task 28.13)

        let side = NSSplitViewItem(sidebarWithViewController: sidebar)
        side.canCollapse = true
        side.isCollapsed = true
        side.minimumThickness = 180
        side.maximumThickness = 360
        let content = NSSplitViewItem(viewController: pages)
        #if compiler(>=6.2) // the macOS 26 SDK (Xcode 26) ships with Swift 6.2
        if #available(macOS 26, *) {
            // Liquid Glass: the sidebar floats over the page view, which extends under it; the
            // sidebar is then the scroll view's left inset, and the pages are laid out, centred
            // and scrolled right of it (task 28.10, CenteringClipView, canvasSize).
            content.automaticallyAdjustsSafeAreaInsets = true
        }
        #endif
        split.addSplitViewItem(side)
        split.addSplitViewItem(content)
        sidebarItem = side
        window.contentViewController = split
        window.setContentSize(NSSize(width: 980, height: 1000))

        if let tb = DocumentToolbar(identifier: "org.leanpdf.document") {
            chromeToolbar = tb
            window.toolbar = tb.toolbar
        }
        pages.canvas.onCurrentPageChange = { [weak self] _ in self?.updateChrome() }
        chromeToolbar?.onPageEntry = { [weak self] text in self?.pageEntry(text) }
        chromeToolbar?.onPageCancel = { [weak self] in self?.pageFieldDone() }
        chromeToolbar?.onPageLeave = { [weak self] in self?.revertPageField() }
        pages.onViewChange = { [weak self] in self?.updateChrome() }
        wireText()
        pages.canvas.onKeyCommand = { [weak self] cmd in self?.run(cmd) ?? false }
        pages.canvas.onError = { [weak self] message in
            guard let self else { return }
            Sheets.error("Cannot show the document", detail: message, on: self.window)
        }
        window.collectionBehavior.insert(.fullScreenPrimary)
        identity = IdentityLine(pages: pages)
        wireSidebar()
        saver = SaveController(dialogs: SheetDialogs(window: { [weak self] in self?.window }))
        saver.host = self
        window.center()
        window.setFrameAutosaveName("LeanPDFDocumentWindow")
        updateChrome()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Opens `url` in this window after the unsaved-marks question (Viewer.openDialog:
    /// confirmDiscard "opening another file"); errors from the C API appear as a sheet. `loaded`
    /// runs once the file is open (not when the user cancelled or it could not be opened). Refused
    /// while a save runs.
    func open(_ url: URL, loaded: (@MainActor () -> Void)? = nil) {
        if pages.refusesUse() { return }
        settleEdits()
        saver.confirmDiscard("opening another file") { [weak self] go in
            guard go, let self else { return }
            self.load(url) { if $0 { loaded?() } }
        }
    }

    /// Before another file opens (D28 (3)), a close and quitting (task 28.c4): the open text box is committed and the open note
    /// closed as by a click away, so that what was typed is a mark and the unsaved-marks question
    /// counts it.
    func settleEdits() {
        pages.marks.endGesture()
        pages.marks.commitFreeText()
        pages.marks.noteCloseWithoutSave(.away, shown: pages.marks.noteEditor.text)
    }

    /// Before the marks are written (Save, Save As…, the export; task 28.c7): the open text box is
    /// committed and a note being edited is saved as by its Save button, so that what was typed is
    /// written. A note that is only shown stays as it is.
    func storeEdits() {
        pages.marks.endGesture()
        pages.marks.commitFreeText()
        if pages.marks.noteEditing { pages.marks.noteEvent(Int32(LEANPDF_NOTE_EV_SAVE_BUTTON)) }
    }

    /// What the files `urls` would do here (FileDrop.choose with the open file).
    func choose(_ urls: [URL], count: Int? = nil, dropped: Bool = true) -> FileChoice {
        FileDrop.choose(urls, count: count, current: pdf?.url, anyName: !dropped)
    }

    /// **Files from outside** (D28 (3)): dropped on the window, or (`dropped` false) from Finder, the
    /// Dock icon or `open -a`. One opens, through `open`; the pill says how many were ignored, or why
    /// none opens. A drop is refused while a sheet or a dialog is up. `count`: FileDrop.read.
    func openFiles(_ urls: [URL], count: Int? = nil, dropped: Bool = true) {
        if dropped && modalUp() { return }
        switch choose(urls, count: count, dropped: dropped) {
        case .none:
            break
        case .refuse(let why):
            pages.pill.show(why)
        case .open(let url, let ignored):
            open(url) { [weak self] in
                guard ignored > 0, let pill = self?.pages.pill else { return }
                // After the notes the document itself gave.
                let notes = pill.message.isEmpty ? "" : "\(pill.message); "
                pill.show("\(notes)opened \(FileDrop.shown(url)); \(FileDrop.ignoredText(ignored))")
            }
        }
    }

    /// The text fields' editor (the page field and the search field).
    func windowWillReturnFieldEditor(_ sender: NSWindow, to client: Any?) -> Any? { fieldText }

    /// Opens `url` once the unsaved-marks question was answered already (File → Open…).
    func openConfirmed(_ url: URL) { if !pages.refusesUse() { load(url) } }

    /// The reopen after Save (task 11.3e2; Viewer.afterWrite): the written file, keeping the
    /// view mode, zoom, rotation, page, sidebar and layers (9.r8) as they are when it is there.
    func reopenAfterSave(_ url: URL, keep: KeptView?, done: @escaping @MainActor (Bool) -> Void) {
        load(url, keep: keep, done: done)
    }

    /// Gives up the open that runs, if any: its worker is stopped and its document, should it be there
    /// already, is dropped. Never waits.
    func dropOpening() {
        guard let p = pending else { return }
        pending = nil
        pages.opening = nil
        leanpdf_open_cancel(p.id)
        updateChrome()
        p.done(false)
    }

    /// The questions about the shown document are over: a document that arrived meanwhile is shown.
    func questionsOver() {
        if let p = pending, let r = p.arrived { arrived(p, r) }
    }

    /// Loads `url` into this window (no question); `keep`: the reopen after Save. In the background
    /// (task 29.12b): until the document is there the window goes on with the one it shows, whose marks
    /// cannot be changed any more (PageViewController.opening), and after 0.1 s it says `opening
    /// NAME...`. An open that still runs is given up for this one. `done` gets whether `url` is shown.
    private func load(_ url: URL, keep: KeptView? = nil, done: @escaping @MainActor (Bool) -> Void = { _ in }) {
        dropOpening()
        let p = PendingOpen(url, keep: keep, done: done)
        pending = p
        if pages.saving == nil { pages.opening = "opening \(FileDrop.shown(url))" }
        p.id = Document.open(url) { [weak self] result in
            if let self, let result { self.arrived(p, result) }
        }
    }

    /// The outcome of the open `p`. While a question about the shown document is up it waits: the
    /// answer (Save) is about that document. Nothing when `p` was given up.
    private func arrived(_ p: PendingOpen, _ result: Result<Document, Document.OpenError>) {
        guard pending === p else { return }
        if saver.asking, pages.saving == nil { // (else it is the reopen after the save that was asked for)
            p.arrived = result
            return
        }
        pending = nil
        pages.opening = nil
        switch result {
        case .success(let doc):
            NSLog("LeanPDF: opened %@ (%d pages) in %.1f ms", p.url.lastPathComponent, doc.pageCount,
                  Core.nowMs() - p.started)
            show(doc, keep: p.keep.map { pages.keptView ?? $0 })
            p.done(true)
        case .failure(let e):
            updateChrome()
            showOpenError("“\(p.url.lastPathComponent)” could not be opened.", e.message)
            p.done(false)
        }
    }

    /// Shows the opened document `doc` in this window; `keep`: the reopen after Save.
    private func show(_ doc: Document, keep: KeptView?) {
        let url = doc.url
        // The reopen after a save keeps the layers' state (Tk 9.r11b).
        if keep != nil { doc.layers = pdf?.layers }
        pdf = doc
        window?.representedURL = url
        // `/DisplayDocTitle`: the document's `/Title` instead of the file name (task 9.r8).
        window?.title = doc.settings.title ?? url.lastPathComponent
        setFlags(repaired: doc.repaired, encrypted: doc.encrypted)
        pages.show(doc, keep: keep)
        sidebar.show(doc, pages: pages, keep: keep != nil)
        if keep == nil, doc.settings.centerWindow { window?.center() }
        window?.makeFirstResponder(pages.canvas)
        noteRecent(url)
        doc.loadLabels { [weak self, weak doc] in
            guard let self, let doc, self.pdf === doc else { return }
            self.sidebar.labelsArrived()
            self.updateChrome()
        }
        updateChrome()
        if keep == nil { applyFullScreenSetting(doc) }
    }

    /// Task 11.3d1: the search field runs Find; the selection's changes update Copy's state;
    /// the external-link sheet attaches to this window.
    private func wireText() {
        chromeToolbar?.onSearch = { [weak self] text, forward in
            guard let self, self.pdf != nil, !self.pages.refusesUse() else { return }
            self.pages.text.find.step(raw: text, forward: forward)
        }
        chromeToolbar?.onSearchCancel = { [weak self] in
            guard let self else { return }
            self.pages.text.find.close()
            self.window?.makeFirstResponder(self.pages.canvas)
        }
        chromeToolbar?.onSearchClear = { [weak self] in self?.pages.text.find.close() }
        let marksSel = pages.text.onSelectionChange
        pages.text.onSelectionChange = { [weak self] in
            marksSel?()
            self?.updateChrome()
        }
        pages.text.sheetWindow = { [weak self] in self?.window }
        // Task 11.3e1: marks change the edited dot, the Edit menu and the pressed tool; the
        // tools' pop-overs anchor to their buttons; Escape goes through the marks first.
        pages.marks.onChange = { [weak self] in self?.updateChrome() }
        pages.marks.toolbarItem = { [weak self] t in self?.chromeToolbar?.item(forTool: t) }
        pages.canvas.onEscape = { [weak self] in
            self?.escapeKey()
            return true
        }
    }

    /// Copy, Select All, Undo and Redo while text is being edited (the search or page field,
    /// the note editor, a free-text box) act on that text, not on the page's (task 11.3e1: the
    /// menu's commands reach this controller from the note popover's window too).
    private var fieldEditor: NSTextView? {
        let r = NSApp.keyWindow?.firstResponder ?? window?.firstResponder
        guard let t = r as? NSTextView, t.isEditable else { return nil }
        return t
    }

    /// Escape on the page view (Viewer.escape): the marks close their topmost transient and
    /// dismiss the bubble; when nothing was open, Escape leaves full screen.
    private func escapeKey() {
        if !pages.marks.escape(), let w = window, w.styleMask.contains(.fullScreen) {
            w.toggleFullScreen(nil)
        }
    }

    // MARK: marks (task 11.3e1)

    /// An entry of the highlight-colour submenu: `highlight COLOR` (Viewer.highlight).
    @objc func chooseHighlightColor(_ sender: Any?) {
        guard pdf != nil, let tag = (sender as? NSMenuItem)?.tag, (0..<5).contains(tag), !pages.refusesUse() else { return }
        pages.marks.highlight(Int32(tag))
        updateChrome()
    }

    /// A tool button of the toolbar (Viewer.tool).
    @objc func performLeanPdfTool(_ sender: Any?) {
        guard pdf != nil, let tag = (sender as? NSToolbarItem)?.tag ?? (sender as? NSMenuItem)?.tag, tag >= 0,
              !pages.refusesUse() else { return }
        pages.marks.tool(Int32(tag))
        updateChrome()
    }

    // MARK: titlebar flags

    /// The persistent flags (SRC/DOC/macos-design.md §2): a small titlebar accessory saying the file
    /// was repaired and / or is encrypted; none for a plain file.
    private func setFlags(repaired: Bool, encrypted: Bool) {
        if let old = flagsAccessory, let i = window?.titlebarAccessoryViewControllers.firstIndex(of: old) {
            window?.removeTitlebarAccessoryViewController(at: i)
        }
        flagsAccessory = nil
        guard let window, let view = Self.flagsView(repaired: repaired, encrypted: encrypted) else { return }
        let acc = NSTitlebarAccessoryViewController()
        acc.view = view
        acc.layoutAttribute = .trailing
        #if compiler(>=6.2) // the macOS 26 SDK: the scroll-edge effect under the accessory
        if #available(macOS 26.1, *) { acc.preferredScrollEdgeEffectStyle = .soft }
        #endif
        window.addTitlebarAccessoryViewController(acc)
        flagsAccessory = acc
    }

    /// The flags' view (nil: nothing to flag). Each flag is an SF Symbol and a word, with a
    /// tooltip that says what it means.
    static func flagsView(repaired: Bool, encrypted: Bool) -> NSView? {
        var views: [NSView] = []
        func flag(_ symbol: String, _ text: String, _ tip: String) {
            let image = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: text) ?? NSImage())
            image.contentTintColor = .secondaryLabelColor
            let label = NSTextField(labelWithString: text)
            label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            label.textColor = .secondaryLabelColor
            let stack = NSStackView(views: [image, label])
            stack.spacing = 3
            stack.toolTip = tip
            stack.setAccessibilityElement(true)
            stack.setAccessibilityLabel("\(text): \(tip)")
            views.append(stack)
        }
        if repaired {
            flag("wrench.adjustable", "Repaired",
                 "The file is damaged; it was opened by the repair path and may not show as its author intended.")
        }
        if encrypted {
            flag("lock", "Encrypted", "The file is encrypted (opened with the empty user password).")
        }
        guard !views.isEmpty else { return nil }
        let stack = NSStackView(views: views)
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 8, bottom: 0, right: 10)
        stack.frame = NSRect(origin: .zero, size: stack.fittingSize)
        return stack
    }

    // MARK: chrome states

    /// What the enabled rules look at (Viewer.menuCtx): first and last spread, history.
    private func context() -> leanpdf_ctx {
        var c = Self.context(pdf: pdf, pages: pages)
        if c.has_doc { c.has_outline = sidebar.content.has_outline }
        return c
    }

    /// Menu.Ctx of a page view (the self-test checks it without a window).
    static func context(pdf: Document?, pages: PageViewController) -> leanpdf_ctx {
        var c = leanpdf_ctx()
        if let doc = pdf, doc.pageCount > 0 {
            let page = pages.canvas.currentPage
            c.has_doc = true
            c.page = page
            c.pages = doc.pageCount
            if let info = pages.spreadInfo {
                c.on_first = info.spread == 0
                c.on_last = info.spread + 1 >= info.spread_count
            }
            c.can_back = pages.history.canBack
            c.can_forward = pages.history.canForward
            c.has_sel = pages.text.selection != nil
            // Task 11.3e1: the selected mark, undo / redo and unsaved changes (the store).
            c.has_mark = pages.marks.markSel != nil
            if let st = pages.marks.model?.state {
                c.dirty = st.dirty != 0
                c.can_undo = st.can_undo != 0
                c.can_redo = st.can_redo != 0
            }
        }
        return c
    }

    /// The window subtitle: the page as the Tk title shows it (Links.pageText, with labels) and
    /// the zoom, `page iii (3/120) · 150%`.
    static func subtitle(pdf: Document?, pages: PageViewController) -> String {
        guard let doc = pdf, doc.pageCount > 0 else { return "" }
        let text = PageText.of(labels: doc.labels, page: pages.canvas.currentPage, pages: doc.pageCount)
        return text + (pages.shownPct.map { " · \($0)%" } ?? "")
    }

    /// Recomputes enabled states (leanpdf_view_states), the page field, the view-mode and zoom
    /// drop-downs and the subtitle.
    func updateChrome() {
        states = Chrome.states(context())
        if let st = states { chromeToolbar?.apply(st) }
        if let doc = pdf, doc.pageCount > 0 {
            let f = PageText.field(labels: doc.labels, page: pages.canvas.currentPage, pages: doc.pageCount)
            chromeToolbar?.fitPageField(labels: doc.labels, pages: doc.pageCount)
            chromeToolbar?.setPage(entry: f.entry, of: f.of)
        } else {
            chromeToolbar?.setPage(entry: "", of: "", force: true)
        }
        window?.subtitle = pages.saving == nil && pages.opening != nil ? pages.activity ?? Self.subtitle(pdf: pdf, pages: pages)
            : Self.subtitle(pdf: pdf, pages: pages)
        chromeToolbar?.setZoom(pages.canvas.zoomChoice)
        chromeToolbar?.setViewChoice(pages.canvas.modes.choice)
        sidebar.isShown = !(sidebarItem?.isCollapsed ?? true)
        sidebar.sync()
        // Task 11.3e1: the edited dot (unsaved marks) and the pressed tool.
        window?.isDocumentEdited = pdf != nil && pages.marks.dirty
        chromeToolbar?.setPressedTool(Int32(pages.marks.pressedTool))
    }

    // MARK: page field (Toolbar.pageEntry)

    /// Return in the page field (Viewer.pageEntry): a label or number jumps there (recorded in
    /// the history); an invalid entry reverts the field and the pill says why.
    private func pageEntry(_ text: String) {
        pages.pageEntry(text)
        pageFieldDone()
    }

    /// Leaves the page field: its text shows the current page again, the page view has the
    /// focus.
    private func pageFieldDone() {
        window?.makeFirstResponder(pages.canvas)
        revertPageField()
    }

    /// The page field shows the current page again.
    private func revertPageField() {
        if let doc = pdf, doc.pageCount > 0 {
            let f = PageText.field(labels: doc.labels, page: pages.canvas.currentPage, pages: doc.pageCount)
            chromeToolbar?.setPage(entry: f.entry, of: f.of, force: true)
        }
        updateChrome()
    }

    /// Whether a command can run now: the exported rule and this shell implements it.
    func isEnabled(_ cmd: Int) -> Bool {
        guard Commands.implemented.contains(cmd), let st = states, cmd >= 0,
              cmd < st.commandEnabled.count else { return false }
        return st.commandEnabled[cmd]
    }

    // MARK: commands

    @objc func performLeanPdfCommand(_ sender: Any?) {
        let cmd = (sender as? NSMenuItem)?.tag ?? (sender as? NSToolbarItem)?.tag ?? -1
        _ = run(cmd)
    }

    /// Runs command `cmd` when it is enabled (menu, toolbar, or a page-view key); returns
    /// whether it ran. Zoom and rotation from the menu and keys anchor at the window centre.
    @discardableResult
    func run(_ cmd: Int) -> Bool {
        if let ed = fieldEditor {
            if cmd == Commands.id(LEANPDF_CMD_COPY) { ed.copy(nil); return true }
            if cmd == Commands.id(LEANPDF_CMD_SELECT_ALL) { ed.selectAll(nil); return true }
            if cmd == Commands.id(LEANPDF_CMD_UNDO) { ed.undoManager?.undo(); return true }
            if cmd == Commands.id(LEANPDF_CMD_REDO) { ed.undoManager?.redo(); return true }
        }
        guard isEnabled(cmd) else { return false }
        // During a save only looking at the document goes on (task 29.12b, Viewer.handleBusy).
        if !Commands.onlyLook.contains(cmd), pages.refusesUse() { return true }
        guard pdf != nil else {
            AppDelegate.shared?.perform(cmd)
            return true
        }
        guard Self.perform(cmd, pages: pages) else {
            switch cmd {
            case Commands.id(LEANPDF_CMD_CLOSE):
                window?.performClose(nil)
            case Commands.id(LEANPDF_CMD_OUTLINE):
                toggleSidebarPanel()
            case Commands.id(LEANPDF_CMD_GOTO_PAGE):
                chromeToolbar?.focusPageField(in: window)
            case Commands.id(LEANPDF_CMD_FIND):
                chromeToolbar?.focusSearch(in: window)
            case Commands.id(LEANPDF_CMD_SAVE), Commands.id(LEANPDF_CMD_SAVE_AS), Commands.id(LEANPDF_CMD_EXPORT_XFDF),
                 Commands.id(LEANPDF_CMD_IMPORT_XFDF):
                if pages.refusesEdit() { break } // an open runs
                saverCommand(cmd)
            default:
                AppDelegate.shared?.perform(cmd)
            }
            updateChrome()
            return true
        }
        updateChrome()
        return true
    }

    /// Save, Save As… and XFDF.
    private func saverCommand(_ cmd: Int) {
        switch cmd {
        case Commands.id(LEANPDF_CMD_SAVE):
            storeEdits() // the reopen after it would drop the text (28.c4)
            saver.save()
        case Commands.id(LEANPDF_CMD_SAVE_AS):
            storeEdits()
            saver.saveAs()
        case Commands.id(LEANPDF_CMD_EXPORT_XFDF):
            storeEdits()
            saver.exportXfdf()
        default:
            saver.importXfdf()
        }
    }

    /// The page view's commands (navigation, view modes, zoom, rotation), shared with the
    /// self-test: returns false for a command that is not one of them.
    static func perform(_ cmd: Int, pages: PageViewController) -> Bool {
        guard let doc = pages.canvas.document else { return false }
        var modes = pages.canvas.modes
        switch cmd {
        case Commands.id(LEANPDF_CMD_NEXT_PAGE), Commands.id(LEANPDF_CMD_PREV_PAGE):
            guard let info = pages.spreadInfo else { return true }
            pages.goTo(cmd == Commands.id(LEANPDF_CMD_NEXT_PAGE) ? info.next_page : info.prev_page)
        case Commands.id(LEANPDF_CMD_FIRST_PAGE):
            pages.goTo(0)
        case Commands.id(LEANPDF_CMD_LAST_PAGE):
            pages.goTo(max(0, doc.pageCount - 1))
        case Commands.id(LEANPDF_CMD_BACK), Commands.id(LEANPDF_CMD_FORWARD):
            pages.historyMove(back: cmd == Commands.id(LEANPDF_CMD_BACK))
        case Commands.id(LEANPDF_CMD_SCROLL_PAGE), Commands.id(LEANPDF_CMD_SCROLL_VERTICAL):
            modes.scroll = cmd == Commands.id(LEANPDF_CMD_SCROLL_PAGE)
                ? LEANPDF_SCROLL_PAGE.rawValue : LEANPDF_SCROLL_VERTICAL.rawValue
            pages.setModes(modes)
        case Commands.id(LEANPDF_CMD_SPREAD_NONE):
            modes.spread = LEANPDF_SPREAD_NONE.rawValue
            pages.setModes(modes)
        case Commands.id(LEANPDF_CMD_SPREAD_ODD):
            modes.spread = LEANPDF_SPREAD_ODD.rawValue
            pages.setModes(modes)
        case Commands.id(LEANPDF_CMD_SPREAD_EVEN):
            modes.spread = LEANPDF_SPREAD_EVEN.rawValue
            pages.setModes(modes)
        case Commands.id(LEANPDF_CMD_ZOOM_IN), Commands.id(LEANPDF_CMD_ZOOM_OUT):
            pages.step(zoomIn: cmd == Commands.id(LEANPDF_CMD_ZOOM_IN))
        case Commands.id(LEANPDF_CMD_ACTUAL_SIZE):
            pages.setZoom(leanpdf_zoom_choice(kind: LEANPDF_ZOOM_ACTUAL.rawValue, pct: 0))
        case Commands.id(LEANPDF_CMD_FIT_PAGE):
            pages.setZoom(leanpdf_zoom_choice(kind: LEANPDF_ZOOM_PAGE_FIT.rawValue, pct: 0))
        case Commands.id(LEANPDF_CMD_FIT_WIDTH):
            pages.setZoom(leanpdf_zoom_choice(kind: LEANPDF_ZOOM_PAGE_WIDTH.rawValue, pct: 0))
        case Commands.id(LEANPDF_CMD_ROTATE_CW), Commands.id(LEANPDF_CMD_ROTATE_CCW):
            pages.rotate(clockwise: cmd == Commands.id(LEANPDF_CMD_ROTATE_CW))
        case Commands.id(LEANPDF_CMD_COPY):
            pages.text.copy()
        case Commands.id(LEANPDF_CMD_SELECT_ALL):
            pages.text.selectAll()
        case Commands.id(LEANPDF_CMD_UNDO), Commands.id(LEANPDF_CMD_REDO):
            pages.marks.undoRedo(undo: cmd == Commands.id(LEANPDF_CMD_UNDO))
        case Commands.id(LEANPDF_CMD_HIGHLIGHT):
            pages.marks.highlight(nil)
        case Commands.id(LEANPDF_CMD_ADD_NOTE):
            pages.marks.addNote(at: nil)
        case Commands.id(LEANPDF_CMD_DELETE_MARK):
            pages.marks.deleteSelected()
        case Commands.id(LEANPDF_CMD_HL_TOOL):
            pages.marks.toggleHighlightTool()
        case Commands.id(LEANPDF_CMD_SHOW_ALL):
            pages.marks.toggleShowAll()
        default:
            return false
        }
        return true
    }

    /// Whether a view-mode command's radio entry is on (Menu.Cmd.radio: the mode it sets is
    /// the current one); nil for other commands.
    static func radioOn(_ cmd: Int, modes m: ViewModes) -> Bool? {
        switch cmd {
        case Commands.id(LEANPDF_CMD_SCROLL_PAGE): return m.scroll == LEANPDF_SCROLL_PAGE.rawValue
        case Commands.id(LEANPDF_CMD_SCROLL_VERTICAL): return m.scroll == LEANPDF_SCROLL_VERTICAL.rawValue
        case Commands.id(LEANPDF_CMD_SPREAD_NONE): return m.spread == LEANPDF_SPREAD_NONE.rawValue
        case Commands.id(LEANPDF_CMD_SPREAD_ODD): return m.spread == LEANPDF_SPREAD_ODD.rawValue
        case Commands.id(LEANPDF_CMD_SPREAD_EVEN): return m.spread == LEANPDF_SPREAD_EVEN.rawValue
        default: return nil
        }
    }

    /// An entry of the view-mode drop-down (tag = Toolbar.ViewChoice index; ViewChoice.modes).
    @objc func chooseViewChoice(_ sender: Any?) {
        guard pdf != nil, let tag = (sender as? NSMenuItem)?.tag, tag >= 0,
              let m = pages.canvas.modes.choosing(UInt32(tag)) else { return }
        pages.setModes(m)
        updateChrome()
    }

    /// An entry of the zoom drop-down (tag = index into Toolbar.ZoomChoice.presets).
    @objc func chooseZoomPreset(_ sender: Any?) {
        guard pdf != nil, let tag = (sender as? NSMenuItem)?.tag, let tb = chromeToolbar,
              tag >= 0, tag < tb.zoomPresets.count else { return }
        pages.setZoom(ZoomModel.choice(tb.zoomPresets[tag]))
        updateChrome()
    }

    /// Find next / Find previous (⌘G / ⇧⌘G, Menu.Action): the search field's text, as the Tk
    /// key bindings use the find bar's.
    @objc func performLeanPdfAction(_ sender: Any?) {
        guard pdf != nil, let tag = (sender as? NSMenuItem)?.tag, !pages.refusesUse() else { return }
        let forward = tag == Int(LEANPDF_ACTION_FIND_NEXT.rawValue)
        guard forward || tag == Int(LEANPDF_ACTION_FIND_PREV.rawValue) else { return }
        pages.text.find.step(raw: chromeToolbar?.searchText ?? "", forward: forward)
    }

    /// Cut (⌘X) with the page view (no text field) taking the keys: the selected mark goes to
    /// the mark clipboard (task 11.6a; a field editor gets `cut:` first and cuts its text).
    @objc func cut(_ sender: Any?) {
        guard pdf != nil, !pages.refusesUse() else { return }
        pages.marks.cutSelected()
        updateChrome()
    }

    /// Paste (⌘V): the cut mark as a new mark on the current page (task 11.6a).
    @objc func paste(_ sender: Any?) {
        guard pdf != nil, !pages.refusesUse() else { return }
        pages.marks.paste()
        updateChrome()
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        // While the page field has the focus, keys without Command or Control (Page Up/Down,
        // function keys) belong to it, not to the menu.
        if chromeToolbar?.isEditingPage == true || chromeToolbar?.isEditingSearch == true, !item.keyEquivalent.isEmpty,
           item.keyEquivalentModifierMask.intersection([.command, .control]).isEmpty {
            return false
        }
        if item.action == MainMenu.commandSelector {
            if let ed = fieldEditor {
                if item.tag == Commands.id(LEANPDF_CMD_COPY) { return ed.selectedRange().length > 0 }
                if item.tag == Commands.id(LEANPDF_CMD_SELECT_ALL) { return true }
                if item.tag == Commands.id(LEANPDF_CMD_UNDO) { return ed.undoManager?.canUndo ?? false }
                if item.tag == Commands.id(LEANPDF_CMD_REDO) { return ed.undoManager?.canRedo ?? false }
            }
            // The Edit menu's check entries (Menu.hlToolVar, showAllVar).
            if item.tag == Commands.id(LEANPDF_CMD_HL_TOOL) {
                item.state = pdf != nil && pages.marks.ui.tool != 0 ? .on : .off
            }
            if item.tag == Commands.id(LEANPDF_CMD_SHOW_ALL) {
                item.state = pdf != nil && pages.marks.ui.show_all != 0 ? .on : .off
            }
            if let on = Self.radioOn(item.tag, modes: pages.canvas.modes) {
                item.state = pdf != nil && on ? .on : .off
            }
            if item.tag == Commands.id(LEANPDF_CMD_OUTLINE) { // a check entry (Menu.outlineVar)
                item.state = pdf != nil && !(sidebarItem?.isCollapsed ?? true) ? .on : .off
            }
            return isEnabled(item.tag)
        }
        if item.action == #selector(NSText.cut(_:)) { return pdf != nil && pages.marks.canCut }
        if item.action == #selector(NSText.paste(_:)) { return pdf != nil && pages.marks.canPaste }
        if item.action == MainMenu.actionSelector { return pdf != nil }
        if item.action == MainMenu.colorSelector {
            item.state = pdf != nil && Int32(item.tag) == pages.marks.hlColor ? .on : .off
            return pdf != nil && pages.marks.model != nil
        }
        if item.action == DocumentToolbar.zoomSelector || item.action == DocumentToolbar.viewSelector {
            return pdf != nil
        }
        return true
    }

    func validateToolbarItem(_ item: NSToolbarItem) -> Bool {
        if item.action == MainMenu.commandSelector { return isEnabled(item.tag) }
        if item.action == MainMenu.toolSelector { return item.isEnabled && pages.marks.model != nil }
        return item.isEnabled
    }

    // MARK: window delegate

    func windowDidChangeBackingProperties(_ notification: Notification) {
        // Retina ↔ non-Retina: layout and renders for the new pixels, centre kept in place.
        if pdf != nil { pages.backingChanged() }
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        pages.liveResizeEnded()
    }

    /// ⌘W, the close button, File → Close: with unsaved marks the close waits for Save / Don't
    /// Save / Cancel (Viewer: confirmDiscard "closing"). Text being typed becomes a mark first. Refused
    /// while a save runs.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if pages.refusesUse() { return false }
        if !closeConfirmed { settleEdits() }
        if closeConfirmed || pdf == nil || !pages.marks.dirty { return true }
        saver.confirmDiscard("closing") { [weak self] go in
            guard let self, go else { return }
            self.closeConfirmed = true
            self.window?.close()
        }
        return false
    }

    /// Quitting (Viewer: confirmDiscard "quitting"): `done` gets whether to go on.
    func confirmQuit(_ done: @escaping @MainActor (Bool) -> Void) {
        saver.confirmDiscard("quitting", done: done)
    }

    func windowWillClose(_ notification: Notification) {
        closeConfirmed = false
        dropOpening()
        identity?.sync(show: false, url: nil)
        pages.show(nil)
        sidebar.show(nil, pages: pages)
        pdf = nil
        setFlags(repaired: false, encrypted: false)
    }

    // MARK: sidebar (task 11.3d2)

    /// Connects the sidebar to the window: the page mode's panel on load, status notes in the
    /// pill, external addresses of outline items through the same dialog as those of links.
    private func wireSidebar() {
        sidebar.onLoaded = { [weak self] panel in
            guard let self else { return }
            // Full screen keeps the sidebar closed (Sidebar.onLoad gives none for FullScreen).
            self.setSidebar(shown: panel != nil)
        }
        sidebar.onStatus = { [weak self] s in self?.pages.pill.show(s) }
        sidebar.onChange = { [weak self] in self?.updateChrome() }
        sidebar.onExternalLink = { [weak self] uri in self?.pages.text.links.confirm(uri) }
        sidebar.attachments.refuses = { [weak self] in self?.pages.refusesUse() ?? false }
        sidebar.onReveal = { [weak self] in self?.setSidebar(shown: true) }
    }

    /// Opens (with its panel already chosen) or closes the sidebar.
    func setSidebar(shown: Bool) {
        guard let item = sidebarItem else { return }
        if item.isCollapsed == shown {
            if window?.isVisible == true { item.animator().isCollapsed = !shown } else { item.isCollapsed = !shown }
        }
        sidebar.isShown = shown
        updateChrome()
    }

    /// The sidebar toggle (F9, ⌃⌘S, View → Sidebar, the toolbar button; Sidebar.afterToggle):
    /// closes it, or opens it on the last panel chosen while the document has it.
    func toggleSidebarPanel() {
        let shown = !(sidebarItem?.isCollapsed ?? true)
        if !shown { sidebar.choose(sidebar.togglePanel) }
        setSidebar(shown: !shown)
    }

    // MARK: full screen (task 11.3d2; Viewer.setFullScreen, 12.5 syncIdentity)

    /// `/PageMode /FullScreen` (Viewer.applyOpenSettings): the window enters native full screen
    /// once it is on screen, with the sidebar closed. The identity line shows before it enters.
    private func applyFullScreenSetting(_ doc: Document) {
        guard doc.settings.pageMode == LEANPDF_PAGE_MODE_FULL_SCREEN.rawValue, let window,
              !window.styleMask.contains(.fullScreen) else { return }
        DispatchQueue.main.async { [weak self, weak doc] in
            guard let self, let doc, self.pdf === doc, let w = self.window, w.isVisible,
                  !w.styleMask.contains(.fullScreen) else { return }
            self.documentFullScreen = true
            w.toggleFullScreen(nil)
        }
    }

    func windowWillEnterFullScreen(_ notification: Notification) {
        identity?.sync(show: pdf != nil, url: pdf?.url)
    }

    func windowDidFailToEnterFullScreen(_ window: NSWindow) {
        documentFullScreen = false
        identity?.sync(show: false, url: nil)
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        identity?.sync(show: false, url: nil)
        // Leaving the document's full screen applies /NonFullScreenPageMode to the sidebar.
        if documentFullScreen, let doc = pdf {
            let p = SidebarRules.onLoad(pageMode: doc.settings.nonFullScreenMode, sidebar.content)
            if let p { sidebar.showPanel(p) }
            setSidebar(shown: p != nil)
        }
        documentFullScreen = false
    }

    /// Escape: the marks' transients first, then leaving full screen (the Tk viewer's escape and
    /// escapeWindow).
    override func cancelOperation(_ sender: Any?) {
        escapeKey()
    }
}
