// LinkController.swift — following links on the page view (task 11.3d1) and opening a web address in
// the browser (task 28.19; ledger Decision D28 (8)). Plan.md §6 Phase 11; SRC/DOC/macos-design.md §2
// ("NSAlert as document-modal sheets (... external link ...)") and §3 decision 1: the link under a
// point is Links.linkAt and its status text Links.describe (leanpdf_select_link_at / _describe); the
// links come from the worker (leanpdf_doc_links).
//
// As the Tk viewer (Viewer.activate, confirmUri and ::leanpdf::askUri): an internal destination
// jumps there through the page view's jump (recorded in the back/forward history, Links.History); an
// external address, of a link or of an outline item, shows the External link dialog (LinkDialog)
// with the exact address and the buttons Open in Browser (only for an address the core calls
// openable), Copy Address and Cancel; any other action (a page not in the document, an unknown named
// destination, Launch / GoToR / JavaScript …) is not followed and the status says so.
//
// WebOpener.open holds the app's only call that opens anything outside the app. It is reached only
// from the dialog's button Open in Browser. The Lean theorem that a web address opens only after the
// user confirmed it (web_address_confirmed) covers the Tk viewer, not this file.

import AppKit
import LeanPdfC

/// What the user chose in the External link dialog (Effect.UriAnswer).
enum LinkAnswer {
    case openInBrowser, copy, cancel
}

@MainActor final class LinkController {
    private unowned let text: TextController
    /// The External link dialog waiting for its answer (nil: none).
    private(set) var dialog: LinkDialog?
    /// Bumped by every click and reset: a click waiting for its page's links belongs to it.
    private var clicks = 0

    init(_ text: TextController) { self.text = text }

    /// The document changed: a waiting click is forgotten, and a dialog still up goes away
    /// unanswered (nothing is opened or copied).
    func reset() {
        clicks += 1
        dialog?.dismiss()
        dialog = nil
    }

    /// A click in place at page point (x, y) of `page`: follows the link there, if any (the
    /// page's links are asked for first when they have not arrived).
    func click(page: Int, x: Double, y: Double) {
        clicks += 1
        let token = clicks
        text.store.withLinks(page, priority: Int32(LEANPDF_PRIO_CURRENT)) { [weak self] outcome in
            guard let self, self.clicks == token, case .ready(let ls) = outcome,
                  let i = ls.index(at: x, y) else { return }
            self.activate(ls, i)
        }
    }

    /// Activates link `i` of `ls` (Viewer.activate).
    func activate(_ ls: PageLinks, _ i: Int) {
        guard i >= 0, i < ls.links.count, let pv = text.pageView, let doc = text.document else { return }
        let l = ls.links[i]
        switch l.kind {
        case LEANPDF_ACTION_GOTO:
            pv.jump(to: l.page, left: l.left.map(Core.rat), top: l.top.map(Core.rat))
        case LEANPDF_ACTION_URI:
            confirm(l.text)
        default:
            text.status(ls.describe(i, labels: doc.labels, pages: doc.pageCount))
        }
    }

    /// Shows an external address in the External link dialog and does what the user chose there
    /// (Viewer.confirmUri). Every external address of a document, of a link or of an outline item,
    /// comes through here. The dialog is a sheet on the document window; when that is not on screen
    /// (the self-test, the smoke session) it is only built, and waits in `dialog`.
    func confirm(_ address: String) {
        dialog?.dismiss()
        let d = LinkDialog(address) { [weak self] answer in self?.answered(answer, address) }
        dialog = d
        if let w = text.sheetWindow?(), w.isVisible { d.show(on: w) }
    }

