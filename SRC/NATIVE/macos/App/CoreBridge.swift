// CoreBridge.swift — start-up of the C API and small conversions (task 11.3b).
// Plan.md §6 Phase 11; SRC/DOC/macos-design.md §3 (decisions 1, 2, 4). Unverified shell code
// (Plan.md §8): it only moves data between AppKit and the core's C API.

import Foundation
import LeanPdfC

/// Helpers around the C API that every other file uses.
enum Core {
    /// Converts a malloc'd UTF-8 string from the C API and frees it.
    static func take(_ p: UnsafeMutablePointer<CChar>?) -> String? {
        guard let p else { return nil }
        defer { free(p) }
        return String(cString: p)
    }

    /// Converts a borrowed C string ("" for NULL).
    static func string(_ p: UnsafePointer<CChar>?) -> String {
        guard let p else { return "" }
        return String(cString: p)
    }

    /// Converts a borrowed mutable C string ("" for NULL).
    static func string(_ p: UnsafeMutablePointer<CChar>?) -> String {
        guard let p else { return "" }
        return String(cString: p)
    }

    /// Initialises the Lean runtime and the four modules, on the main thread, once.
    /// Returns an error message, or nil on success.
    @MainActor static func initialise() -> String? {
        if leanpdf_init() != 0 { return "the core could not be initialised (leanpdf_init)" }
        if leanpdf_view_init() != 0 { return "the view module could not be initialised" }
        if leanpdf_marks_init() != 0 { return "the marks module could not be initialised" }
        if leanpdf_select_init() != 0 { return "the selection module could not be initialised" }
        return nil
    }

    /// The confined `worker` executable: `Contents/Helpers/worker` inside the app bundle, else
    /// `worker` next to the executable (SRC/NATIVE/macos/build/ for the unbundled binary). Absolute,
    /// because the session spawns it with cwd `/` and an empty environment (task 12.2b).
    static func workerPath() -> String? {
        let exe = (Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0]))
            .resolvingSymlinksInPath()
        let dir = exe.deletingLastPathComponent()
        let candidates = [
            dir.deletingLastPathComponent().appendingPathComponent("Helpers/worker"),
            dir.appendingPathComponent("worker"),
        ]
        for url in candidates where FileManager.default.isExecutableFile(atPath: url.path) {
            return url.standardizedFileURL.path
        }
        return nil
    }

    /// Hands the worker path to the C API (`leanpdf_set_worker_path`). Returns an error message
    /// when there is no worker or the call fails.
    static func configureWorker() -> String? {
        guard let path = workerPath() else {
            return "the document worker is missing (expected Contents/Helpers/worker or worker next to the executable)"
        }
        if leanpdf_set_worker_path(path) != 0 { return "leanpdf_set_worker_path failed for \(path)" }
        return nil
    }

    /// An exact rational for a display length in points, in 1/64 steps (the view module's
    /// quantum): backing scales, pinch zooms, anchor offsets, and the fallback page box when a
    /// page has no exact geometry (see Document).
    /// Never traps: a non-finite value is 0, a huge one is clamped to ±2^52 / 64.
    static func rat(_ x: Double) -> leanpdf_rat {
        let v = (x * 64).rounded()
        guard v.isFinite else { return leanpdf_rat(num: 0, den: 64) }
        let limit = 4_503_599_627_370_496.0 // 2^52
        return leanpdf_rat(num: Int64(min(max(v, -limit), limit)), den: 64)
    }

    /// Where documents and marks stores are released (task 29.12b): the last release of a document
    /// waits for its worker's end (at most 2 s), so it never runs on the main thread. Concurrent: one
    /// that waits holds up no other.
    static let releases = DispatchQueue(label: "org.leanpdf.release", qos: .userInitiated, attributes: .concurrent)

    /// Drops the caller's reference to a document, off the main thread.
    static func releaseLater(document h: OpaquePointer) {
        let bits = UInt(bitPattern: h)
        releases.async {
            leanpdf_thread_enter()
            leanpdf_doc_release(OpaquePointer(bitPattern: bits))
        }
    }

    /// Drops the caller's reference to a marks store (which holds its document), off the main thread.
    static func releaseLater(marks h: OpaquePointer) {
        let bits = UInt(bitPattern: h)
        releases.async {
            leanpdf_thread_enter()
            leanpdf_marks_release(OpaquePointer(bitPattern: bits))
        }
    }

    /// Milliseconds since an arbitrary origin (monotonic).
    static func nowMs() -> Double {
        Double(DispatchTime.now().uptimeNanoseconds) / 1e6
    }
}
