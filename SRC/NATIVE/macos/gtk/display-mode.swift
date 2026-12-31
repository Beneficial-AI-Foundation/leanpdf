// Test only, for a hosted CI machine: prints the modes of the main display and sets one that holds a window of 1920 x 1080
// points at scale 1 (task 30.c11). Its desktop is 1024 x 768 at the start. Run: swift SRC/NATIVE/macos/gtk/display-mode.swift
// Exit code 0: such a mode is set; 1: there is none, or it was refused, and nothing has changed.
import CoreGraphics
import Darwin

let display = CGMainDisplayID()
let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
let modes = (CGDisplayCopyAllDisplayModes(display, options) as? [CGDisplayMode]) ?? []
func say(_ m: CGDisplayMode) -> String {
  "\(m.width)x\(m.height) points, \(m.pixelWidth)x\(m.pixelHeight) pixels, \(m.isUsableForDesktopGUI() ? "usable" : "not usable")"
}
if let now = CGDisplayCopyDisplayMode(display) { print("now: \(say(now))") }
for m in modes { print("mode: \(say(m))") }
// The menu bar and the title take some height: the smallest mode with room for them, else the smallest 1920 x 1080.
let fits = modes.filter { $0.isUsableForDesktopGUI() && $0.pixelWidth == $0.width && $0.width >= 1920 && $0.height >= 1080 }
  .sorted { $0.width * $0.height < $1.width * $1.height }
guard let best = fits.first(where: { $0.height >= 1160 }) ?? fits.first else { print("no mode of 1920 x 1080 at scale 1"); exit(1) }
var config: CGDisplayConfigRef?
guard CGBeginDisplayConfiguration(&config) == .success else { print("the configuration did not begin"); exit(1) }
let set = CGConfigureDisplayWithDisplayMode(config, display, best, nil)
let done = set == .success ? CGCompleteDisplayConfiguration(config, .forSession) : CGCancelDisplayConfiguration(config)
guard set == .success, done == .success, let after = CGDisplayCopyDisplayMode(display) else { print("refused: \(set.rawValue), \(done.rawValue)"); exit(1) }
print("set: \(say(after))")
exit(after.width == best.width && after.height == best.height ? 0 : 1)