    /// Carries out the user's answer for `address`, the text the dialog showed, and says so in the
    /// status.
    private func answered(_ answer: LinkAnswer, _ address: String) {
        dialog = nil
        let shown = Self.statusAddress(address)
        switch answer {
        case .openInBrowser:
            WebOpener.open(address) { [weak self] why in
                self?.text.status(why.map { "cannot open the address: \($0)" }
                                  ?? "opened in the browser: \(shown)")
            }
        case .copy:
            text.pasteboard.clearContents()
            text.pasteboard.setString(address, forType: .string)
            text.status("copied the link address to the clipboard (not opened): \(shown)")
        case .cancel:
            text.status("external link not followed: \(shown)")
        }
    }

    /// An address for the status: whole up to 120 characters, else its first 119 and `…`
    /// (Viewer.statusUri). The dialog, the clipboard and the browser get the whole address.
    static func statusAddress(_ address: String) -> String {
        address.count <= 120 ? address : address.prefix(119) + "…"
    }
}

/// The External link dialog (::leanpdf::askUri): the warning, the exact address, and the buttons
/// Open in Browser (only for an address that may be opened), Copy Address and Cancel.
///
/// Cancel is the default button, and Return, keypad Enter, Escape and ⌘. cancel wherever the focus
/// is. NSAlert alone does not do that: it gives Return to the first button except when that is
/// titled Cancel, which gets Escape only; it leaves ⌘. alone; and a text view with the focus swallows
/// Return. So Cancel gets Return here, and AddressBox and AddressText turn the keys into Cancel.
@MainActor final class LinkDialog: NSObject {
    /// The address, as the core gives it: what is shown, copied and opened.
    let address: String
    /// The alert (its window is shown only by `show(on:)`).
    let alert = NSAlert()
    /// The scrolling field with the address.
    let field = AddressBox()
    /// Called with the user's answer; nil once answered or dismissed, so there is one answer at most.
    private var onAnswer: ((LinkAnswer) -> Void)?

    /// Whether the core lets this address be opened in the browser (Links.openable).
    static func openable(_ address: String) -> Bool { leanpdf_select_link_openable(address) == 1 }

