// Document.swift — an open PDF over the C API v2 (task 11.3b; exact page geometry, 11.3c1;
// open settings and page labels, 11.3c2; opened off the main thread, 29.12b).
// Plan.md §6 Phase 11; SRC/DOC/macos-design.md §3 decision 4 (rendering through the confined
// document worker; the GUI only reads the file through the capped read and holds the handle).

import CoreGraphics
import Foundation
import LeanPdfC

/// An open document: a `leanpdf_document` reference, released when this object goes away
/// (the last release cancels and drains outstanding requests, see leanpdf_core.h).
@MainActor final class Document {
    /// The C handle (one reference owned by this object).
    nonisolated(unsafe) let handle: OpaquePointer
    let url: URL
    let pageCount: Int
    /// Displayed page sizes in points (CropBox, /Rotate applied).
    let pageSizes: [CGSize]
    /// The pages' geometry for `leanpdf_view_layout`, read once at open: each page's exact
    /// CropBox and /Rotate (`leanpdf_doc_page_geom`, task 11.3c1). A page whose geometry the C
    /// API cannot give (a coordinate beyond 64 bits) falls back to its displayed size as a box at
    /// the origin, rounded to 1/64 pt, with rotation 0.
    let geometry: [leanpdf_page_geom]
    let repaired: Bool
    let encrypted: Bool
    /// The document's open settings (leanpdf_doc_open_settings, read at open; none when the
    /// call fails).
    private(set) var settings = OpenSettings.none
    /// The page labels (leanpdf_doc_page_labels, asynchronous: empty until they arrive; one per
    /// page, "" where the document gives none).
    private(set) var labels: [String] = []
    /// The layers state renders use (task 11.3d2; nil: the document's default state). The
    /// layers panel sets it; every open starts with the default (9.r8).
    var layers: LayersState?

    /// Why an open failed.
    struct OpenError: Error {
        let message: String
    }

    #if LEANPDF_TEST_MODES
    /// Opens `url` and waits for its worker. Test build only (task 29.12b): the app opens through
    /// `open`, so nothing in it can wait for a worker on the main thread.
    convenience init(url: URL) throws(OpenError) {
        var err: UnsafeMutablePointer<CChar>? = nil
        guard let h = Self.withOptions({ leanpdf_doc_open_file(url.path, $0, &err) }) else {
            throw OpenError(message: Core.take(err) ?? "the file could not be opened")
        }
        if let err { free(err) }
        self.init(handle: h, url: url)
    }

    /// The stall of the documents opened from now on: the worker sleeps `ms` before each request that
    /// `on` names (leanpdf_open_options.test_stall_on), and a request may take `deadlineMs`.
    struct TestStall {
        var ms: UInt32
        var on: String
        var deadlineMs: UInt32
    }
    static var testStall: TestStall?
    #endif

    /// Runs `body` with the options of an open: none (all defaults), but for the tests' stall.
    private static func withOptions<T>(_ body: (UnsafePointer<leanpdf_open_options>?) -> T) -> T {
        #if LEANPDF_TEST_MODES
        if let s = testStall {
            return s.on.withCString { on in
                var o = leanpdf_open_options()
                o.deadline_ms = s.deadlineMs
                o.test_stall_ms = s.ms
                o.test_stall_on = on
                return body(&o)
            }
        }
        #endif
        return body(nil)
    }

    /// **Opens `url` in the background** (task 29.12b, `leanpdf_doc_open_file_async`: the capped read;
    /// worker path set earlier by `Core.configureWorker`). `done` runs once, later, on the main thread,
    /// with the document, the error, or nil when the open was given up. Returns the id to give it up
    /// with (`leanpdf_open_cancel`, which never waits).
    static func open(_ url: URL, done: @escaping @MainActor (Result<Document, OpenError>?) -> Void) -> leanpdf_request_id {
        let ticket = OpenTicket(url: url, deliver: done)
        let ctx = Unmanaged.passRetained(ticket).toOpaque()
        let id = withOptions { leanpdf_doc_open_file_async(url.path, $0, DispatchQueue.main, Document.openCallback, ctx) }
        if id == 0 {
            Unmanaged<OpenTicket>.fromOpaque(ctx).release()
            DispatchQueue.main.async { done(.failure(OpenError(message: "the file could not be opened"))) }
        }
        return id
    }

