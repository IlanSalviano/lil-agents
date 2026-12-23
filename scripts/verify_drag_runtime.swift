// Run in an isolated .app with the production resources, without LilAgentsApp.swift.
import AVFoundation
import AppKit

@main
struct DragRuntimeReview {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        WalkerCharacter.soundsEnabled = false
        let cast = ["Bruce", "Jazz", "Zenitsu", "Inosuke", "Tanjiro", "Nezuko", "Bill", "Amit"]
        var defaults: [String: Any] = ["hasCompletedOnboarding": true]
        for name in cast {
            defaults[name + "Size"] = "large"
            defaults[name + "Provider"] = "codex"
        }
        UserDefaults.standard.setVolatileDomain(defaults, forName: UserDefaults.argumentDomain)
        let controller = LilAgentsController()
        controller.pinnedScreenIndex = 0
        controller.start()
        let characters = controller.characters
        precondition(characters.map(\.name) == cast)
        let screen = controller.activeScreen!.visibleFrame
        for c in characters {
            c.setManuallyVisible(true)
            c.pauseEndTime = CACurrentMediaTime() + 3600
            precondition(c.window.styleMask.contains(.nonactivatingPanel))
        }
        controller.tick()
        try await Task.sleep(for: .milliseconds(450))
        func center(_ c: WalkerCharacter) -> CGPoint { CGPoint(x: c.window.frame.midX, y: c.window.frame.midY) }
        func expect(_ ok: Bool, _ message: String) {
            if !ok { fputs("FAIL: \(message)\n", stderr); exit(1) }
        }
        for (i, c) in characters.enumerated() {
            let start = center(c)
            let target = CGPoint(x: screen.midX + (CGFloat(i) - 3.5) * min(screen.width / 9, 150), y: start.y + 55)
            c.press(at: start)
            c.drag(to: target)
            expect(c.isHeld && c.session == nil && !c.isIdleForPopover, "\(c.name) held without chat")
            expect(hypot(center(c).x - target.x, center(c).y - target.y) < 2, "\(c.name) tracks cursor")
        }
        try await Task.sleep(for: .milliseconds(850))
        for c in characters {
            expect(c.queuePlayer.rate == 0 && c.playerLayer.isHidden, "\(c.name) uses suspended sprites")
        }
        print("PASS: all eight held and animated")
        for c in characters {
            let point = center(c)
            c.drag(to: CGPoint(x: point.x + 60, y: point.y))
        }
        try await Task.sleep(for: .milliseconds(110))
        for c in characters {
            c.release(at: center(c))
            expect(c.isParked && !c.isHeld && c.isPaused && c.session == nil, "\(c.name) parked")
            c.pauseEndTime = 0
        }
        let parked = characters.map(center)
        try await Task.sleep(for: .milliseconds(500))
        for (i, c) in characters.enumerated() {
            expect(c.queuePlayer.rate == 0 && !c.isWalking && !c.isPlayingSpecial, "\(c.name) stayed still")
            expect(hypot(center(c).x - parked[i].x, center(c).y - parked[i].y) < 2, "\(c.name) stayed parked")
            c.returnToDock()
            expect(c.isOnDock && center(c).y < screen.midY, "\(c.name) returned")
        }
        print("PASS: drop, playback cancellation, parking through ticks and Dock return")
        let zenitsu = characters[2]
        zenitsu.startSpecial(at: 1)
        expect(zenitsu.displayHeight > 450, "large special canvas")
        let previous = zenitsu.positionProgress
        zenitsu.press(at: center(zenitsu))
        zenitsu.drag(to: CGPoint(x: screen.minX - 300, y: screen.maxY + 300))
        expect(!zenitsu.isPlayingSpecial && zenitsu.displayHeight == 200, "interrupt special")
        expect(zenitsu.positionProgress == previous, "no automatic dash on interruption")
        expect(zenitsu.window.frame.minX >= screen.minX && zenitsu.window.frame.maxY <= screen.maxY, "edge clamp")
        zenitsu.hideForEnvironment()
        zenitsu.showForEnvironmentIfNeeded()
        controller.tick()
        expect(!zenitsu.isHeld && zenitsu.isOnDock, "interrupted grab cancels on hide")
        print("PASS: interruption during special, clamping and hide/show")
        let jazz = characters[1]
        try await Task.sleep(for: .milliseconds(200))
        jazz.createPopoverWindow()
        jazz.isIdleForPopover = true
        jazz.terminalView?.inputField.stringValue = "unsent draft"
        // Exercise AppKit dispatch, including the video alpha hit test. No system-wide events.
        func sendMouse(_ type: NSEvent.EventType) {
            let event = NSEvent.mouseEvent(with: type,
                                           location: jazz.window.convertPoint(fromScreen: center(jazz)),
                                           modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: jazz.window.windowNumber, context: nil,
                                           eventNumber: 1, clickCount: 1, pressure: 1)!
            jazz.window.sendEvent(event)
        }
        sendMouse(.leftMouseDown)
        try await Task.sleep(for: .milliseconds(350))
        expect(jazz.isHeld, "long press lifts without movement")
        sendMouse(.leftMouseDragged)
        sendMouse(.leftMouseUp)
        expect(!jazz.isHeld && (jazz.isParked || jazz.isFalling) && !jazz.window.isKeyWindow,
               "drag releases without taking focus")
        jazz.returnToDock()
        jazz.press(at: center(jazz))
        let top = CGPoint(x: screen.maxX, y: screen.maxY)
        jazz.drag(to: top)
        expect(jazz.isIdleForPopover && jazz.terminalView?.inputField.stringValue == "unsent draft", "preserve chat draft")
        expect(screen.contains(jazz.popoverWindow!.frame) && jazz.popoverWindow!.frame.maxY < center(jazz).y,
               "popover fits below parked companion")
        jazz.release(at: CGPoint(x: screen.maxX - 100, y: screen.minY + 120))
        jazz.press(at: center(jazz))
        jazz.release(at: center(jazz))
        expect(!jazz.isIdleForPopover && jazz.isParked, "short click closes existing chat while parked")
        print("PASS: long press, moving with chat, draft preservation and short click")
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        for size in CharacterSize.allCases {
            for c in characters {
                c.returnToDock()
                defaults[c.name + "Size"] = size.rawValue
            }
            UserDefaults.standard.setVolatileDomain(defaults, forName: UserDefaults.argumentDomain)
            for c in characters {
                c.updateDimensions()
                c.pauseEndTime = CACurrentMediaTime() + 3600
                c.goingRight = size == .medium
                c.updateFlip()
            }
            controller.tick()
            for (i, c) in characters.enumerated() {
                let target = CGPoint(x: screen.midX + 100 * CGFloat(i - 4), y: screen.maxY - 160)
                c.press(at: center(c))
                c.drag(to: target)
                c.release(at: target)
                expect(c.isFalling == !reduced && !c.isHeld, "high drop from \(c.name)")
                expect(c.window.ignoresMouseEvents == !reduced, "falling window ignores clicks")
            }
            try await Task.sleep(for: .seconds(2))
            for c in characters {
                expect(!c.isFalling && !c.window.ignoresMouseEvents && !c.playerLayer.isHidden, "restored after fall")
                expect(c.queuePlayer.rate == 0 && c.session == nil, "no pending playback or chat")
                if !reduced {
                    let soles = c.window.frame.minY + c.displayHeight * CharacterAnimationLayout.forVideo(c.videoName).bottomPaddingFraction(at: 0)
                    expect(abs(soles - screen.minY - c.yOffset) < 2, "touchdown at \(size) for \(c.name)")
                }
            }
            print("PASS: all eight high drops at \(size)")
        }
        for c in characters { c.setManuallyVisible(false) }
    }
}
