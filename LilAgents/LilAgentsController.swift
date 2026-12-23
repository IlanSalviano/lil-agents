import AppKit
import os

class LilAgentsController {
    var characters: [WalkerCharacter] = []
    private var displayLink: CVDisplayLink?
    /// The display link fires on its own thread at the display refresh rate. Only one
    /// tick may be queued on main at a time; otherwise a stalled main thread (sleep/wake,
    /// display reconfiguration, a slow frame) piles up blocks until the app runs out of memory.
    private let tickPending = OSAllocatedUnfairLock(initialState: false)
    private var lifecycleObservers: [(NotificationCenter, NSObjectProtocol)] = []
    private var cachedDockPrefs: DockPrefs?
    private var dockPrefsReadAt: CFTimeInterval = 0
    private static let dockPrefsRefreshInterval: CFTimeInterval = 2.0
    /// Characters shown at launch; the rest start hidden and can be enabled from the menu.
    private static let visibleAtLaunch: Set<String> = ["Zenitsu", "Inosuke", "Tanjiro", "Nezuko", "Bill", "Amit"]
    var debugWindow: NSWindow?
    var pinnedScreenIndex: Int = -1
    private(set) var visibleFrame: CGRect?
    private static let onboardingKey = "hasCompletedOnboarding"
    private var isHiddenForEnvironment = false

