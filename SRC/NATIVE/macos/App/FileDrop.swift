// FileDrop.swift — files dropped on the document window (task 28.13, issue #21): the rules of
// Decision D28 (3), the window as the dragging destination, and the text view that takes no file
// as text. No Plan.md section (an issue response, ledger Phase 28); SRC/DOC/macos-design.md §2.
//
// The destination is the window itself (`DocumentWindow`): AppKit offers a drag to the deepest
// view under the pointer that is registered for its types and otherwise to the window, so the page
// area, the sidebar and the toolbar are all covered by one registration. The only views of this
// window that register for files by themselves are editable text views (AppKit would insert the
// path as text): the free-text box and the fields' editor. Both are a `FileDropTextView`, which
// hands a file drag to its window. The note editor is one too; it lives in its popover's own
// window, which is no destination, so a file dropped there is refused.
//
// A drag is answered with `.copy` only when dropping it would open a file. AppKit sends no drop for
// a refused drag, so the reason (`cannot open NAME: not a PDF file`) shows in the pill while the
// drag is over the window, and stays a few seconds after.

import AppKit

/// What to do with a list of files (FileDrop.choose).
enum FileChoice: Equatable {
    /// No file in it.
    case none
    /// Open this one; `ignored` others were in the list.
    case open(URL, ignored: Int)
    /// Open nothing; the status message says why.
    case refuse(String)
}

/// The rules of D28 (3) for a list of files.
@MainActor enum FileDrop {
    /// The most files one drop may hold: more are refused unread (reading 10 000 takes about 0.1 s
    /// on the main thread).
    static let maxFiles = 10_000
    /// The most files looked up on disk to find one that is no folder.
    static let maxLookups = 100
    /// The longest name shown, in characters (Links.maxTitle).
    static let maxName = 500

    private static let filesOnly: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]

    /// Whether a drag carries files.
    static func hasFiles(_ pb: NSPasteboard) -> Bool {
        pb.canReadObject(forClasses: [NSURL.self], options: filesOnly)
    }

    /// The files on a dragging pasteboard, read as URL objects (so that a sandboxed app gets access
    /// to them), and how many there are; above `maxFiles` only the number.
    static func read(_ pb: NSPasteboard) -> (urls: [URL], count: Int) {
        let n = pb.pasteboardItems?.count ?? 0
        guard n <= maxFiles else { return ([], n) }
        let urls = (pb.readObjects(forClasses: [NSURL.self], options: filesOnly) ?? []).compactMap { o -> URL? in
            guard let u = o as? NSURL else { return nil }
            return u.filePathURL ?? u as URL // a file reference URL has no name
        }
        return (urls, urls.count)
    }

    /// Whether the name ends in `.pdf`, in any case.
    static func hasPDFName(_ url: URL) -> Bool { url.lastPathComponent.lowercased().hasSuffix(".pdf") }

    /// Whether the file is a folder (also through a symbolic link).
    static func isFolder(_ url: URL) -> Bool {
        if url.hasDirectoryPath { return true }
        var d: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &d) && d.boolValue
    }

    /// A file's name as shown in a status: controls and bidi overrides become spaces and the length
    /// is bounded, as for the identity line and the titles of a document (Links.unsafeChar,
    /// Links.maxTitle); the line and paragraph separators too, the pill being short.
    static func shown(_ url: URL) -> String {
        var s = String.UnicodeScalarView()
        for c in url.lastPathComponent.unicodeScalars.prefix(maxName) {
            switch c.value {
            case 0..<0x20, 0x7F..<0xA0, 0x200E, 0x200F, 0x2028...0x202E, 0x2066...0x2069: s.append(" ")
            default: s.append(c)
            }
        }
        return String(s)
    }

    /// "2 other files ignored".
    static func ignoredText(_ n: Int) -> String { n == 1 ? "1 other file ignored" : "\(n) other files ignored" }

    /// **The rules** (D28 (3)): the first file named `.pdf` that is no folder opens; the file that is
    /// open already (`current`) is not opened again; every other list is refused with the reason,
    /// told of its first file. Only names are looked at, never the content. `count`: the number of
    /// files when `urls` was not read. `anyName`: without a `.pdf` name the first file that is no
    /// folder is taken (Finder, `open -a`: the user named this app for that file).
    static func choose(_ urls: [URL], count: Int? = nil, current: URL?, anyName: Bool = false) -> FileChoice {
        let n = count ?? urls.count
        if n > maxFiles { return .refuse("cannot open \(n) files at once") }
        guard let first = urls.first else { return .none }
        let others = n > 1 ? "; \(ignoredText(n - 1))" : ""
        var pick = urls.lazy.filter { hasPDFName($0) }.prefix(maxLookups).first { !isFolder($0) }
        if pick == nil && anyName { pick = urls.prefix(maxLookups).first { !isFolder($0) } }
        guard let url = pick else {
            return .refuse("cannot open \(shown(first)): \(isFolder(first) ? "it is a folder" : "not a PDF file")\(others)")
        }
        if let current, SaveController.samePath(current.path, url.path) {
            return .refuse("\(shown(url)) is already open\(others)")
        }
        return .open(url, ignored: n - 1)
    }
}