    init(_ address: String, onAnswer: @escaping (LinkAnswer) -> Void) {
        self.address = address
        self.onAnswer = onAnswer
        super.init()
        let web = Self.openable(address)
        alert.alertStyle = .informational
        alert.messageText = "External link"
        alert.informativeText = web
            ? "This link leads out of the document, to the web address below. The author of the "
                + "document chose the address, so check it first. Open in Browser hands it to your web "
                + "browser, another program, which connects to the internet."
            : "This link leads out of the document, to the address below. The author of the "
                + "document chose the address. It can't be opened from here: LeanPDF opens only "
                + "addresses that start with http:// or https:// and have no quotation mark or "
                + "backslash. You can copy it."
        // The first button is the rightmost one, or the topmost.
        add("Cancel", #selector(cancel)).keyEquivalent = "\r"
        add("Copy Address", #selector(copyAddress))
        if web { add("Open in Browser", #selector(openInBrowser)) }
        field.fill(address)
        field.onCancel = { [weak self] in self?.finish(.cancel) }
        alert.accessoryView = field
        alert.layout()
    }

    /// Adds a button that answers through this object instead of the alert's own action.
    @discardableResult private func add(_ title: String, _ action: Selector) -> NSButton {
        let b = alert.addButton(withTitle: title)
        b.target = self
        b.action = action
        return b
    }

    // The buttons' actions.
    @objc private func openInBrowser() { finish(.openInBrowser) }
    @objc private func copyAddress() { finish(.copy) }
    @objc private func cancel() { finish(.cancel) }

    /// Shows the dialog as a sheet on `window`. A sheet that ends without a button (its window is
    /// closed) counts as Cancel.
    func show(on window: NSWindow) {
        alert.beginSheetModal(for: window) { [weak self] _ in self?.finish(.cancel) }
    }

    /// Takes the dialog down and gives the answer, the first time only.
    func finish(_ answer: LinkAnswer) {
        guard let give = onAnswer else { return }
        dismiss()
        give(answer)
    }

    /// Takes the dialog down without an answer.
    func dismiss() {
        onAnswer = nil
        if let parent = alert.window.sheetParent { parent.endSheet(alert.window, returnCode: .cancel) }
    }

    /// Whether a key press cancels: Return, keypad Enter, Escape (with any modifiers) and ⌘. .
    static func cancels(_ event: NSEvent) -> Bool {
        switch event.charactersIgnoringModifiers {
        case "\r", "\n", "\u{3}", "\u{1B}": true
        case ".": event.modifierFlags.contains(.command)
        default: false
        }
    }
}

/// The address in the dialog: a read-only text of 60 characters a line that grows to 12 lines. A
/// longer address starts at its beginning, with a scroll bar, a line that says there is more, and the
/// keys ↑ ↓ Page Up, Page Down, Home and End, wherever the focus is.
@MainActor final class AddressBox: NSView {
    static let columns = 60, minLines = 2, maxLines = 12
    let text = AddressText()
    let scroll = NSScrollView()
    /// The line that says there is more; nil when the whole address is visible.
    private(set) var more: NSTextField?
    /// Called by the keys that cancel the dialog.
    var onCancel: (() -> Void)?

    /// Puts `address` in and takes the size it needs.
    func fill(_ address: String) {
        let font = NSFont.monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        let wrap = NSMutableParagraphStyle()
        wrap.lineBreakMode = .byCharWrapping
        let column = ("0" as NSString).size(withAttributes: [.font: font]).width
        text.box = self
        text.isEditable = false
        text.isSelectable = true
        text.isRichText = false
        text.textContainerInset = NSSize(width: 2, height: 3)
        text.setAccessibilityLabel("Link address")
        // An old-style scroll bar stays visible; the overlay one shows only while scrolling.
        scroll.scrollerStyle = .legacy
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        let bar = NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
        let margins = 2 * (text.textContainerInset.width + (text.textContainer?.lineFragmentPadding ?? 5))
        let width = (CGFloat(Self.columns) * column + margins + bar).rounded(.up) + 6
        text.frame = NSRect(x: 0, y: 0, width: width - bar - 4, height: 10)
        text.isVerticallyResizable = true
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        text.autoresizingMask = [.width]
        text.textContainer?.widthTracksTextView = true
        text.textStorage?.setAttributedString(NSAttributedString(
            string: address, attributes: [.font: font, .paragraphStyle: wrap, .foregroundColor: NSColor.textColor]))

        let line = text.layoutManager?.defaultLineHeight(for: font) ?? 14
        let pad = 2 * text.textContainerInset.height + 4
        let lines = max(Self.minLines, min(Self.maxLines, Int((textHeight / line).rounded(.up))))
        let height = (CGFloat(lines) * line + pad).rounded(.up)
        scroll.frame = NSRect(x: 0, y: 0, width: width, height: height)
        scroll.documentView = text
        addSubview(scroll)
        var top = height
        if textHeight > CGFloat(Self.maxLines) * line + 1 {
            let label = NSTextField(wrappingLabelWithString: "The address has \(address.count) characters and "
                + "does not fit here: scroll down to read all of it.")
            label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            let h = label.sizeThatFits(NSSize(width: width, height: 1000)).height.rounded(.up)
            label.frame = NSRect(x: 0, y: height + 6, width: width, height: h)
            addSubview(label)
            more = label
            top += 6 + h
        }
        setFrameSize(NSSize(width: width, height: top))
        scrollTo(0)
    }

    /// The height of the address's lines.
    private var textHeight: CGFloat {
        guard let m = text.layoutManager, let c = text.textContainer else { return 0 }
        m.ensureLayout(for: c)
        return m.usedRect(for: c).height
    }

    /// The part of the text that can be seen, from 0 (its start) to 1 (its end).
    var visible: (from: CGFloat, to: CGFloat) {
        let seen = scroll.contentView.bounds, all = max(1, text.frame.height)
        return (max(0, seen.minY / all), min(1, seen.maxY / all))
    }

    /// Scrolls so that the line `y` points below the start is at the top, as far as the text goes.
    private func scrollTo(_ y: CGFloat) {
        let clip = scroll.contentView
        clip.scroll(to: NSPoint(x: 0, y: max(0, min(y, text.frame.height - clip.bounds.height))))
        scroll.reflectScrolledClipView(clip)
    }

    /// The dialog's keys: those that cancel it and those that scroll the address. False: another key.
    func take(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return false }
        if LinkDialog.cancels(event) {
            onCancel?()
            return true
        }
        guard event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]),
              let key = event.specialKey else { return false }
        let y = scroll.contentView.bounds.minY, page = scroll.contentView.bounds.height
        switch key {
        case .upArrow: scrollTo(y - 14)
        case .downArrow: scrollTo(y + 14)
        case .pageUp: scrollTo(y - page + 14)
        case .pageDown: scrollTo(y + page - 14)
        case .home: scrollTo(0)
        case .end: scrollTo(text.frame.height)
        default: return false
        }
        return true
    }

    /// AppKit offers here every key that the view with the focus did not take.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        take(event) || super.performKeyEquivalent(with: event)
    }
}

