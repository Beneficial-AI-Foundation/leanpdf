// main.swift — entry point of the native macOS shell (task 11.3b).
// Plan.md §6 Phase 11; SRC/DOC/macos-design.md §3 decision 6 (Swift over the C API).
//
//   LeanPdf [--] [FILE.pdf]                         the app (normally launched from the bundle)
// Only in the test build (SRC/NATIVE/macos/build/test/, compiled with -D LEANPDF_TEST_MODES together with
// SelfTest*.swift and SmokeSession.swift; task 18.7, #44): the shipped app has neither mode and
// reads neither variable (SRC/NATIVE/macos/build.sh checks its binary for the names).
//   LEANPDF_MACOS_SELFTEST=DIR leanpdf-mac FILE.pdf the headless self-test (SRC/NATIVE/macos/selftest.sh):
//       activation policy Prohibited before anything else, no window, never `run` or activate;
//       renders through the full v2 path and exits with 0 when `failures: 0`.
//   LEANPDF_MACOS_SESSION=SCRIPT LEANPDF_MACOS_SESSION_OUT=DIR leanpdf-mac
//       the scripted headless session (task 11.5, SmokeSession.swift; SRC/TOOLS/macos-smoke.sh,
//       SRC/TOOLS/macos-corpus.sh): Prohibited as the self-test, exits with 0 when no check failed.

import AppKit

#if LEANPDF_TEST_MODES
let processStartMs = Core.nowMs()
let selfTestDir = ProcessInfo.processInfo.environment["LEANPDF_MACOS_SELFTEST"].flatMap { $0.isEmpty ? nil : $0 }
let sessionScript = ProcessInfo.processInfo.environment["LEANPDF_MACOS_SESSION"].flatMap { $0.isEmpty ? nil : $0 }
let app = NSApplication.shared
// Never become a UI app in the self-test or a session: no Dock icon, no activation, no window.
app.setActivationPolicy(selfTestDir != nil || sessionScript != nil ? .prohibited : .regular)
#else
let app = NSApplication.shared
app.setActivationPolicy(.regular)
#endif

if let problem = Core.initialise() {
    FileHandle.standardError.write(Data("LeanPDF: \(problem)\n".utf8))
    exit(1)
}

// File arguments. AppKit's own `-Name value` defaults arguments are skipped, but an argument
// that names an existing file is a file even when it begins with "-" (`-notes.pdf`), and every
// argument after "--" is a file.
var fileArgs: [String] = []
var argIndex = 1
let argv = CommandLine.arguments
var onlyFiles = false
while argIndex < argv.count {
    let arg = argv[argIndex]
    if onlyFiles {
        fileArgs.append(arg)
        argIndex += 1
    } else if arg == "--" {
        onlyFiles = true
        argIndex += 1
    } else if arg.hasPrefix("-") && !FileManager.default.fileExists(atPath: arg) {
        argIndex += 2
    } else {
        fileArgs.append(arg)
        argIndex += 1
    }
}

#if LEANPDF_TEST_MODES
if let script = sessionScript {
    let env = ProcessInfo.processInfo.environment
    exit(SmokeSession.run(script: script, out: env["LEANPDF_MACOS_SESSION_OUT"] ?? "session-out",
                          input: env["LEANPDF_SESSION_IN"] ?? "."))
}

if let dir = selfTestDir {
    guard let path = fileArgs.first else {
        FileHandle.standardError.write(Data("self-test needs a PDF path\n".utf8))
        exit(2)
    }
    exit(SelfTest.run(dir: dir, path: path, processStartMs: processStartMs))
}
#endif

let delegate = AppDelegate(initialPath: fileArgs.first)
app.delegate = delegate
app.run()
