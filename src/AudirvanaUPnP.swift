import AppKit
import Foundation

// Audirvana Studio exposes a local UPnP/DLNA MediaRenderer. Its
// RenderingControl service can read and set the master volume without any
// Automation, Accessibility or pairing permission. The listening port is
// assigned dynamically on each launch, so we discover it from lsof and probe
// each candidate with a lightweight SCPD request.
//
// This is the only volume path that works on this machine: the DAC has no
// hardware volume (`output volume: missing value`) and Audirvana uses its own
// software volume, so CoreAudio volume writes are silently ignored.
final class AudirvanaUPnP {
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "local.codex.VK03Panel.upnp", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var started = false
    private var baseURL: String?
    private var lastDiscovery = Date.distantPast
    private var cachedVolume: Int?
    private var cachedMute = false
    private let bundleID = "com.audirvana.Audirvana-Studio"

    private let renderingControl = "urn:schemas-upnp-org:service:RenderingControl:1"

    func start() {
        guard !self.started else { return }
        self.started = true
        let source = DispatchSource.makeTimerSource(queue: self.queue)
        source.schedule(deadline: .now() + 0.6, repeating: 2, leeway: .milliseconds(200))
        source.setEventHandler { [weak self] in self?.tick() }
        self.timer = source
        source.resume()
    }

    func stop() {
        self.timer?.cancel()
        self.timer = nil
        self.started = false
    }

    /// Force endpoint rediscovery, e.g. after wake or an Audirvana restart
    /// (its listening port is reassigned on every launch).
    func invalidate() {
        self.lock.lock()
        self.baseURL = nil
        self.lastDiscovery = Date.distantPast
        self.lock.unlock()
    }

    /// Volume as 0...1 for the renderer, or nil when Audirvana's UPnP service
    /// is not reachable (the caller falls back to CoreAudio in that case).
    var volumeFraction: Double? {
        self.lock.lock(); defer { self.lock.unlock() }
        guard let value = self.cachedVolume else { return nil }
        return Double(value) / 100
    }

    var isMuted: Bool {
        self.lock.lock(); defer { self.lock.unlock() }
        return self.cachedMute
    }

    var available: Bool {
        self.lock.lock(); defer { self.lock.unlock() }
        return self.baseURL != nil
    }

    // MARK: - Polling

    private func tick() {
        guard self.endpoint() != nil else { return }
        let volume = self.readInteger(action: "GetVolume", arguments: ["InstanceID": "0", "Channel": "Master"],
                                      element: "CurrentVolume")
        let mute = self.readInteger(action: "GetMute", arguments: ["InstanceID": "0", "Channel": "Master"],
                                    element: "CurrentMute")
        self.lock.lock()
        if let volume { self.cachedVolume = min(100, max(0, volume)) }
        else { self.cachedVolume = nil }
        if let mute { self.cachedMute = mute != 0 }
        self.lock.unlock()
        if volume == nil {
            self.lock.lock(); self.baseURL = nil; self.lock.unlock()
        }
    }

    private func endpoint() -> String? {
        self.lock.lock()
        let cached = self.baseURL
        let age = Date().timeIntervalSince(self.lastDiscovery)
        self.lock.unlock()
        if let cached, age < 45 { return cached }
        guard let found = self.discover() else {
            self.lock.lock(); self.baseURL = nil; self.lastDiscovery = Date(); self.lock.unlock()
            return nil
        }
        self.lock.lock(); self.baseURL = found; self.lastDiscovery = Date(); self.lock.unlock()
        return found
    }

    // MARK: - Discovery

    private func discover() -> String? {
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: self.bundleID)
            .first?.processIdentifier else { return nil }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        task.arguments = ["-nP", "-iTCP", "-sTCP:LISTEN", "-p", String(pid)]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        try? task.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard let text = String(data: data, encoding: .utf8) else { return nil }