    func start() {
        let char1 = WalkerCharacter(videoName: "walk-bruce-01", name: "Bruce")
        let char2 = WalkerCharacter(videoName: "walk-jazz-01", name: "Jazz")
        let char3 = WalkerCharacter(videoName: "walk-zenitsu-01", name: "Zenitsu")
        let char4 = WalkerCharacter(videoName: "walk-inosuke-01", name: "Inosuke")
        let char5 = WalkerCharacter(videoName: "walk-tanjiro-01", name: "Tanjiro")
        let char6 = WalkerCharacter(videoName: "walk-nezuko-01", name: "Nezuko")

        // Detect available providers, then set first-run defaults
        AgentProvider.detectAvailableProviders { [weak char1, weak char2, weak char3, weak char4, weak char5, weak char6] in
            guard let char1, let char2, let char3, let char4, let char5, let char6 else { return }
            if !UserDefaults.standard.bool(forKey: Self.onboardingKey) {
                let first = AgentProvider.firstAvailable
                char1.provider = first
                char2.provider = first
                char3.provider = first
                char4.provider = first
                char5.provider = first
                char6.provider = first
            }
            if UserDefaults.standard.string(forKey: "InosukeProvider") == nil {
                char4.provider = char1.provider.isAvailable ? char1.provider : AgentProvider.firstAvailable
            }
            if UserDefaults.standard.string(forKey: "TanjiroProvider") == nil {
                char5.provider = char1.provider.isAvailable ? char1.provider : AgentProvider.firstAvailable
            }
            if UserDefaults.standard.string(forKey: "NezukoProvider") == nil {
                char6.provider = char1.provider.isAvailable ? char1.provider : AgentProvider.firstAvailable
            }
        }

        char1.accelStart = 3.0
        char1.fullSpeedStart = 3.75
        char1.decelStart = 8.0
        char1.walkStop = 8.5
        char1.walkAmountRange = 0.4...0.65

        char2.accelStart = 3.9
        char2.fullSpeedStart = 4.5
        char2.decelStart = 8.0
        char2.walkStop = 8.75
        char2.walkAmountRange = 0.35...0.6

        // Continuous walk: first real step ~4.0s, walk through ~8.0s, idle after
        char3.accelStart = 4.0
        char3.fullSpeedStart = 4.5
        char3.decelStart = 7.75
        char3.walkStop = 8.5
        char3.walkAmountRange = 0.4...0.65
        // Thunder Breathing specials — random pick each time specialChance fires
        char3.specialMoves = [
            SpecialMove(videoName: "special-zenitsu-thunder-01"),
            SpecialMove(videoName: "special-zenitsu-flame-01"),
        ]
        char3.specialChance = 0.22
        // Continuous 6s clips: charge → slash ~2.5s → recovery
        char3.specialDuration = 6.0
        char3.specialDashAt = 2.5
        char3.specialTravelRange = 0.45...0.85

        char4.personality = .inosuke
        char4.accelStart = 2.0
        char4.fullSpeedStart = 2.5
        char4.decelStart = 7.0
        char4.walkStop = 7.8
        char4.walkAmountRange = 0.45...0.7
        char4.specialMoves = [
            SpecialMove(videoName: "special-inosuke-cross-01", duration: 6, dashAt: 2,
                        travelRange: 0...0, title: "Presas cruzadas", battleCry: "Presas cruzadas!"),
            SpecialMove(videoName: "special-inosuke-rush-01", duration: 10, dashAt: 1,
                        travelRange: 0.35...0.65, travelDuration: 4.6,
                        title: "Investida da fera", battleCry: "Sai da frente!"),
        ]
        char4.specialChance = 0.32
        char4.characterColor = NSColor(red: 0.39, green: 0.70, blue: 0.86, alpha: 1)
        if UserDefaults.standard.string(forKey: "InosukeSize") == nil {
            char4.size = char1.size
        }

        char5.personality = .tanjiro
        // Generated walk begins immediately; match Dock movement to its actual steps.
        char5.accelStart = 0.0
        char5.fullSpeedStart = 0.3
        char5.decelStart = 5.0
        char5.walkStop = 5.7
        char5.walkAmountRange = 0.35...0.6
        char5.specialMoves = [
            SpecialMove(videoName: "special-tanjiro-water-01", duration: 10, dashAt: 1.5,
                        travelRange: 0...0, title: "Respiração da Água", battleCry: "Respiração da Água!"),
            SpecialMove(videoName: "special-tanjiro-hinokami-01", duration: 10, dashAt: 1.5,
                        travelRange: 0...0, title: "Hinokami Kagura", battleCry: "Hinokami Kagura!"),
        ]
        char5.specialChance = 0.25
        char5.characterColor = NSColor(red: 0.22, green: 0.65, blue: 0.48, alpha: 1)
        if UserDefaults.standard.string(forKey: "TanjiroSize") == nil {
            char5.size = char1.size
        }

        char6.personality = .nezuko
        char6.accelStart = 0.0
        char6.fullSpeedStart = 0.3
        char6.decelStart = 6.3
        char6.walkStop = 7.0
        char6.walkAmountRange = 0.2...0.4
        char6.specialMoves = [
            SpecialMove(videoName: "special-nezuko-run-01", duration: 10, dashAt: 0,
                        travelRange: 0...0, travelDuration: 5.2,
                        title: "Correr até o Zenitsu", battleCry: "Zenitsu! Me espera! ♡",
                        approachCharacter: "Zenitsu"),
            SpecialMove(videoName: "special-nezuko-awaken-01", duration: 10, dashAt: 3.6667,
                        travelRange: 0.12...0.24, travelDuration: 1.8333,
                        title: "Despertar: salto da Nezuko", battleCry: "Vou proteger meus amigos!"),
        ]
        char6.specialChance = 0.3
        char6.characterColor = NSColor(red: 0.94, green: 0.49, blue: 0.65, alpha: 1)
        if UserDefaults.standard.string(forKey: "NezukoSize") == nil {
            char6.size = char1.size
        }

        char1.yOffset = -3
        char2.yOffset = -7
        // Zenitsu's per-frame sole measurements replace the fixed vertical nudge.
        char3.yOffset = 0
        char1.characterColor = NSColor(red: 0.4, green: 0.72, blue: 0.55, alpha: 1.0)
        char2.characterColor = NSColor(red: 1.0, green: 0.4, blue: 0.0, alpha: 1.0)
        char3.characterColor = NSColor(red: 1.0, green: 0.85, blue: 0.15, alpha: 1.0)

        char1.flipXOffset = 0
        char2.flipXOffset = -9
        char3.flipXOffset = 0

        char1.positionProgress = 0.2
        char2.positionProgress = 0.55
        char3.positionProgress = 0.3
        char4.positionProgress = 0.7
        char5.positionProgress = 0.5
        char6.positionProgress = 0.12

        char1.pauseEndTime = CACurrentMediaTime() + Double.random(in: 0.5...2.0)
        char2.pauseEndTime = CACurrentMediaTime() + Double.random(in: 8.0...14.0)
        char3.pauseEndTime = CACurrentMediaTime() + Double.random(in: 3.0...7.0)
        char4.pauseEndTime = CACurrentMediaTime() + 1.0
        char5.pauseEndTime = CACurrentMediaTime() + 2.5
        char6.pauseEndTime = CACurrentMediaTime() + 4.0

        char1.setup()
        char2.setup()
        char3.setup()
        char4.setup()
        char5.setup()
        char6.setup()

        characters = [char1, char2, char3, char4, char5, char6]
        if let bill = makeBillCompanion(defaultsFrom: char1) {
            characters.append(bill)
        }
        if let amit = makeAmitCompanion(defaultsFrom: char1) {
            characters.append(amit)
        }
        characters.forEach { $0.controller = self }
        for char in characters where !Self.visibleAtLaunch.contains(char.name) {
            char.setManuallyVisible(false)
        }

        setupDebugLine()
        startDisplayLink()
        observeSystemLifecycle()

        if !UserDefaults.standard.bool(forKey: Self.onboardingKey) {
            triggerOnboarding()
        }
    }

