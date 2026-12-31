import AppKit

final class PanelApplication: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let preferences = UserDefaults.standard
    private let queue = DispatchQueue(label: "local.codex.VK03Panel.transport", qos: .utility)
    private let reader = MetricsReader()
    private let renderer = PanelRenderer()
    private let system = SystemState()
    private let touch = PanelTouch()
    private let startup = LoginStartup()
    private var panel: PanelTransport?
    private var timer: DispatchSourceTimer?
    private var statusItem: NSStatusItem?
    private var window: NSWindow?
    private var preview: NSImageView?
    private var statusLabel: NSTextField?
    private var rotations: NSPopUpButton?
    private var themePicker: NSPopUpButton?
    private var appearancePicker: NSPopUpButton?
    private var appearanceMode: PanelAppearance = PanelAppearance(rawValue: UserDefaults.standard.string(forKey: "appearance") ?? "") ?? .auto
    private var loginCheckbox: NSButton?
    private var appearanceObservation: NSKeyValueObservation?
    private var frames = 0
    private var previousError = ""
    private var lockTimer: Timer?
    private var holdTimer: Timer?
    private var pressed: TouchAction?
    private var downPoint = CGPoint.zero
    private var touchCount = 0
    private var wakeObserver: NSObjectProtocol?
    private var lastInteractionDraw = Date.distantPast
    private var page: PanelPage = .dashboard
    private var exporter: Process?
    private var lastExporterCheck = Date.distantPast
    private let version = "1.3.4"
    private let dataDirectory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("VK03Panel", isDirectory: true)
    private let feedDirectory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Stats/VK03Panel", isDirectory: true)
    private enum TouchAction: Equatable {
        case mute, quieter, volume, louder, previous, play, next, lock, power, hardware, card
        case back, sleep, restart, shutdown
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: "local.codex.VK03Panel")
            .filter { $0.processIdentifier != getpid() }
        if !others.isEmpty { NSApp.terminate(nil); return }
        NSApp.setActivationPolicy(.accessory)
        let main = NSMenu(), appItem = NSMenuItem(), appMenu = NSMenu()
        let quitItem = NSMenuItem(title: "退出副屏监控", action: #selector(self.quit), keyEquivalent: "q"); quitItem.target = self
        appMenu.addItem(quitItem); appItem.submenu = appMenu; main.addItem(appItem); NSApp.mainMenu = main
        self.preferences.register(defaults: ["rotation": 90, "theme": PanelTheme.tech.rawValue])
        self.renderer.theme = PanelTheme(rawValue: self.preferences.string(forKey: "theme") ?? "") ?? .tech
        self.renderer.version = self.version
        try? FileManager.default.createDirectory(at: self.dataDirectory, withIntermediateDirectories: true)
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let icon = NSImage(systemSymbolName: "display", accessibilityDescription: "VK03 副屏监控")?
            .withSymbolConfiguration(.init(pointSize: 16, weight: .medium)) {
            icon.isTemplate = true; item.button?.image = icon
        }
        item.button?.toolTip = "VK03 副屏监控 · v\(self.version)"
        let menu = NSMenu()
        let dashboard = NSMenuItem(title: "回到主界面", action: #selector(self.showDashboard), keyEquivalent: ""); dashboard.target = self; menu.addItem(dashboard)
        let hardware = NSMenuItem(title: "硬件信息", action: #selector(self.showHardware), keyEquivalent: ""); hardware.target = self; menu.addItem(hardware)
        let connect = NSMenuItem(title: "连接 Audirvana Studio…", action: #selector(self.connectAudirvana), keyEquivalent: ""); connect.target = self; menu.addItem(connect)
        menu.addItem(.separator())
        let themeMenu = NSMenu()
        let techItem = NSMenuItem(title: "科技蓝（原版）", action: #selector(self.useTechTheme), keyEquivalent: ""); techItem.target = self; themeMenu.addItem(techItem)
        let sketchItem = NSMenuItem(title: "手绘星空", action: #selector(self.useSketchTheme), keyEquivalent: ""); sketchItem.target = self; themeMenu.addItem(sketchItem)
        let nebulaItem = NSMenuItem(title: "星云动效", action: #selector(self.useNebulaTheme), keyEquivalent: ""); nebulaItem.target = self; themeMenu.addItem(nebulaItem)
        let rogItem = NSMenuItem(title: "ROG 赤焰", action: #selector(self.useRogTheme), keyEquivalent: ""); rogItem.target = self; themeMenu.addItem(rogItem)
        let pulseItem = NSMenuItem(title: "ROG 光脉", action: #selector(self.usePulseTheme), keyEquivalent: ""); pulseItem.target = self; themeMenu.addItem(pulseItem)
        let silverItem = NSMenuItem(title: "ROG 银辉", action: #selector(self.useSilverTheme), keyEquivalent: ""); silverItem.target = self; themeMenu.addItem(silverItem)
        let eyeItem = NSMenuItem(title: "ROG 星瞳", action: #selector(self.useEyeTheme), keyEquivalent: ""); eyeItem.target = self; themeMenu.addItem(eyeItem)
        let themeItem = NSMenuItem(title: "副屏主题", action: nil, keyEquivalent: ""); themeItem.submenu = themeMenu; menu.addItem(themeItem)
        let appearanceMenu = NSMenu()
        let autoItem = NSMenuItem(title: "跟随系统", action: #selector(self.useAutoAppearance), keyEquivalent: ""); autoItem.target = self; appearanceMenu.addItem(autoItem)
        let lightItem = NSMenuItem(title: "昼光模式", action: #selector(self.useLightAppearance), keyEquivalent: ""); lightItem.target = self; appearanceMenu.addItem(lightItem)
        let darkItem = NSMenuItem(title: "星夜模式", action: #selector(self.useDarkAppearance), keyEquivalent: ""); darkItem.target = self; appearanceMenu.addItem(darkItem)
        let appearanceItem = NSMenuItem(title: "副屏外观", action: nil, keyEquivalent: ""); appearanceItem.submenu = appearanceMenu; menu.addItem(appearanceItem)
        menu.addItem(.separator())
        let settings = NSMenuItem(title: "副屏设置…", action: #selector(self.showWindow), keyEquivalent: ""); settings.target = self; menu.addItem(settings)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "退出副屏监控", action: #selector(self.quit), keyEquivalent: ""); quit.target = self; menu.addItem(quit)
        menu.delegate = self
        item.menu = menu; self.statusItem = item
        self.makeWindow()
        self.appearanceObservation = NSApp.observe(\.effectiveAppearance, options: [.initial, .new]) { [weak self] _, _ in self?.applyAppearance() }
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(self.applyAppearance),
            name: NSNotification.Name("AppleInterfaceThemeChangedNotification"), object: nil)
        self.touch.onTouch = { [weak self] phase, point in self?.handleTouch(phase, point) }
        self.touch.start()
        self.wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
            object: nil, queue: .main) { [weak self] _ in self?.handleWake() }
        if !CommandLine.arguments.contains("--background") { self.showWindow() }
        self.installTimer()
        // Only ask for Automation access when Audirvana is already running.
        // Sending an AppleEvent to a stopped app would launch it at login or
        // when the panel opens, so we wait for the user to open Audirvana first.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self, self.system.isAudirvanaRunning else { return }
            self.system.connectAudirvana()
        }
    }

    private func makeWindow() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 500),
            styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "VK03 副屏监控 · v\(self.version)"; window.isReleasedWhenClosed = false; window.center()
        let content = window.contentView!
        let glass = NSGlassEffectView(frame: NSRect(x: 20, y: 438, width: 960, height: 46)); glass.cornerRadius = 18; glass.style = .regular
        let controls = NSView(frame: NSRect(x: 0, y: 0, width: 960, height: 46)); glass.contentView = controls; content.addSubview(glass)
        let picker = NSPopUpButton(frame: NSRect(x: 12, y: 9, width: 158, height: 28))
        picker.addItems(withTitles: ["方向  0°", "方向  90°", "方向  180°", "方向  270°"])
        picker.selectItem(at: [0, 90, 180, 270].firstIndex(of: self.preferences.integer(forKey: "rotation")) ?? 1)
        picker.target = self; picker.action = #selector(self.rotate); controls.addSubview(picker); self.rotations = picker
        let themePicker = NSPopUpButton(frame: NSRect(x: 178, y: 9, width: 150, height: 28))
        themePicker.addItems(withTitles: ["科技蓝（原版）", "手绘星空", "星云动效", "ROG 赤焰", "ROG 光脉", "ROG 银辉", "ROG 星瞳"])
        let currentTheme = PanelTheme(rawValue: self.preferences.string(forKey: "theme") ?? "") ?? .tech
        themePicker.selectItem(at: PanelTheme.allCases.firstIndex(of: currentTheme) ?? 0)
        themePicker.target = self; themePicker.action = #selector(self.changeTheme); controls.addSubview(themePicker); self.themePicker = themePicker
        let appearancePicker = NSPopUpButton(frame: NSRect(x: 338, y: 9, width: 112, height: 28))
        appearancePicker.addItems(withTitles: ["跟随系统", "昼光模式", "星夜模式"])
        appearancePicker.selectItem(at: PanelAppearance.allCases.firstIndex(of: self.appearanceMode) ?? 0)
        appearancePicker.target = self; appearancePicker.action = #selector(self.changeAppearance); controls.addSubview(appearancePicker); self.appearancePicker = appearancePicker
        let label = NSTextField(labelWithString: "正在连接副屏…"); label.frame = NSRect(x: 462, y: 12, width: 300, height: 22)
        label.font = .systemFont(ofSize: 12); label.textColor = .secondaryLabelColor; controls.addSubview(label); self.statusLabel = label
        let theme = NSTextField(labelWithString: "v\(self.version)"); theme.frame = NSRect(x: 780, y: 12, width: 165, height: 22)
        theme.alignment = .right; theme.font = .systemFont(ofSize: 12); theme.textColor = .secondaryLabelColor; controls.addSubview(theme)
        let image = NSImageView(frame: NSRect(x: 20, y: 64, width: 960, height: 360)); image.imageScaling = .scaleProportionallyUpOrDown
        content.addSubview(image); self.preview = image
        let checkbox = NSButton(checkboxWithTitle: "登录后自动启动", target: self, action: #selector(self.toggleStartup))
        checkbox.frame = NSRect(x: 22, y: 20, width: 180, height: 24)
        checkbox.state = self.startup.enabled ? .on : .off; content.addSubview(checkbox); self.loginCheckbox = checkbox
        let footer = NSTextField(labelWithString: "点按卡片看硬件 · 电源长按执行 · 按住 1.2 秒锁屏")
        footer.frame = NSRect(x: 360, y: 21, width: 620, height: 20); footer.alignment = .right
        footer.font = .systemFont(ofSize: 12); footer.textColor = .secondaryLabelColor; content.addSubview(footer)
        self.window = window
    }

    @objc private func applyAppearance() {
        let systemDark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let dark: Bool
        switch self.appearanceMode {
        case .dark: dark = true
        case .light: dark = false
        case .auto: dark = systemDark
        }
        self.queue.async { self.renderer.darkMode = dark; self.update() }
    }

    private func applyAppearanceMode(_ mode: PanelAppearance) {
        self.appearanceMode = mode
        self.preferences.set(mode.rawValue, forKey: "appearance")
        self.appearancePicker?.selectItem(at: PanelAppearance.allCases.firstIndex(of: mode) ?? 0)
        self.applyAppearance()
    }
    @objc private func changeAppearance() {
        let index = self.appearancePicker?.indexOfSelectedItem ?? 0
        let modes = PanelAppearance.allCases
        self.applyAppearanceMode(index >= 0 && index < modes.count ? modes[index] : .auto)
    }
    @objc private func useAutoAppearance() { self.applyAppearanceMode(.auto) }
    @objc private func useLightAppearance() { self.applyAppearanceMode(.light) }
    @objc private func useDarkAppearance() { self.applyAppearanceMode(.dark) }

    // MARK: - Metrics exporter watchdog

    private func ensureExporter() {
        guard Date().timeIntervalSince(self.lastExporterCheck) > 5 else { return }
        self.lastExporterCheck = Date()
        let sample = self.feedDirectory.appendingPathComponent("cpu-load.json")
        if let modified = try? FileManager.default.attributesOfItem(atPath: sample.path)[.modificationDate] as? Date,
           Date().timeIntervalSince(modified) < 6 { return }
        guard let binary = Bundle.main.resourceURL?.appendingPathComponent("VK03MetricsExporter"),
              FileManager.default.fileExists(atPath: binary.path) else { return }
        let process = Process()
        process.executableURL = binary
        process.standardOutput = nil; process.standardError = nil
        try? process.run()
        self.exporter = process
    }

    // Animated themes need a faster frame cadence; static themes stay at 1 fps.
    private func installTimer() {
        self.timer?.cancel()
        let interval = self.renderer.theme.animatedGIFName != nil ? 0.2 : 1.0
        let timer = DispatchSource.makeTimerSource(queue: self.queue)
        timer.schedule(deadline: .now(), repeating: interval, leeway: .milliseconds(40))
        timer.setEventHandler { [weak self] in self?.update() }
        self.timer = timer; timer.resume()
    }

    // Release a stale transport off the render queue so teardown can never
    // block frame delivery, even if a USB handle is slow to close after wake.
    private func dropPanel() {
        let stale = self.panel
        self.panel = nil
        if stale != nil {
            DispatchQueue.global(qos: .utility).async { withExtendedLifetime(stale) {} }
        }
    }

    @objc private func handleWake() {
        self.system.didWake()
        // Wait briefly for USB re-enumeration to settle, then force the next
        // update() to re-initialize the panel on a fresh handle.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let self else { return }
            self.queue.async { [weak self] in self?.dropPanel() }
        }
    }

    private func update() {
        autoreleasepool {
            self.ensureExporter()
            let metrics = self.reader.read()
            self.system.refresh(); self.renderer.system = self.system.snapshot()
            let (image, pixels) = self.renderer.render(metrics, rotation: self.preferences.integer(forKey: "rotation"))
            var status = metrics.hasStats ? "已连接 · 实时硬件数据" : "已连接 · 等待数据源"
            do {
                if self.panel == nil { let connected = try PanelTransport(); try connected.initialize(intermediate: true); self.panel = connected }
                try self.panel?.send(pixels); self.frames += 1; self.previousError = ""
            } catch {
                self.dropPanel(); status = "等待副屏 · 自动重连"
                let message = String(describing: error)
                if message != self.previousError { fputs(message + "\n", stderr); self.previousError = message }
            }
            let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
            if let encoded = try? encoder.encode(metrics) {
                try? encoded.write(to: self.dataDirectory.appendingPathComponent("metrics.json"), options: .atomic)
            }
            if self.frames % 15 == 1 { PanelRenderer.save(image, to: self.dataDirectory.appendingPathComponent("preview.png")) }
            if self.frames % 3 == 0 {
                let media = self.renderer.system
                let state: [String: Any] = ["title": media.title, "artist": media.artist, "album": media.album,
                    "playing": media.playing, "artwork": media.artwork != nil, "artworkSource": media.artworkSource,
                    "source": media.source, "duration": media.duration, "elapsed": media.elapsed,
                    "audirvana": self.system.status(), "timestamp": Date().timeIntervalSince1970]
                if let bytes = try? JSONSerialization.data(withJSONObject: state) {
                    try? bytes.write(to: self.dataDirectory.appendingPathComponent("media.json"), options: .atomic)
                }
            }
            DispatchQueue.main.async {
                if self.window?.isVisible == true { self.preview?.image = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height)) }
                self.statusLabel?.stringValue = status + (self.touch.connected ? " · 触屏已连接" : " · 等待触屏")
            }
        }
    }

    // MARK: - Touch handling

    private func logicalPoint(_ point: TouchPoint) -> CGPoint {
        switch self.preferences.integer(forKey: "rotation") {
        case 270, 180: return CGPoint(x: (1 - point.y) * 959, y: point.x * 359)
        default: return CGPoint(x: point.y * 959, y: (1 - point.x) * 359)
        }
    }

    private func action(at point: CGPoint) -> TouchAction? {
        switch self.page {
        case .dashboard:
            let targets: [(CGRect, TouchAction)] = [
                (PanelLayout.mute, .mute), (PanelLayout.quieter, .quieter), (PanelLayout.volume, .volume),
                (PanelLayout.louder, .louder), (PanelLayout.previous, .previous), (PanelLayout.play, .play),
                (PanelLayout.next, .next), (PanelLayout.lock, .lock), (PanelLayout.power, .power),
                (PanelLayout.hardwareButton, .hardware),
            ]
            if let match = targets.first(where: { $0.0.contains(point) }) { return match.1 }
            if PanelLayout.cpuCard.contains(point) || PanelLayout.memoryCard.contains(point) || PanelLayout.gpuCard.contains(point) {
                return .card
            }
            return nil
        case .hardware:
            return .back // any tap returns to the dashboard
        case .power:
            let targets: [(CGRect, TouchAction)] = [
                (PanelLayout.sleep, .sleep), (PanelLayout.restart, .restart),
                (PanelLayout.shutdown, .shutdown), (PanelLayout.cancel, .back),
                (PanelLayout.back, .back),
            ]
            return targets.first(where: { $0.0.contains(point) })?.1
        }
    }

    private func rect(for action: TouchAction) -> CGRect? {
        switch action {
        case .mute: return PanelLayout.mute
        case .quieter: return PanelLayout.quieter
        case .volume: return PanelLayout.volume
        case .louder: return PanelLayout.louder
        case .previous: return PanelLayout.previous
        case .play: return PanelLayout.play
        case .next: return PanelLayout.next
        case .lock: return PanelLayout.lock
        case .power: return PanelLayout.power
        case .hardware: return PanelLayout.hardwareButton
        case .card: return PanelLayout.cpuCard
        case .back: return PanelLayout.back
        case .sleep: return PanelLayout.sleep
        case .restart: return PanelLayout.restart
        case .shutdown: return PanelLayout.shutdown
        }
    }

    private func setPage(_ page: PanelPage) {
        self.page = page
        self.pressed = nil
        self.queue.async {
            self.renderer.page = page
            self.renderer.pressedRect = nil
            self.renderer.holdRect = nil
            self.renderer.holdProgress = 0
            self.renderer.lockProgress = 0
            self.update()
        }
    }

    private func cancelHold() {
        self.holdTimer?.invalidate(); self.holdTimer = nil
        self.lockTimer?.invalidate(); self.lockTimer = nil
        self.queue.async {
            self.renderer.holdRect = nil; self.renderer.holdProgress = 0; self.renderer.lockProgress = 0
        }
    }

    private func beginHold(_ action: TouchAction, rect: CGRect, completion: @escaping () -> Void) {
        self.cancelHold()
        let start = Date()
        self.queue.async { self.renderer.holdRect = rect; self.renderer.holdProgress = 0 }
        let timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] timer in
            guard let self, self.pressed == action else { timer.invalidate(); return }
            let progress = Date().timeIntervalSince(start) / 1.2
            self.queue.async { self.renderer.holdRect = rect; self.renderer.holdProgress = progress }
            if progress >= 1 {
                timer.invalidate()
                self.queue.async { self.renderer.holdRect = nil; self.renderer.holdProgress = 0 }
                completion()
            }
        }
        self.holdTimer = timer
    }

    private func handleTouch(_ phase: PanelTouch.Phase, _ raw: TouchPoint) {
        let point = self.logicalPoint(raw)
        switch phase {
        case .down:
            self.pressed = self.action(at: point); self.downPoint = point
            self.drawInteraction(at: point, force: true)
            guard let action = self.pressed else { return }
            switch action {
            case .volume: self.changeVolume(at: point)
            case .lock:
                guard self.system.snapshot().canLock, let rect = self.rect(for: action) else { return }
                let start = Date()
                let timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] timer in
                    guard let self, self.pressed == .lock else { timer.invalidate(); return }
                    let progress = Date().timeIntervalSince(start) / 1.2
                    self.queue.async { self.renderer.lockProgress = progress }
                    if progress >= 1 {
                        timer.invalidate(); self.pressed = nil
                        self.queue.async { self.renderer.lockProgress = 0 }
                        self.system.lockScreen()
                    }
                }
                self.lockTimer = timer
                _ = rect
            case .sleep, .restart, .shutdown:
                guard let rect = self.rect(for: action) else { return }
                self.beginHold(action, rect: rect) { [weak self] in
                    guard let self else { return }
                    self.pressed = nil
                    switch action {
                    case .sleep: self.system.power(.sleep)
                    case .restart: self.system.power(.restart)
                    case .shutdown: self.system.power(.shutdown)
                    default: break
                    }
                    self.setPage(.dashboard)
                }
            default: break
            }
        case .move:
            if self.pressed == .volume { self.changeVolume(at: point); self.drawInteraction(at: point) }
            else if hypot(point.x - self.downPoint.x, point.y - self.downPoint.y) > 44 || self.action(at: point) != self.pressed {
                self.pressed = nil; self.cancelHold()
                self.queue.async { self.renderer.pressedRect = nil }
            }
        case .up:
            self.cancelHold()
            let action = self.pressed
            if let action, self.action(at: point) == action {
                switch action {
                case .mute: self.system.toggleMuteAudirvana()
                case .quieter: self.system.stepVolume(-0.0625)
                case .louder: self.system.stepVolume(0.0625)
                case .previous: self.system.media(5)
                case .play: self.system.media(2)
                case .next: self.system.media(4)
                case .hardware, .card: self.setPage(.hardware)
                case .power: self.setPage(.power)
                case .back: self.setPage(.dashboard)
                default: break
                }
            } else if self.page == .hardware, action == .back {
                self.setPage(.dashboard)
            }
            self.touchCount += 1
            let diagnostic: [String: Any] = ["timestamp": Date().timeIntervalSince1970, "x": point.x, "y": point.y,
                "taps": self.touchCount, "action": action.map { String(describing: $0) } ?? "none",
                "page": String(describing: self.page), "volume": self.system.snapshot().volume ?? -1]
            if let bytes = try? JSONSerialization.data(withJSONObject: diagnostic) {
                try? bytes.write(to: self.dataDirectory.appendingPathComponent("touch.json"), options: .atomic)
            }
            self.pressed = nil
            self.drawInteraction(at: point, force: true)
        case .cancel:
            self.cancelHold(); self.pressed = nil
            self.queue.async { self.renderer.pressedRect = nil; self.renderer.holdRect = nil }
        }
    }

    private func drawInteraction(at point: CGPoint, force: Bool = false) {
        guard force || Date().timeIntervalSince(self.lastInteractionDraw) > 0.2 else { return }
        self.lastInteractionDraw = Date()
        let selected = self.pressed.flatMap { self.rect(for: $0) }
        self.queue.async { self.renderer.pressedRect = selected; self.update() }
    }
    private func changeVolume(at point: CGPoint) {
        self.system.setAbsoluteVolume(Double((point.x - PanelLayout.slider.minX) / PanelLayout.slider.width))
    }

    @objc private func toggleStartup() {
        do { try self.startup.setEnabled(self.loginCheckbox?.state == .on) }
        catch {
            self.loginCheckbox?.state = self.startup.enabled ? .on : .off
            let alert = NSAlert(); alert.messageText = "无法更新登录启动设置"; alert.informativeText = error.localizedDescription
            if let window = self.window { alert.beginSheetModal(for: window) }
        }
    }
    @objc private func rotate() {
        self.preferences.set([0, 90, 180, 270][self.rotations?.indexOfSelectedItem ?? 1], forKey: "rotation")
    }
    private func applyTheme(_ theme: PanelTheme) {
        self.preferences.set(theme.rawValue, forKey: "theme")
        self.themePicker?.selectItem(at: PanelTheme.allCases.firstIndex(of: theme) ?? 0)
        self.queue.async { self.renderer.theme = theme; self.installTimer(); self.update() }
    }
    @objc private func changeTheme() {
        let index = self.themePicker?.indexOfSelectedItem ?? 0
        let themes = PanelTheme.allCases
        self.applyTheme(index >= 0 && index < themes.count ? themes[index] : .tech)
    }
    @objc private func useTechTheme() { self.applyTheme(.tech) }
    @objc private func useSketchTheme() { self.applyTheme(.sketch) }
    @objc private func useNebulaTheme() { self.applyTheme(.nebula) }
    @objc private func useRogTheme() { self.applyTheme(.rog) }
    @objc private func usePulseTheme() { self.applyTheme(.pulse) }
    @objc private func useSilverTheme() { self.applyTheme(.silver) }
    @objc private func useEyeTheme() { self.applyTheme(.eye) }
    @objc private func showWindow() { self.window?.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) }
    @objc private func showDashboard() { self.setPage(.dashboard) }
    @objc private func showHardware() { self.setPage(.hardware) }
    @objc private func connectAudirvana() {
        guard self.system.isAudirvanaRunning else {
            let alert = NSAlert()
            alert.messageText = "Audirvana Studio 未运行"
            alert.informativeText = "请先手动打开 Audirvana Studio，副屏会在它启动后自动载入播放信息，不会主动拉起播放器。"
            alert.addButton(withTitle: "知道了")
            alert.runModal()
            return
        }
        self.system.connectAudirvana()
    }
    @objc private func quit() { NSApp.terminate(nil) }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool { self.showWindow(); return true }
    func menuNeedsUpdate(_ menu: NSMenu) {
        let current = PanelTheme(rawValue: self.preferences.string(forKey: "theme") ?? "") ?? .tech
        for item in menu.items {
            if item.action == #selector(self.useTechTheme) { item.state = current == .tech ? .on : .off }
            if item.action == #selector(self.useSketchTheme) { item.state = current == .sketch ? .on : .off }
            if item.action == #selector(self.useNebulaTheme) { item.state = current == .nebula ? .on : .off }
            if item.action == #selector(self.useRogTheme) { item.state = current == .rog ? .on : .off }
            if item.action == #selector(self.usePulseTheme) { item.state = current == .pulse ? .on : .off }
            if item.action == #selector(self.useSilverTheme) { item.state = current == .silver ? .on : .off }
            if item.action == #selector(self.useEyeTheme) { item.state = current == .eye ? .on : .off }
            if item.action == #selector(self.useAutoAppearance) { item.state = self.appearanceMode == .auto ? .on : .off }
            if item.action == #selector(self.useLightAppearance) { item.state = self.appearanceMode == .light ? .on : .off }
            if item.action == #selector(self.useDarkAppearance) { item.state = self.appearanceMode == .dark ? .on : .off }
        }
    }
    func applicationWillTerminate(_ notification: Notification) {
        self.lockTimer?.invalidate(); self.holdTimer?.invalidate(); self.timer?.cancel(); self.touch.onTouch = nil
        self.touch.stop()
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        self.system.stop()
        self.queue.sync { self.panel?.turnOff(); self.panel = nil }
    }
}