/// The dialog's read-only text. With the focus it leaves the dialog's keys to the dialog and Tab to the
/// buttons, and it has no services and no menu but Copy: AppKit's own menu can offer to open a selected
/// address, which would go past the dialog.
@MainActor final class AddressText: NSTextView {
    fileprivate(set) weak var box: AddressBox?

    /// The dialog's keys first, then Tab to the buttons.
    override func keyDown(with event: NSEvent) {
        if box?.take(event) == true { return }
        switch event.specialKey {
        case .tab: window?.selectNextKeyView(self)
        case .backTab: window?.selectPreviousKeyView(self)
        default: super.keyDown(with: event)
        }
    }

    /// A menu with Copy only.
    override func menu(for event: NSEvent) -> NSMenu? {
        let m = NSMenu()
        m.allowsContextMenuPlugIns = false
        m.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "")
        return m
    }

    /// No services for the selected text.
    override func validRequestor(forSendType sendType: NSPasteboard.PasteboardType?,
                                 returnType: NSPasteboard.PasteboardType?) -> Any? { nil }
}

/// Hands a web address to the user's web browser.
@MainActor enum WebOpener {
    #if LEANPDF_TEST_MODES
    /// The test build has no way to open an address: this stand-in is called instead (nil: opening
    /// fails). It gets the URL the shipped app would open and returns why it failed, or nil.
    static var standIn: (@MainActor (URL) -> String?)?
    #endif

    /// The URL that stands for exactly `address`, or nil. Foundation can write some characters as
    /// `%XX` (`[`, `|`, `^`, a `%` without two digits); then the browser would get another text than
    /// the user confirmed, so such an address gives nil. The scheme is `http` or `https`: never a file.
    static func url(for address: String) -> URL? {
        guard let url = URL(string: address, encodingInvalidCharacters: false), url.absoluteString == address,
              !url.isFileURL, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https"
        else { return nil }
        return url
    }

    /// Opens `address` in the browser. Only the answer Open in Browser of the External link dialog
    /// for this same text may lead here. `done` gets nil, or the reason it failed (later, on the main
    /// thread, when macOS has started the browser).
    static func open(_ address: String, done: @escaping @MainActor (String?) -> Void) {
        guard LinkDialog.openable(address) else {
            done("it is not a web address that may be opened")
            return
        }
        guard let url = url(for: address) else {
            done("macOS would change its text (a character in it would have to be written as %XX)")
            return
        }
        #if LEANPDF_TEST_MODES
        let why = standIn.map { $0(url) } ?? "the test program opens nothing without a stand-in"
        DispatchQueue.main.async { @MainActor in done(why) }
        #else
        NSWorkspace.shared.open(url, configuration: NSWorkspace.OpenConfiguration()) { @Sendable _, error in
            let why = error?.localizedDescription
            DispatchQueue.main.async { @MainActor in done(why) }
        }
        #endif
    }
}