    /// Register only a complete resource set; source-only checkouts remain runnable.
    private func makeBillCompanion(defaultsFrom other: WalkerCharacter) -> WalkerCharacter? {
        let clips = ["walk-bill-01", "special-bill-letsgo-01", "special-bill-ai-01"]
        guard clips.allSatisfy({ Bundle.main.url(forResource: $0, withExtension: "mov") != nil }),
              Bundle.main.url(forResource: "bill-animation-layouts", withExtension: "json") != nil
        else { return nil }
        let bill = WalkerCharacter(videoName: clips[0], name: "Bill")
        bill.personality = .bill
        bill.accelStart = 0
        bill.fullSpeedStart = 0.3
        bill.decelStart = 4.8
        bill.walkStop = 5.6
        bill.walkAmountRange = 0.3...0.5
        bill.specialMoves = [
            SpecialMove(videoName: clips[1], duration: 10, travelRange: 0...0,
                        title: "Let's go! — soco no ar", battleCry: "Let's go!",
                        battleCryAt: 1.8, speaksBattleCry: true),
            SpecialMove(videoName: clips[2], duration: 10, travelRange: 0...0,
                        title: "Put AI to Work! — apontar", battleCry: "Put AI to Work!",
                        battleCryAt: 2, speaksBattleCry: true),
        ]
        bill.specialChance = 0.22
        bill.characterColor = NSColor(red: 0.30, green: 0.72, blue: 0.43, alpha: 1)
        if UserDefaults.standard.string(forKey: "BillSize") == nil { bill.size = other.size }
        AgentProvider.detectAvailableProviders { [weak bill, weak other] in
            guard let bill, UserDefaults.standard.string(forKey: "BillProvider") == nil else { return }
            let preferred = other?.provider ?? .claude
            bill.provider = preferred.isAvailable ? preferred : AgentProvider.firstAvailable
        }
        bill.positionProgress = 0.85
        bill.pauseEndTime = CACurrentMediaTime() + 5.5
        bill.setup()
        return bill
    }

