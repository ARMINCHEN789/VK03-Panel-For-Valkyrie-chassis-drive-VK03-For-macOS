import AppKit

private func requestedPage() -> PanelPage {
    if let index = CommandLine.arguments.firstIndex(of: "--page"),
       CommandLine.arguments.count > index + 1 {
        switch CommandLine.arguments[index + 1] {
        case "hardware": return .hardware
        case "power": return .power
        default: return .dashboard
        }
    }
    return .dashboard
}

private func requestedTheme() -> PanelTheme {
    if CommandLine.arguments.contains("--eye") { return .eye }
    if CommandLine.arguments.contains("--silver") { return .silver }
    if CommandLine.arguments.contains("--pulse") { return .pulse }
    if CommandLine.arguments.contains("--rog") { return .rog }
    if CommandLine.arguments.contains("--nebula") { return .nebula }
    return CommandLine.arguments.contains("--sketch") ? .sketch : .tech
}

private func requestedAnimationTime() -> Date? {
    guard let index = CommandLine.arguments.firstIndex(of: "--time"),
          CommandLine.arguments.count > index + 1,
          let seconds = Double(CommandLine.arguments[index + 1]) else { return nil }
    return Date(timeIntervalSinceReferenceDate: seconds)
}

private func demoMetrics() -> Metrics {
    var metrics = Metrics()
    metrics.date = Date(timeIntervalSince1970: 1793352600)
    metrics.source = "DEMO"
    metrics.cpuModel = "8-Core Intel Core i7"
    metrics.cpuBrand = "Intel(R) Core(TM) i7-9700K CPU @ 3.60GHz"
    metrics.physicalCores = 8; metrics.logicalCores = 8
    metrics.temperature = 47; metrics.frequency = 4.2; metrics.cpu = 0.23
    metrics.gpu = 0.18; metrics.gpuModel = "Radeon RX 580"
    metrics.memoryUsed = 12.4; metrics.memoryTotal = 32
    metrics.memoryModules = "2 × 16 GB"; metrics.memorySpeed = "2666 MT/s"
    metrics.nominalGHz = 3.6
    metrics.gpuTemperature = 59; metrics.gpuCoreClock = 1265; metrics.gpuMemoryClock = 1980
    metrics.gpuPower = 71; metrics.gpuFan = 842
    metrics.gpuVramUsed = 2.8; metrics.gpuVramTotal = 8
    metrics.gpuDeviceID = "0x67df"; metrics.gpuMetal = "Metal 3"
    metrics.osVersion = "macOS 26"; metrics.osBuild = "25A001"
    metrics.machineModel = "iMacPro1,1"; metrics.bootloader = "OpenCore"
    return metrics
}

do {
    if let index = CommandLine.arguments.firstIndex(of: "--demo"), CommandLine.arguments.count > index + 1 {
        // Synthetic documentation preview: no hardware, account, or playback data is read.
        let renderer = PanelRenderer()
        renderer.darkMode = CommandLine.arguments.contains("--dark")
        renderer.theme = requestedTheme()
        renderer.animationTime = requestedAnimationTime()
        renderer.page = requestedPage()
        renderer.system.volume = 0.42; renderer.system.title = "渡口"
        renderer.system.artist = "蔡琴"; renderer.system.album = "绝对发烧 14"
        renderer.system.source = "Audirvana Studio"; renderer.system.playing = true
        renderer.system.duration = 236; renderer.system.elapsed = 87; renderer.system.canLock = true
        let (image, _) = renderer.render(demoMetrics(), rotation: 90)
        PanelRenderer.save(image, to: URL(fileURLWithPath: CommandLine.arguments[index + 1]))
        print("Saved synthetic demo preview")
    } else if let index = CommandLine.arguments.firstIndex(of: "--touch-replay"), CommandLine.arguments.count > index + 1 {
        let bytes = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[index + 1]))
        let input = try JSONSerialization.jsonObject(with: bytes) as! [String: Any]
        let touch = PanelTouch()
        touch.onTouch = { phase, point in print("\(phase) x=\(Int(point.y * 959)) y=\(Int((1 - point.x) * 359))") }
        for report in input["recent"] as! [[UInt8]] { touch.handle(report) }
    } else if let index = CommandLine.arguments.firstIndex(of: "--artwork-probe"), CommandLine.arguments.count > index + 3 {
        let cover = AlbumArtwork(), done = DispatchSemaphore(value: 0)
        cover.fetch(artist: CommandLine.arguments[index + 1], album: CommandLine.arguments[index + 2]) { bytes, link in
            if let bytes, let source = CGImageSourceCreateWithData(bytes as CFData, nil),
               let image = CGImageSourceCreateImageAtIndex(source, 0, nil) {
                PanelRenderer.save(image, to: URL(fileURLWithPath: CommandLine.arguments[index + 3])); print("Artwork loaded: \(bytes.count) bytes")
            } else { print("No exact album match") }
            done.signal()
        }
        if done.wait(timeout: .now() + 25) == .timedOut { throw PanelError("Artwork request timed out") }
    } else if let index = CommandLine.arguments.firstIndex(of: "--render"), CommandLine.arguments.count > index + 1 {
        let reader = MetricsReader()
        _ = reader.read(); Thread.sleep(forTimeInterval: 0.3)
        let metrics = reader.read()
        let rotation = CommandLine.arguments.contains("--landscape") ? 90 : 0
        let renderer = PanelRenderer()
        renderer.darkMode = CommandLine.arguments.contains("--dark")
        renderer.theme = requestedTheme()
        renderer.animationTime = requestedAnimationTime()
        renderer.page = requestedPage()
        let (image, _) = renderer.render(metrics, rotation: rotation)
        PanelRenderer.save(image, to: URL(fileURLWithPath: CommandLine.arguments[index + 1]))
        print(String(data: try JSONEncoder().encode(metrics), encoding: .utf8)!)
    } else if CommandLine.arguments.contains("--pattern") {
        let panel = try PanelTransport()
        print("Display connected: \(panel.model), \(panel.width)x\(panel.height), MS912C port \(panel.videoPort)")
        try panel.initialize(intermediate: CommandLine.arguments.contains("--intermediate"))
        var bgr = [UInt8](repeating: 0, count: panel.width * panel.height * 3)
        for y in 0..<panel.height {
            for x in 0..<panel.width {
                let i = (y * panel.width + x) * 3
                if x < 18 { bgr[i] = 254; bgr[i + 1] = 254; bgr[i + 2] = 254 }
                else if y < panel.height / 3 { bgr[i + 2] = 254 }
                else if y < 2 * panel.height / 3 { bgr[i + 1] = 254 }
                else { bgr[i] = 254 }
            }
        }
        for _ in 0..<10 { try panel.send(bgr); Thread.sleep(forTimeInterval: 0.7) }
        try panel.diagnostics()
        Thread.sleep(forTimeInterval: 3)
        print("Color test frame accepted by the display")
    } else {
        let app = NSApplication.shared
        let delegate = PanelApplication()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
} catch {
    fputs("\(error)\n", stderr)
    exit(1)
}
