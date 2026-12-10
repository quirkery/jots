from pathlib import Path
s=(Path(__file__).resolve().parent.parent/'Sources/main.swift').read_text()
controls=s[s.index('    func cancelAutoHide()'):s.index('    var preferredScreen:')].replace('@objc ','')
policy=s[s.index('    func requestAutoHide()'):s.index('    func windowDidResignKey(')]
geometry=s[s.index('    func fittedFrame('):s.index('    func initialFrame(')]
script='''import Foundation
import CoreGraphics
final class FakePanel {
 var minSize = NSSize(width: 420, height: 320)
 var isVisible = true
 var isKeyWindow = false
 var hides = 0
 var shows = 0
 func orderOut(_ sender: Any?) { isVisible = false; isKeyWindow = false; hides += 1 }
}
final class Subject {
 var panel = FakePanel()
 var isPinned = false
 var fullscreenInProgress = false
 var fullscreenRequests = 0
 func toggleFullscreen() { fullscreenRequests += 1 }
 func updatePrivacy() {}
 var pendingAutoHide: DispatchWorkItem?
 func show() { cancelAutoHide(); panel.isVisible = true; panel.isKeyWindow = true; panel.shows += 1 }
'''+controls+policy+geometry+'''}
let subject = Subject()
let bounds = NSRect(x: 40, y: 24, width: 800, height: 620)
let normal = NSRect(x: 85, y: 100, width: 480, height: 370)
precondition(subject.fittedFrame(normal, within: bounds) == normal, "visible saved frame must retain its size and position")
let offScreen = NSRect(x: 900, y: -100, width: 1000, height: 50)
precondition(subject.fittedFrame(offScreen, within: bounds) == NSRect(x: 40, y: 24, width: 800, height: 320), "offscreen or oversized saved frame must use available bounds")
print("PASS: preserve visible window geometry and clamp offscreen frames")
var steps: [() -> Void] = [
 { subject.requestAutoHide(); subject.toggle() },
 { precondition(!subject.panel.isVisible && subject.panel.hides == 1 && subject.panel.shows == 0, "visible icon click must hide once without reopening")
   subject.toggle(); subject.requestAutoHide() },
 { precondition(subject.panel.isVisible && subject.panel.hides == 1 && subject.panel.shows == 1, "freshly opened focused window must stay open")
   subject.panel.isKeyWindow = false; subject.requestAutoHide() },
 { precondition(!subject.panel.isVisible && subject.panel.hides == 2, "outside focus loss must hide")
   subject.show(); subject.isPinned = true; subject.panel.isKeyWindow = false; subject.requestAutoHide() },
 { precondition(subject.panel.isVisible && subject.panel.hides == 2, "pinned window must remain visible")
   subject.isPinned = false; subject.requestAutoHide(); subject.panel.isKeyWindow = true },
 { precondition(subject.panel.isVisible && subject.panel.hides == 2, "regained focus must prevent stale auto-hide")
   subject.panel.isKeyWindow = false; subject.requestAutoHide(); subject.hide(); subject.show() },
 { precondition(subject.panel.isVisible && subject.panel.hides == 3, "manual hide followed by show must cancel old auto-hide")
   subject.fullscreenInProgress = true; subject.panel.isKeyWindow = false; subject.requestAutoHide() },
 { precondition(subject.panel.isVisible && subject.panel.hides == 3, "fullscreen focus loss must leave the window visible")
   subject.hide()
   precondition(subject.panel.isVisible && subject.fullscreenRequests == 1, "manual hide in fullscreen requests a native exit")
   print("PASS: visibility toggles, focus recovery, pinned visibility, and fullscreen focus protection"); exit(0) }
]
func next() {
 guard !steps.isEmpty else { return }
 let step = steps.removeFirst()
 step()
 DispatchQueue.main.async { next() }
}
DispatchQueue.main.async { next() }
dispatchMain()
'''

assert 'button.sendAction(on: [.leftMouseDown, .rightMouseUp])' in s
assert 'panel.backgroundColor = color.withAlphaComponent' not in s
assert 'roundedContent.layer?.masksToBounds = true' in s
assert 'roundedContent.layer?.backgroundColor' in s
print('PASS: mouse-down binding and rounded transparent outer window structure')

import tempfile
import subprocess
with tempfile.TemporaryDirectory(prefix='sticky-window-test-') as work:
    root = Path(work)
    source = root/'window-regression.swift'
    source.write_text(script)
    binary = root/'window-regression'
    subprocess.run(['xcrun','swiftc','-swift-version','5','-module-cache-path',str(root/'module-cache'),str(source),'-o',str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