    /// Register only a complete resource set; source-only checkouts remain runnable.
    private func makeAmitCompanion(defaultsFrom other: WalkerCharacter) -> WalkerCharacter? {
        let clips = ["walk-amit-01", "special-amit-flow-01", "special-amit-point-01"]
        guard clips.allSatisfy({ Bundle.main.url(forResource: $0, withExtension: "mov") != nil }),
              Bundle.main.url(forResource: "amit-animation-layouts", withExtension: "json") != nil
        else { return nil }
        let amit = WalkerCharacter(videoName: clips[0], name: "Amit")
        amit.personality = .amit
        amit.accelStart = 0
        amit.fullSpeedStart = 1.0
        amit.decelStart = 5.2
        amit.walkStop = 6.5
        amit.walkAmountRange = 0.3...0.5
        amit.specialMoves = [
            SpecialMove(videoName: clips[1], duration: 10, travelRange: 0...0,
                        title: "Lets Flow! — soco no ar", battleCry: "Lets Flow!",
                        battleCryAt: 2.2, speaksBattleCry: true),
            SpecialMove(videoName: clips[2], duration: 10, travelRange: 0...0,
                        title: "Let's make work flow! — apontar", battleCry: "Let's make work flow!",
                        battleCryAt: 2, speaksBattleCry: true),
        ]
        amit.specialChance = 0.22
        amit.characterColor = NSColor(red: 0.95, green: 0.55, blue: 0.20, alpha: 1)
        if UserDefaults.standard.string(forKey: "AmitSize") == nil { amit.size = other.size }
        AgentProvider.detectAvailableProviders { [weak amit, weak other] in
            guard let amit, UserDefaults.standard.string(forKey: "AmitProvider") == nil else { return }
            let preferred = other?.provider ?? .claude
            amit.provider = preferred.isAvailable ? preferred : AgentProvider.firstAvailable
        }
        amit.positionProgress = 0.65
        amit.pauseEndTime = CACurrentMediaTime() + 7.0
        amit.setup()
        return amit
    }