        // e.g. "TCP 192.168.1.10:49152 (LISTEN)" or "TCP *:49395 (LISTEN)"
        let pattern = "TCP\\s+(\\[[^\\]]+\\]|[^:\\s]+):(\\d+)\\s+\\(LISTEN\\)"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        var candidates: [String] = []
        for line in text.split(separator: "\n") {
            let raw = String(line)
            guard let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
                  let hostRange = Range(match.range(at: 1), in: raw),
                  let portRange = Range(match.range(at: 2), in: raw) else { continue }
            var host = String(raw[hostRange])
            let port = String(raw[portRange])
            if host == "*" { host = "127.0.0.1" }
            if host.hasPrefix("[") { continue } // IPv6 scope ids are unreliable in URLs
            let hostPart = host.contains(":") ? "[\(host)]" : host
            candidates.append("http://\(hostPart):\(port)")
            if host != "127.0.0.1" { candidates.append("http://127.0.0.1:\(port)") }
        }
        var seen = Set<String>()
        for base in candidates where seen.insert(base).inserted {
            guard let url = URL(string: base + "/upnp/RenderingControl.xml") else { continue }
            var request = URLRequest(url: url, timeoutInterval: 0.7)
            request.httpMethod = "GET"
            if let (status, body) = self.perform(request),
               status == 200, body.contains("<scpd") || body.contains("GetVolume") {
                return base
            }
        }
        return nil
    }

    // MARK: - Control

    /// Set an absolute volume (0...100). Returns false when the service is down.
    @discardableResult
    func setVolume(_ value: Int) -> Bool {
        let target = min(100, max(0, value))
        guard self.soap(action: "SetVolume",
                        arguments: ["InstanceID": "0", "Channel": "Master", "DesiredVolume": String(target)]) else {
            self.lock.lock(); self.baseURL = nil; self.lock.unlock()
            return false
        }
        self.lock.lock(); self.cachedVolume = target; self.cachedMute = false; self.lock.unlock()
        return true
    }

    /// Step the volume by a signed number of percentage points.
    @discardableResult
    func stepVolume(_ delta: Int) -> Bool {
        let current = self.currentVolume ?? 100
        return self.setVolume(current + delta)
    }

    @discardableResult
    func setMuted(_ flag: Bool) -> Bool {
        guard self.soap(action: "SetMute",
                        arguments: ["InstanceID": "0", "Channel": "Master", "DesiredMute": flag ? "1" : "0"]) else {
            self.lock.lock(); self.baseURL = nil; self.lock.unlock()
            return false
        }
        self.lock.lock(); self.cachedMute = flag; self.lock.unlock()
        return true
    }

    private var currentVolume: Int? {
        if let value = self.volumeFraction { return Int((value * 100).rounded()) }
        return self.readInteger(action: "GetVolume", arguments: ["InstanceID": "0", "Channel": "Master"],
                                element: "CurrentVolume")
    }

    private func readInteger(action: String, arguments: [String: String], element: String) -> Int? {
        guard let body = self.soapBody(action: action, arguments: arguments) else { return nil }
        guard let regex = try? NSRegularExpression(pattern: "<\(element)>\\s*(-?\\d+)\\s*</\(element)>") else { return nil }
        let range = NSRange(body.startIndex..., in: body)
        guard let match = regex.firstMatch(in: body, range: range),
              let valueRange = Range(match.range(at: 1), in: body) else { return nil }
        return Int(body[valueRange])
    }

    private func soap(action: String, arguments: [String: String]) -> Bool {
        guard let body = self.soapBody(action: action, arguments: arguments) else { return false }
        return !body.contains("<s:Fault") && body.contains("<u:\(action)Response")
    }

    private func soapBody(action: String, arguments: [String: String]) -> String? {
        guard let base = self.endpoint(), let url = URL(string: base + "/upnp/control/RenderingControl") else { return nil }
        let inner = arguments.map { "<\($0.key)>\($0.value)</\($0.key)>" }.joined()
        let xml = "<?xml version=\"1.0\" encoding=\"utf-8\"?>" +
            "<s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" " +
            "s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\"><s:Body>" +
            "<u:\(action) xmlns:u=\"\(self.renderingControl)\">\(inner)</u:\(action)>" +
            "</s:Body></s:Envelope>"
        var request = URLRequest(url: url, timeoutInterval: 0.8)
        request.httpMethod = "POST"
        request.setValue("text/xml; charset=\"utf-8\"", forHTTPHeaderField: "Content-Type")
        request.setValue("\"\(self.renderingControl)#\(action)\"", forHTTPHeaderField: "SOAPACTION")
        request.httpBody = xml.data(using: .utf8)
        guard let (status, body) = self.perform(request), status == 200 else { return nil }
        return body
    }

    private func perform(_ request: URLRequest) -> (Int, String)? {
        let semaphore = DispatchSemaphore(value: 0)
        var result: (Int, String)?
        URLSession.shared.dataTask(with: request) { data, response, _ in
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            let body = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            result = (status, body)
            semaphore.signal()
        }.resume()
        if semaphore.wait(timeout: .now() + 1.2) == .timedOut { return nil }
        return result
    }
}
