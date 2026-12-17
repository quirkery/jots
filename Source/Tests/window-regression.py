from pathlib import Path
s=(Path(__file__).resolve().parent.parent/'Sources/main.swift').read_text()
controls=s[s.index('    func hide()'):s.index('    var preferredScreen:')].replace('@objc ','')
policy=s[s.index('    func windowDidResignKey('):s.index('    func windowDidBecomeKey(')]
pin=s[s.index('    func applyPinState()'):s.index('    func windowShouldClose(')]
geometry=s[s.index('    func fittedFrame('):s.index('    func initialFrame(')]
script='''import Foundation
import AppKit
final class FakePanel: NSObject {
 var minSize = NSSize(width: 420, height: 320)
 var isVisible = true
 var isMiniaturized = false
 var isKeyWindow = false
 var isFloatingPanel = false
 var level: NSWindow.Level = .normal
 var collectionBehavior: NSWindow.CollectionBehavior = []
 var raises = 0
 func orderFrontRegardless() { raises += 1 }
 var hides = 0
 var shows = 0
 func orderOut(_ sender: Any?) { isVisible = false; isKeyWindow = false; hides += 1 }
}
final class Subject {
 var panel = FakePanel()
 var isPinned = false
 var fullscreenInProgress = false
 var isFullscreen = false
 var fullscreenRequests = 0
 func toggleFullscreen() { fullscreenRequests += 1 }
 func updatePrivacy() {}
 func js(_ function: String, _ args: [Any]) {}
 func show() { panel.isVisible = true; panel.isMiniaturized = false; panel.isKeyWindow = true; panel.shows += 1 }
'''+controls+policy.replace('as? NSWindow', 'as? FakePanel')+pin+geometry+'''}
let subject = Subject()
let bounds = NSRect(x: 40, y: 24, width: 800, height: 620)
let normal = NSRect(x: 85, y: 100, width: 480, height: 370)
precondition(subject.fittedFrame(normal, within: bounds) == normal, "visible saved frame must retain its size and position")
let offScreen = NSRect(x: 900, y: -100, width: 1000, height: 50)
precondition(subject.fittedFrame(offScreen, within: bounds) == NSRect(x: 40, y: 24, width: 800, height: 320), "offscreen or oversized saved frame must use available bounds")
print("PASS: preserve visible window geometry and clamp offscreen frames")
subject.applyPinState()
precondition(subject.panel.level == .normal && !subject.panel.isFloatingPanel)
precondition(subject.panel.collectionBehavior == [.moveToActiveSpace, .fullScreenPrimary])
subject.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification, object: subject.panel))
subject.applicationDidResignActive(Notification(name: NSApplication.didResignActiveNotification))
precondition(subject.panel.isVisible && subject.panel.hides == 0, "focus loss must leave a normal window visible")
subject.togglePin()
precondition(subject.panel.isVisible && subject.panel.isFloatingPanel && subject.panel.level == .floating)
precondition(subject.panel.collectionBehavior == [.canJoinAllSpaces, .fullScreenAuxiliary] && subject.panel.raises == 1)
subject.togglePin()
precondition(subject.panel.isVisible && !subject.panel.isFloatingPanel && subject.panel.level == .normal)
precondition(subject.panel.collectionBehavior == [.moveToActiveSpace, .fullScreenPrimary] && subject.panel.raises == 1)
subject.toggle()
precondition(!subject.panel.isVisible && subject.panel.hides == 1)
subject.toggle()
precondition(subject.panel.isVisible && subject.panel.shows == 1)
subject.panel.isMiniaturized = true
subject.toggle()
precondition(!subject.panel.isMiniaturized && subject.panel.shows == 2, "menu toggle restores a minimized window")
subject.fullscreenInProgress = true
subject.togglePin()
precondition(subject.panel.level == .normal && subject.panel.raises == 1)
subject.hide()
precondition(subject.panel.isVisible && subject.fullscreenRequests == 1, "manual hide in fullscreen requests a native exit")
subject.fullscreenInProgress = false
subject.applyPinState()
precondition(subject.panel.level == .floating && subject.panel.raises == 2)
print("PASS: normal focus loss, pin and unpin levels, manual visibility, and restored pin after fullscreen")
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