    private func triggerOnboarding() {
        guard let bruce = characters.first(where: { $0.isManuallyVisible }) ?? characters.first else { return }
        bruce.isOnboarding = true
        // Show "hi!" bubble after a short delay so the character is visible first
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            bruce.currentPhrase = "hi!"
            bruce.showingCompletion = true
            bruce.completionBubbleExpiry = CACurrentMediaTime() + 600 // stays until clicked
            bruce.showBubble(text: "hi!", isCompletion: true)
            bruce.playCompletionSound()
        }
    }

    func completeOnboarding() {
        UserDefaults.standard.set(true, forKey: Self.onboardingKey)
        characters.forEach { $0.isOnboarding = false }
    }

    // MARK: - Debug

    private func setupDebugLine() {
        let win = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 100, height: 2),
                           styleMask: .borderless, backing: .buffered, defer: false)
        win.isOpaque = false
        win.backgroundColor = NSColor.red
        win.hasShadow = false
        win.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 10)
        win.ignoresMouseEvents = true
        win.collectionBehavior = [.moveToActiveSpace, .stationary]
        win.orderOut(nil)
        debugWindow = win
    }

    private func updateDebugLine(dockX: CGFloat, dockWidth: CGFloat, dockTopY: CGFloat) {
        guard let win = debugWindow, win.isVisible else { return }
        win.setFrame(CGRect(x: dockX, y: dockTopY, width: dockWidth, height: 2), display: true)
    }

    // MARK: - Dock Geometry

    private struct DockPrefs {
        var tileSize: CGFloat
        var persistentApps: Int
        var persistentOthers: Int
        var recentApps: Int
        var showRecents: Bool
        var autohide: Bool
    }

    /// Reading `com.apple.dock` parses the Dock's plist; doing it every frame allocates
    /// constantly, so the values are cached and refreshed every couple of seconds.
    private var dockPrefs: DockPrefs {
        let now = CACurrentMediaTime()
        if let cached = cachedDockPrefs, now - dockPrefsReadAt < Self.dockPrefsRefreshInterval {
            return cached
        }
        let prefs = Self.readDockPrefs()
        cachedDockPrefs = prefs
        dockPrefsReadAt = now
        return prefs
    }

    private static func readDockPrefs() -> DockPrefs {
        let dockDefaults = UserDefaults(suiteName: "com.apple.dock")

        // `double(forKey:)` and `bool(forKey:)` return 0/false for an absent key rather
        // than nil, so `?? default` never fires. The Dock only writes these keys once the
        // user changes the setting, so on a stock Dock they are missing — read the raw
        // object and fall back to the macOS defaults explicitly.
        let tileSize: CGFloat = {
            guard let raw = dockDefaults?.object(forKey: "tilesize") as? Double, raw > 0 else { return 48 }
            return CGFloat(raw)
        }()
        let showRecents = (dockDefaults?.object(forKey: "show-recents") as? Bool) ?? true
        return DockPrefs(
            tileSize: tileSize,
            persistentApps: dockDefaults?.array(forKey: "persistent-apps")?.count ?? 0,
            persistentOthers: dockDefaults?.array(forKey: "persistent-others")?.count ?? 0,
            recentApps: showRecents ? (dockDefaults?.array(forKey: "recent-apps")?.count ?? 0) : 0,
            showRecents: showRecents,
            autohide: dockDefaults?.bool(forKey: "autohide") ?? false
        )
    }

    private func getDockIconArea(screenWidth: CGFloat) -> (x: CGFloat, width: CGFloat) {
        let prefs = dockPrefs
        let slotWidth = prefs.tileSize * 1.25

        var persistentApps = prefs.persistentApps
        var persistentOthers = prefs.persistentOthers

        // Fallback for defaults reading issues
        if persistentApps == 0 && persistentOthers == 0 {
            persistentApps = 5
            persistentOthers = 3
        }

        let showRecents = prefs.showRecents
        let recentApps = prefs.recentApps
        let totalIcons = persistentApps + persistentOthers + recentApps

        var dividers = 0
        if persistentApps > 0 && (persistentOthers > 0 || recentApps > 0) { dividers += 1 }
        if persistentOthers > 0 && recentApps > 0 { dividers += 1 }
        if showRecents && recentApps > 0 { dividers += 1 }

        let dividerWidth: CGFloat = 12.0
        var dockWidth = slotWidth * CGFloat(totalIcons) + CGFloat(dividers) * dividerWidth

        // Small fudge factor for dock edge padding
        dockWidth *= 1.15

        // macOS shrinks tiles to keep the Dock on screen rather than letting it overflow,
        // so a large icon count must not push the walk range past the display edges.
        dockWidth = min(dockWidth, screenWidth * 0.95)

        let dockX = (screenWidth - dockWidth) / 2.0
        return (dockX, dockWidth)
    }

    private func dockAutohideEnabled() -> Bool {
        dockPrefs.autohide
    }

    // MARK: - Display Link

    private func startDisplayLink() {
        stopDisplayLink()
        CVDisplayLinkCreateWithActiveCGDisplays(&displayLink)
        guard let displayLink = displayLink else { return }

        let callback: CVDisplayLinkOutputCallback = { _, _, _, _, _, userInfo -> CVReturn in
            let controller = Unmanaged<LilAgentsController>.fromOpaque(userInfo!).takeUnretainedValue()
            controller.scheduleTick()
            return kCVReturnSuccess
        }

        CVDisplayLinkSetOutputCallback(displayLink, callback,
                                       Unmanaged.passUnretained(self).toOpaque())
        CVDisplayLinkStart(displayLink)
    }

    private func stopDisplayLink() {
        if let displayLink, CVDisplayLinkIsRunning(displayLink) {
            CVDisplayLinkStop(displayLink)
        }
        displayLink = nil
    }

    /// Called on the display link thread. Drops the frame if the previous one has not run yet.
    private func scheduleTick() {
        let alreadyPending = tickPending.withLock { pending in
            defer { pending = true }
            return pending
        }
        guard !alreadyPending else { return }
        DispatchQueue.main.async { [self] in
            tickPending.withLock { $0 = false }
            autoreleasepool { tick() }
        }
    }

    /// Stop animating while the Mac or its displays sleep, and rebuild the display link
    /// when displays change — a link bound to a display that went away stops firing.
    private func observeSystemLifecycle() {
        let workspace = NSWorkspace.shared.notificationCenter
        let observe: (NotificationCenter, Notification.Name, @escaping () -> Void) -> Void = { center, name, action in
            let token = center.addObserver(forName: name, object: nil, queue: .main) { _ in action() }
            self.lifecycleObservers.append((center, token))
        }
        observe(workspace, NSWorkspace.willSleepNotification) { [weak self] in self?.stopDisplayLink() }
        observe(workspace, NSWorkspace.screensDidSleepNotification) { [weak self] in self?.stopDisplayLink() }
        observe(workspace, NSWorkspace.didWakeNotification) { [weak self] in self?.restartAfterSystemChange() }
        observe(workspace, NSWorkspace.screensDidWakeNotification) { [weak self] in self?.restartAfterSystemChange() }
        observe(NotificationCenter.default, NSApplication.didChangeScreenParametersNotification) { [weak self] in
            self?.restartAfterSystemChange()
        }
    }

    private func restartAfterSystemChange() {
        characters.forEach { $0.cancelPress() }
        cachedDockPrefs = nil
        startDisplayLink()
    }

    var activeScreen: NSScreen? {
        if pinnedScreenIndex >= 0, pinnedScreenIndex < NSScreen.screens.count {
            return NSScreen.screens[pinnedScreenIndex]
        }
        // Prefer the screen that currently shows the dock (bottom inset in visibleFrame).
        // NSScreen.main changes with keyboard focus and must NOT be used here — clicking a
        // secondary display switches NSScreen.main to that display, causing characters on
        // the dock screen to be incorrectly hidden.
        if let dockScreen = NSScreen.screens.first(where: { screenHasDock($0) }) {
            return dockScreen
        }
        // Dock is auto-hidden: fall back to the primary display, identified as the screen
        // whose menu bar reserves space at the top (visibleFrame.maxY < frame.maxY).
        if let primaryScreen = NSScreen.screens.first(where: { $0.visibleFrame.maxY < $0.frame.maxY }) {
            return primaryScreen
        }
        return NSScreen.screens.first
    }

    private func screenHasDock(_ screen: NSScreen) -> Bool {
        DockVisibility.screenHasVisibleDockReservedArea(
            screenFrame: screen.frame,
            visibleFrame: screen.visibleFrame
        )
    }

    private func shouldShowCharacters(on screen: NSScreen) -> Bool {
        // User explicitly pinned to this screen — always show
        if pinnedScreenIndex >= 0, pinnedScreenIndex < NSScreen.screens.count {
            return true
        }
        return DockVisibility.shouldShowCharacters(
            screenFrame: screen.frame,
            visibleFrame: screen.visibleFrame,
            isMainScreen: screen == NSScreen.main,
            dockAutohideEnabled: dockAutohideEnabled()
        )
    }

    @discardableResult
    private func updateEnvironmentVisibility(for screen: NSScreen) -> Bool {
        let shouldShow = shouldShowCharacters(on: screen)
        guard shouldShow != !isHiddenForEnvironment else { return shouldShow }

        isHiddenForEnvironment = !shouldShow

        if shouldShow {
            characters.forEach { $0.showForEnvironmentIfNeeded() }
        } else {
            debugWindow?.orderOut(nil)
            characters.forEach { $0.hideForEnvironment() }
        }

        return shouldShow
    }

    func tick() {
        guard let screen = activeScreen else { return }
        visibleFrame = screen.visibleFrame
        guard updateEnvironmentVisibility(for: screen) else { return }

        let screenWidth = screen.frame.width
        let dockX: CGFloat
        let dockWidth: CGFloat
        let dockTopY: CGFloat

        // Dock is on this screen — constrain to dock area
        let iconArea = getDockIconArea(screenWidth: screenWidth)
        dockX = screen.frame.minX + iconArea.x
        dockWidth = iconArea.width
        dockTopY = screen.visibleFrame.origin.y

        updateDebugLine(dockX: dockX, dockWidth: dockWidth, dockTopY: dockTopY)

        let activeChars = characters.filter { $0.window.isVisible && $0.isManuallyVisible }

        let now = CACurrentMediaTime()
        let anyBusy = activeChars.contains { $0.isWalking || $0.isPlayingSpecial }
        for char in activeChars {
            if char.isIdleForPopover || !char.isOnDock { continue }
            if char.isPaused && now >= char.pauseEndTime && anyBusy {
                char.pauseEndTime = now + Double.random(in: 5.0...10.0)
            }
        }
        for char in activeChars {
            char.update(dockX: dockX, dockWidth: dockWidth, dockTopY: dockTopY)
        }

        let sorted = activeChars.sorted {
            if $0.isHeld != $1.isHeld { return $1.isHeld }
            if $0.isParked != $1.isParked { return $1.isParked }
            return $0.positionProgress < $1.positionProgress
        }
        for (i, char) in sorted.enumerated() {
            char.window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + i)
        }
    }

    deinit {
        lifecycleObservers.forEach { center, token in center.removeObserver(token) }
        stopDisplayLink()
    }
}
