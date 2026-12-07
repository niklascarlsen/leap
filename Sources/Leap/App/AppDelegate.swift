import AppKit
import ApplicationServices
import LeapCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSMenuItemValidation {
    private let leapMode = LeapMode()
    private let scrollMode = ScrollMode()
    private var statusItem: NSStatusItem?
    private var leapMenuItem: NSMenuItem?
    private var scrollMenuItem: NSMenuItem?
    private var autoActivateMenuItem: NSMenuItem?
    /// Shown at the top of the menu while Leap lacks Accessibility permission.
    private var accessibilityMenuItems: [NSMenuItem] = []
    private let accessibility = AccessibilityAccess()
    private var updateMenuItem: NSMenuItem?
    private let updater = Updater(
        version: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0")
    private var hotKeyObserver: AnyObject?
    private var systemShortcutObserver: AnyObject?
    private var terminationSignal: DispatchSourceSignal?

    func applicationDidFinishLaunching(_: Notification) {
        Settings.registerDefaults()
        quitOnTerminationSignal()
        setUpMainMenu()
        setUpStatusItem()
        registerHotKeys()
        hotKeyObserver = Settings.observe([Settings.Key.leapHotKey, Settings.Key.scrollHotKey]) {
            [weak self] in
            self?.registerHotKeys()
        }
        // The Mission Control shortcut is the user's to change in System Settings.
        systemShortcutObserver = SystemShortcuts.observe { [weak self] in
            self?.registerHotKeys()
        }
        Log.app.notice("launched, accessibility trusted: \(self.accessibility.isGranted)")
        if !accessibility.isGranted {
            // The value of kAXTrustedCheckOptionPrompt; the imported global is not concurrency-safe.
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        }
        accessibility.onChange = { [weak self] _ in self?.accessibilityChanged() }
        accessibility.start()
        accessibilityChanged()
        // A new user sees which shortcuts start the modes, and where to change them.
        if Settings.isFirstLaunch() { showSettings() }
    }

    // MARK: Mission Control

    private let missionControl = MissionControlWatcher()

    private func watchMissionControl() {
        missionControl.onOpen = { [weak self] started in
            guard let self, Settings.autoActivateInMissionControl,
                !leapMode.isActive, !scrollMode.isActive
            else { return }
            leapMode.start(missionControl: started.map { .shortcut($0) } ?? .unknown)
        }
        missionControl.onClose = { [weak self] in
            guard let self, leapMode.isMissionControl else { return }
            leapMode.end()
        }
        missionControl.start()
    }

    @objc private func toggleAutoActivateInMissionControl() {
        Settings.autoActivateInMissionControl.toggle()
    }

    // MARK: Modes

    @objc private func toggleLeapMode() {
        if scrollMode.isActive { scrollMode.end() }
        leapMode.start()
    }

    @objc private func toggleScrollMode() {
        if leapMode.isActive { leapMode.end() }
        scrollMode.start()
    }

    /// Also runs whenever a shortcut changes in Settings or through `defaults write`.
    private func registerHotKeys() {
        HotKeys.shared.unregisterAll()
        show(Settings.leapHotKey, on: leapMenuItem)
        show(Settings.scrollHotKey, on: scrollMenuItem)
        if let spec = Settings.leapHotKey {
            HotKeys.shared.register(spec) { [weak self] in self?.toggleLeapMode() }
        }
        if let spec = Settings.scrollHotKey {
            HotKeys.shared.register(spec) { [weak self] in self?.toggleScrollMode() }
        }
        if let spec = MissionControlWatcher.shortcut {
            HotKeys.shared.observe(spec) { [weak self] in
                guard let self else { return }
                // Closing: the windows start moving back now, so the labels go now too.
                if missionControl.isOpen, leapMode.isMissionControl { leapMode.end() }
                missionControl.expectChange()
            }
        }
    }

    private func show(_ spec: HotKeySpec?, on item: NSMenuItem?) {
        guard let item else { return }
        let equivalent = spec.flatMap(KeyboardLayout.menuKeyEquivalent(for:))
        item.keyEquivalent = equivalent?.key ?? ""
        item.keyEquivalentModifierMask = equivalent?.modifiers ?? []
    }

    // MARK: Permission

    /// At launch and whenever the permission is given or taken back, so neither needs a
    /// relaunch.
    private func accessibilityChanged() {
        let granted = accessibility.isGranted
        statusItem?.button?.appearsDisabled = !granted
        for item in accessibilityMenuItems { item.isHidden = granted }
        guard granted else {
            // The modes' swallowing taps go with the modes, see `EventTap`.
            HotKeys.shared.stopTaps()
            if leapMode.isActive { leapMode.end() }
            if scrollMode.isActive { scrollMode.end() }
            return
        }
        // The event tap and the Dock observer can only be created with the permission.
        registerHotKeys()
        watchMissionControl()
        Task(priority: .utility) { await ElementFinder.warmUpMenuExtras() }
    }

    @objc private func checkForUpdates() {
        updater?.checkForUpdates()
    }

    @objc private func openAccessibilitySettings() {
        AccessibilityAccess.openSystemSettings()
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem === updateMenuItem { return updater?.canCheckForUpdates ?? false }
        return menuItem !== leapMenuItem && menuItem !== scrollMenuItem || accessibility.isGranted
    }

    // MARK: Menus

    /// Never shown, since Leap is a menu bar agent, but its key equivalents still work in
    /// the Settings window: ⌘W closes it, ⌘Q quits, and the Edit commands work in its text field.
    private func setUpMainMenu() {
        let appMenu = NSMenu(title: "Leap")
        appMenu.addItem(
            withTitle: "Quit Leap", action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q")
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(
            withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(
            withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(
            withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let mainMenu = NSMenu()
        for menu in [appMenu, editMenu, windowMenu] {
            let item = NSMenuItem()
            item.submenu = menu
            mainMenu.addItem(item)
        }
        NSApp.mainMenu = mainMenu
    }

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = MenuBarIcon.image()
        let menu = NSMenu()
        let notice = menu.addItem(
            withTitle: "Leap Needs Accessibility Access…",
            action: #selector(openAccessibilitySettings), keyEquivalent: "")
        let noticeSeparator = NSMenuItem.separator()
        menu.addItem(noticeSeparator)
        accessibilityMenuItems = [notice, noticeSeparator]
        leapMenuItem = menu.addItem(
            withTitle: "Leap", action: #selector(toggleLeapMode), keyEquivalent: "")
        scrollMenuItem = menu.addItem(
            withTitle: "Scroll", action: #selector(toggleScrollMode), keyEquivalent: "")
        menu.addItem(.separator())
        autoActivateMenuItem = menu.addItem(
            withTitle: "Leap in Mission Control",
            action: #selector(toggleAutoActivateInMissionControl),
            keyEquivalent: ""
        )
        menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        if let updater {
            let item = menu.addItem(
                withTitle: "Check for Updates…", action: #selector(checkForUpdates),
                keyEquivalent: "")
            updater.onPendingUpdate = { [weak self, weak item] version in
                item?.title = version.map { "Install Leap \($0)…" } ?? "Check for Updates…"
                self?.statusItem?.button?.image = MenuBarIcon.image(withDot: version != nil)
            }
            updateMenuItem = item
        }
        menu.addItem(.separator())
        menu.addItem(
            withTitle: "Quit Leap", action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q")
        for menuItem in menu.items where menuItem.action != #selector(NSApplication.terminate(_:)) {
            menuItem.target = self
        }
        menu.delegate = self
        item.menu = menu
        statusItem = item
        ElementFinder.ownStatusItem = item.button
    }

    /// Settings and `defaults write` can change this too, so it is read on every open.
    func menuNeedsUpdate(_: NSMenu) {
        accessibility.update()
        autoActivateMenuItem?.state = Settings.autoActivateInMissionControl ? .on : .off
    }

    private let settingsWindow = SettingsWindow()

    /// Opening Leap again (Spotlight, Finder) while it runs shows Settings.
    /// Quitting from Settings would leave macOS to pick some background process as the
    /// active app; hiding first hands the keyboard back to the app that was in front.
    func applicationWillTerminate(_: Notification) {
        stopColorSampler()
        if NSApp.isActive { NSApp.hide(nil) }
    }

    /// The color panel's eyedropper runs in a system process, ColorSampler, that covers
    /// every screen and takes every click until a color is picked. It outlives a client that
    /// quits while it samples and ignores SIGTERM, which would leave the mouse dead, so Leap
    /// ends it when it quits. Only when Leap has opened the color panel: otherwise any
    /// sampler running belongs to another app.
    private func stopColorSampler() {
        guard NSColorPanel.sharedColorPanelExists else { return }
        for sampler in NSRunningApplication.runningApplications(
            withBundleIdentifier: "com.apple.appkit.xpc.ColorSampler")
        {
            // `forceTerminate` returns without effect on this system process; SIGKILL works.
            let pid = sampler.processIdentifier
            let ended = kill(pid, SIGKILL) == 0
            Log.app.notice(
                "ending the color sampler, pid \(pid): \(ended ? "done" : "failed", privacy: .public)"
            )
        }
    }

    /// `kill`, `pkill` and the install script quit Leap through the same path as the menu,
    /// so `applicationWillTerminate` cleans up.
    private func quitOnTerminationSignal() {
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler {
            MainActor.assumeIsolated { NSApp.terminate(nil) }
        }
        source.resume()
        terminationSignal = source
    }

    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        showSettings()
        return false
    }

    @objc private func showSettings() {
        settingsWindow.show()
    }
}