/// The document window: the destination of every file drag over it that no view takes.
final class DocumentWindow: NSWindow, NSDraggingDestination {
    /// The drag being answered (its number) and what its files would do: read once per drag, not on
    /// every move of the pointer.
    private var seen: (drag: Int, choice: FileChoice)?

    private var owner: DocumentWindowController? { windowController as? DocumentWindowController }

    /// `.copy` when dropping this drag now would open a file, else none (and the pill says why).
    private func answer(_ drag: NSDraggingInfo) -> NSDragOperation {
        // This window's own drags (the title's file icon) are not for it.
        guard let owner, !owner.modalUp(), drag.draggingSource == nil,
              drag.draggingSourceOperationMask.contains(.copy) else { return [] }
        if let what = owner.pages.saving { // task 29.12b: no document is replaced under its save
            let why = PageViewController.waitText(what), pill = owner.pages.pill
            if pill.message != why { pill.show(why) }
            return []
        }
        let id = drag.draggingSequenceNumber
        let choice: FileChoice
        if let s = seen, s.drag == id {
            choice = s.choice
        } else {
            let files = FileDrop.read(drag.draggingPasteboard)
            choice = owner.choose(files.urls, count: files.count)
            seen = (id, choice)
        }
        switch choice {
        case .none:
            return []
        case .refuse(let why):
            // Again when it faded while the drag rests here.
            let pill = owner.pages.pill
            if pill.message.isEmpty || pill.history.last != why { pill.show(why) }
            return []
        case .open:
            drag.numberOfValidItemsForDrop = 1
            return .copy
        }
    }

    func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { answer(sender) }

    func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { answer(sender) }

    func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { answer(sender) == .copy }

    /// Takes the files; the unsaved-marks question and the load run after this has returned, so
    /// that neither holds the drag's source.
    func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard answer(sender) == .copy, let owner else { return false }
        seen = nil
        let files = FileDrop.read(sender.draggingPasteboard)
        DispatchQueue.main.async { [weak owner] in owner?.openFiles(files.urls, count: files.count) }
        return true
    }
}

/// A text view that never takes a dropped file as text: a file drag goes to its document window (it
/// opens there as anywhere else on it), or is refused in another window (the note's popover).
/// Dragged text is taken as before.
class FileDropTextView: NSTextView {
    private var target: DocumentWindow? { window as? DocumentWindow }

    private static func files(_ drag: NSDraggingInfo?) -> Bool {
        drag.map { FileDrop.hasFiles($0.draggingPasteboard) } ?? false
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        Self.files(sender) ? target?.draggingEntered(sender) ?? [] : super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        Self.files(sender) ? target?.draggingUpdated(sender) ?? [] : super.draggingUpdated(sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        if !Self.files(sender) { super.draggingExited(sender) }
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        Self.files(sender) ? target?.prepareForDragOperation(sender) ?? false : super.prepareForDragOperation(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        Self.files(sender) ? target?.performDragOperation(sender) ?? false : super.performDragOperation(sender)
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        if !Self.files(sender) { super.concludeDragOperation(sender) }
    }
}