    /// The C callback of `open`: runs on the main queue (the queue passed above). It owns `doc`.
    private static let openCallback: leanpdf_open_fn = { context, _, status, error, doc in
        let message = error.map { String(cString: $0) }
        let failed = status == LEANPDF_STATUS_ERROR
        guard let context else { return }
        let bits = UInt(bitPattern: context), docBits = UInt(bitPattern: doc)
        MainActor.assumeIsolated {
            guard let ctx = UnsafeMutableRawPointer(bitPattern: bits) else { return }
            let ticket = Unmanaged<OpenTicket>.fromOpaque(ctx).takeRetainedValue()
            if let h = OpaquePointer(bitPattern: docBits) {
                ticket.deliver(.success(Document(handle: h, url: ticket.url)))
            } else if failed {
                ticket.deliver(.failure(OpenError(message: message ?? "the file could not be opened")))
            } else {
                ticket.deliver(nil)
            }
        }
    }

    /// The document of the opened handle `h`, whose reference it takes over. Everything read here comes
    /// from the facts the worker gave at open: it does not wait.
    private init(handle h: OpaquePointer, url: URL) {
        // Task 17.8: the Files Touched log (every way of opening a file comes through here).
        FilesTouched.record(.opened, url.path)
        handle = h
        self.url = url
        let n = leanpdf_doc_page_count(h)
        pageCount = n
        var sizes: [CGSize] = []
        sizes.reserveCapacity(n)
        for i in 0..<n {
            var w = 0.0, hgt = 0.0
            if leanpdf_doc_page_size(h, i, &w, &hgt) == 0 {
                sizes.append(CGSize(width: w, height: hgt))
            } else {
                sizes.append(CGSize(width: 612, height: 792))
            }
        }
        pageSizes = sizes
        var geoms: [leanpdf_page_geom] = []
        geoms.reserveCapacity(n)
        for i in 0..<n {
            var g = leanpdf_page_geom()
            if leanpdf_doc_page_geom(h, i, &g) != 0 {
                let zero = leanpdf_rat(num: 0, den: 1)
                g = leanpdf_page_geom(box: leanpdf_rat_box(llx: zero, lly: zero,
                                                           urx: Core.rat(Double(sizes[i].width)),
                                                           ury: Core.rat(Double(sizes[i].height))),
                                      rotate: 0)
            }
            geoms.append(g)
        }
        geometry = geoms
        repaired = leanpdf_doc_is_repaired(h) != 0
        encrypted = leanpdf_doc_is_encrypted(h) != 0
        settings = OpenSettings.read(self) ?? .none
    }

    /// Requests the page labels; `done` runs on the main queue once they are stored (not when
    /// the request fails: the page field then shows numbers, as without labels).
    func loadLabels(_ done: @escaping @MainActor () -> Void) {
        let ticket = LabelsTicket { [weak self] labels in
            guard let self, labels.count == self.pageCount else { return }
            self.labels = labels
            done()
        }
        let ctx = Unmanaged.passRetained(ticket).toOpaque()
        if leanpdf_doc_page_labels(handle, DispatchQueue.main, Document.labelsCallback, ctx) == 0 {
            Unmanaged<LabelsTicket>.fromOpaque(ctx).release()
        }
    }

    /// The C callback: runs on the main queue (the queue passed above).
    private static let labelsCallback: leanpdf_labels_fn = { context, _, status, _, list in
        var copied: [String] = []
        if status == LEANPDF_STATUS_OK, let list, let ls = list.pointee.labels {
            for i in 0..<list.pointee.count { copied.append(ls[i].map { String(cString: $0) } ?? "") }
        }
        leanpdf_free_labels(list)
        guard let context else { return }
        let ok = status == LEANPDF_STATUS_OK
        let bits = UInt(bitPattern: context)
        let labels = copied
        MainActor.assumeIsolated {
            guard let ctx = UnsafeMutableRawPointer(bitPattern: bits) else { return }
            let ticket = Unmanaged<LabelsTicket>.fromOpaque(ctx).takeRetainedValue()
            if ok { ticket.deliver(labels) }
        }
    }

    deinit {
        Core.releaseLater(document: handle)
    }
}

/// Who gets an opened document (retained across the C call, released once by the callback).
@MainActor final class OpenTicket {
    let url: URL
    let deliver: @MainActor (Result<Document, Document.OpenError>?) -> Void

    init(url: URL, deliver: @escaping @MainActor (Result<Document, Document.OpenError>?) -> Void) {
        self.url = url
        self.deliver = deliver
    }
}

/// Who gets the page labels (retained across the C call, released once by the callback).
@MainActor final class LabelsTicket {
    let deliver: @MainActor ([String]) -> Void

    init(deliver: @escaping @MainActor ([String]) -> Void) { self.deliver = deliver }
}
