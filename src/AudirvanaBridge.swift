import AppKit
import ImageIO

// Direct Audirvana Studio bridge.
//
// Read path: Audirvana's own AppleScript dictionary (title / artist / album /
// duration / position / player state). No kernel extension, no OpenCore change.
// When Automation access is unavailable at login we fall back to the file that
// Audirvana has open (lsof + ffprobe) and its own library database for cover art.
// A failed first authorization attempt is retried periodically so the direct
// feed recovers automatically once Audirvana is ready or the user approves TCC.
//
// IMPORTANT: Sending an AppleEvent to a stopped app makes macOS launch it.
// Every AppleScript path here is gated on `isActive`, so VK03 never starts
// Audirvana Studio itself — playback info is loaded only after the user opens it.
final class AudirvanaBridge {
    var onUpdate: (([String: Any]) -> Void)?
    var onStatus: ((String) -> Void)?
    var onClear: (() -> Void)?

    private let queue = DispatchQueue(label: "local.codex.VK03Panel.audirvana", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var started = false
    private var authorized = false
    private var wasActive = false
    private var launchObserver: NSObjectProtocol?
    private var terminateObserver: NSObjectProtocol?
    private var lastAuthorizationRetry = Date.distantPast
    private var lastFile = ""
    private var lastCover: Data?
    private var lastCoverBase64: String?
    private var cachedCoverKey = ""
    private var cachedCover: Data?
    private var coverIssue = "none"
    private let bundleID = "com.audirvana.Audirvana-Studio"
    private let appName = "Audirvana Studio"
    private let audioExtensions: Set<String> = [
        "flac", "wav", "mp3", "m4a", "aiff", "aif", "dsf", "dff", "ape",
        "ogg", "opus", "alac", "wv", "mpc", "aac", "wma", "m4b",
    ]

    var isActive: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: self.bundleID).isEmpty
    }

    func start() {
        guard !self.started else { return }
        self.started = true
        self.wasActive = self.isActive
        self.installAppObservers()
        let source = DispatchSource.makeTimerSource(queue: self.queue)
        source.schedule(deadline: .now() + 0.8, repeating: 1.5, leeway: .milliseconds(150))
        source.setEventHandler { [weak self] in self?.tick() }
        self.timer = source
        source.resume()
    }

    func stop() {
        self.timer?.cancel()
        self.timer = nil
        self.removeAppObservers()
        self.started = false
    }

    func restart() {
        self.stop()
        self.start()
    }

    // Watch for the user opening / closing Audirvana Studio. Authorization is
    // only requested after the app is actually running, never before.
    private func installAppObservers() {
        guard self.launchObserver == nil else { return }
        let center = NSWorkspace.shared.notificationCenter
        self.launchObserver = center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil, queue: .main) { [weak self] note in
            guard let self, let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier == self.bundleID else { return }
            self.wasActive = true
            self.authorized = false
            self.lastAuthorizationRetry = Date.distantPast
            self.requestAuthorization()
        }
        self.terminateObserver = center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil, queue: .main) { [weak self] note in
            guard let self, let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier == self.bundleID else { return }
            self.wasActive = false
            self.authorized = false
            self.onStatus?("not-running")
            self.onClear?()
        }
    }

    private func removeAppObservers() {
        let center = NSWorkspace.shared.notificationCenter
        if let launchObserver { center.removeObserver(launchObserver) }
        if let terminateObserver { center.removeObserver(terminateObserver) }
        self.launchObserver = nil
        self.terminateObserver = nil
    }

    // Trigger the macOS Automation prompt once. Called shortly after launch and
    // from the "连接 Audirvana Studio…" menu item. Runs on the main thread so
    // the permission dialog is reliably presented. Never sends an AppleEvent
    // while Audirvana is stopped, because that would silently launch it.
    func requestAuthorization(completion: ((Bool) -> Void)? = nil) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            guard self.isActive else {
                self.authorized = false
                self.wasActive = false
                self.onStatus?("not-running")
                self.onClear?()
                completion?(false)
                return
            }
            let granted = self.readFromAppleScript() != nil
            self.authorized = granted
            self.onStatus?(granted ? "authorized" : "authorization-required")
            completion?(granted)
        }
    }

    // MARK: - Polling

    private func tick() {
        guard self.isActive else {
            // Stay silent: let the Now Playing bridge serve other players.
            if self.wasActive {
                self.wasActive = false
                self.authorized = false
                self.onClear?()
            }
            self.onStatus?("not-running")
            return
        }
        self.wasActive = true
        // At login the panel often starts before Audirvana has finished loading
        // its library, so the first AppleScript read can fail. Retry at a low
        // frequency instead of staying on the file fallback forever.
        if !self.authorized, Date().timeIntervalSince(self.lastAuthorizationRetry) > 4 {
            self.lastAuthorizationRetry = Date()
            if self.readFromAppleScript() != nil {
                self.authorized = true
                self.onStatus?("authorized")
            }
        }
        if self.authorized {
            if var payload = self.readFromAppleScript() {
                if payload["artworkData"] == nil, let cover = self.cover(for: payload) {
                    payload["artworkData"] = self.cachedBase64(cover)
                }
                self.onStatus?(payload["artworkData"] != nil ? "authorized+cover" : "authorized-no-cover[\(self.coverIssue)]")
                self.onUpdate?(payload)
                return
            }
            self.authorized = false
            self.onStatus?("authorization-required")
        }
        if let payload = self.fallbackPayload() {
            self.onStatus?("file-fallback")
            self.onUpdate?(payload)
        }
    }

    // MARK: - AppleScript dictionary

    private func readFromAppleScript() -> [String: Any]? {
        guard self.isActive else { return nil }
        let source = """
        with timeout of 3 seconds
        tell application "Audirvana Studio"
            try
                if player state is Playing then
                    set isPlaying to true
                else
                    set isPlaying to false
                end if
            on error
                set isPlaying to false
            end try
            try
                set trackTitle to playing track title
            on error
                set trackTitle to ""
            end try
            try
                set trackArtist to playing track artist
            on error
                set trackArtist to ""
            end try
            try
                set trackAlbum to playing track album
            on error
                set trackAlbum to ""
            end try
            try
                set trackDuration to playing track duration
            on error
                set trackDuration to 0
            end try
            try
                set trackPosition to player position
            on error
                set trackPosition to 0
            end try
            try
                set trackURL to playing track url
            on error
                set trackURL to ""
            end try
            return {isPlaying, trackTitle, trackArtist, trackAlbum, trackDuration, trackPosition, trackURL}
        end tell
        end timeout
        """
        var error: NSDictionary?
        guard let script = NSAppleScript(source: source) else { return nil }
        let result = script.executeAndReturnError(&error)
        guard error == nil, result.numberOfItems >= 7 else { return nil }
        func text(_ index: Int) -> String { result.atIndex(index)?.stringValue ?? "" }
        let playing = result.atIndex(1)?.booleanValue ?? false
        let title = text(2)
        var artist = text(3)
        var album = text(4)
        let duration = max(0, result.atIndex(5)?.doubleValue ?? 0)
        let position = max(0, result.atIndex(6)?.doubleValue ?? 0)
        let url = text(7)
        guard !title.isEmpty || !album.isEmpty else { return nil }
        // Whole-disc FLAC+CUE releases often carry only an ALBUM tag such as
        // "群星 - 绝对发烧 14". Split it into a readable artist / album pair.
        if artist.isEmpty { (artist, album) = Self.splitArtistAlbum(title: title, album: album, fallback: title) }
        var payload: [String: Any] = [
            "playing": playing,
            "title": title,
            "artist": artist,
            "album": album,
            "durationMicros": duration * 1_000_000,
            "elapsedTimeMicros": position * 1_000_000,
            "timestampEpochMicros": Date().timeIntervalSince1970 * 1_000_000,
            "source": self.appName,
        ]
        if !url.isEmpty { payload["trackURL"] = url }
        return payload
    }

    private static func splitArtistAlbum(title: String, album: String, fallback: String) -> (String, String) {
        let raw = album.isEmpty ? fallback : album
        let parts = raw.components(separatedBy: " - ")
        guard parts.count >= 2 else { return ("", album) }
        let artist = parts[0].trimmingCharacters(in: .whitespaces)
        let name = parts.dropFirst().joined(separator: " - ").trimmingCharacters(in: .whitespaces)
        return (artist, name)
    }

    private func runCommand(_ verb: String) -> Bool {
        guard self.isActive else { return false }
        let source = """
        with timeout of 2 seconds
        tell application "Audirvana Studio" to \(verb)
        end timeout
        """
        var error: NSDictionary?
        guard let script = NSAppleScript(source: source) else { return false }
        _ = script.executeAndReturnError(&error)
        return error == nil
    }

    // MARK: - Transport control

    func send(_ command: Int32) {
        let verbs: [Int32: String] = [2: "playpause", 4: "next track", 5: "previous track"]
        guard let verb = verbs[command] else { return }
        self.queue.async { [weak self] in
            guard let self else { return }
            if self.authorized {
                if self.runCommand(verb) { return }
                // A rejected direct call must not add a 2 s delay to every tap.
                // Drop to media keys immediately; polling will restore the
                // direct feed when Automation access comes back.
                self.authorized = false
            }
            // Media keys are granted to every app and Audirvana listens to them.
            if VKSendMediaKey(command) { return }
            // Last resort for other players (Apple Music, Spotify, ...).
            _ = VKSendMediaCommand(command)
        }
    }

    // MARK: - File-based fallback (no Automation permission required)

    private func fallbackPayload() -> [String: Any]? {
        guard let file = self.currentAudioFile() else { return nil }
        let tags = self.probeTags(file)
        let baseName = file.deletingPathExtension().lastPathComponent
        let title = tags["TITLE"] ?? baseName
        var artist = tags["ARTIST"] ?? ""
        var album = tags["ALBUM"] ?? ""
        if artist.isEmpty { (artist, album) = Self.splitArtistAlbum(title: title, album: album, fallback: baseName) }
        let duration = Double(tags["DURATION"] ?? "") ?? 0
        var payload: [String: Any] = [
            "playing": true,
            "title": title,
            "artist": artist.isEmpty ? "本地曲库" : artist,
            "album": album,
            "durationMicros": duration * 1_000_000,
            "elapsedTimeMicros": 0,
            "timestampEpochMicros": Date().timeIntervalSince1970 * 1_000_000,
            "source": "Audirvana · 本地",
        ]
        var cover = self.coverNextTo(file)
        if cover == nil {
            cover = self.coverFromDatabase(directory: file.deletingLastPathComponent().lastPathComponent, album: album)
        }
        if let cover { payload["artworkData"] = self.cachedBase64(cover) }
        return payload
    }

    private func currentAudioFile() -> URL? {
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: self.bundleID)
            .first?.processIdentifier else { return nil }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        task.arguments = ["-p", String(pid), "-Fn"]
        // LaunchAgents have no UTF-8 locale. Without this, lsof escapes every
        // non-ASCII byte as a literal "\xe7\xbe\xa4" string, which is what the
        // panel used to render as gibberish after a reboot.
        var environment = ProcessInfo.processInfo.environment
        environment["LANG"] = "en_US.UTF-8"
        environment["LC_ALL"] = "en_US.UTF-8"
        task.environment = environment
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        try? task.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        for line in text.split(separator: "\n") where line.hasPrefix("n") {
            let path = Self.decodeLsofPath(String(line.dropFirst()))
            let url = URL(fileURLWithPath: path)
            if self.audioExtensions.contains(url.pathExtension.lowercased()) { return url }
        }
        return nil
    }

    /// Turn lsof's `\xNN` byte escapes back into a proper UTF-8 path.
    static func decodeLsofPath(_ raw: String) -> String {
        guard raw.contains("\\x") else { return raw }
        var bytes = [UInt8]()
        var index = raw.startIndex
        while index < raw.endIndex {
            let rest = raw[index...]
            if rest.hasPrefix("\\x"), rest.count >= 4 {
                let start = rest.index(rest.startIndex, offsetBy: 2)
                let end = rest.index(rest.startIndex, offsetBy: 3)
                if let byte = UInt8(String(rest[start...end]), radix: 16) {
                    bytes.append(byte)
                    index = raw.index(index, offsetBy: 4)
                    continue
                }
            }
            if rest.hasPrefix("\\\\") {
                bytes.append(0x5C)
                index = raw.index(index, offsetBy: 2)
                continue
            }
            bytes.append(contentsOf: String(rest.first!).utf8)
            index = raw.index(after: index)
        }
        return String(bytes: bytes, encoding: .utf8) ?? raw
    }

    // MARK: - Cover art
    //
    // Audirvana's AppleScript dictionary has no artwork property. Its own
    // library database stores the front cover as a JPEG BLOB, which is the most
    // reliable source: it lives in the user's Application Support folder (no
    // removable-volume permission needed) and follows every album change.
    private func cover(for payload: [String: Any]) -> Data? {
        let album = payload["album"] as? String ?? ""
        let file = self.fileURL(for: payload)
        let directory = file?.deletingLastPathComponent().lastPathComponent ?? ""
        let key = directory + "|" + album
        if key == self.cachedCoverKey { return self.cachedCover }
        self.cachedCoverKey = key
        self.coverIssue = "none"
        if let file, let local = self.coverNextTo(file) {
            self.cachedCover = local
            self.coverIssue = "local"
            return local
        }
        if let database = self.coverFromDatabase(directory: directory, album: album) {
            self.cachedCover = database
            return database
        }
        self.cachedCover = nil
        return nil
    }

    private func fileURL(for payload: [String: Any]) -> URL? {
        if let raw = payload["trackURL"] as? String, !raw.isEmpty {
            var cleaned = raw
            if let hash = cleaned.firstIndex(of: "#") { cleaned = String(cleaned[..<hash]) }
            if let parsed = URL(string: cleaned), parsed.isFileURL { return parsed.standardizedFileURL }
            if cleaned.hasPrefix("/") { return URL(fileURLWithPath: cleaned).standardizedFileURL }
        }
        return self.currentAudioFile()
    }

    private func coverFromDatabase(directory: String, album: String) -> Data? {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let database = support.appendingPathComponent("Audirvana/AudirvanaDatabase.sqlite").path
        guard FileManager.default.fileExists(atPath: database) else { self.coverIssue = "no-database"; return nil }
        let dirNeedle = directory.replacingOccurrences(of: "'", with: "''")
        let albumNeedle = album.replacingOccurrences(of: "'", with: "''")
        var conditions: [String] = []
        if !dirNeedle.isEmpty { conditions.append("a.parent_folder LIKE '%\(dirNeedle)%'") }
        if !albumNeedle.isEmpty { conditions.append("a.title LIKE '%\(albumNeedle)%'") }
        guard !conditions.isEmpty else { self.coverIssue = "no-key"; return nil }
        let order = dirNeedle.isEmpty ? "a.album_id"
            : "CASE WHEN a.parent_folder LIKE '%\(dirNeedle)%' THEN 0 ELSE 1 END"
        let sql = "SELECT hex(i.data) FROM ALBUMS a JOIN IMAGES i ON a.frontcover_image_id = i.image_id " +
            "WHERE (\(conditions.joined(separator: " OR "))) ORDER BY \(order) LIMIT 1;"
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
        task.arguments = ["file:\(database)?immutable=1", sql]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { self.coverIssue = "sqlite-failed"; return nil }
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        guard let hex = String(data: output, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !hex.isEmpty else {
            self.coverIssue = "database-empty"; return nil
        }
        guard let data = Self.dataFromHex(hex), data.count > 1024 else {
            self.coverIssue = "database-invalid"; return nil
        }
        self.coverIssue = "database(\(data.count))"
        return data
    }

    private static func dataFromHex(_ string: String) -> Data? {
        func nibble(_ byte: UInt8) -> Int {
            switch byte {
            case 48...57: return Int(byte - 48)
            case 65...70: return Int(byte - 55)
            case 97...102: return Int(byte - 87)
            default: return -1
            }
        }
        var result = Data()
        result.reserveCapacity(string.utf8.count / 2)
        var high: Int?
        for byte in string.utf8 {
            let value = nibble(byte)
            if value < 0 { continue }
            if let previous = high { result.append(UInt8(previous << 4 | value)); high = nil }
            else { high = value }
        }
        return high == nil ? result : nil
    }

    private func cachedBase64(_ data: Data) -> String {
        if data == self.lastCover, let cached = self.lastCoverBase64 { return cached }
        let encoded = data.base64EncodedString()
        self.lastCover = data
        self.lastCoverBase64 = encoded
        return encoded
    }

    private func coverNextTo(_ file: URL) -> Data? {
        if file.path == self.lastFile, let cached = self.lastCover { return cached }
        let directory = file.deletingLastPathComponent()
        do {
            let files = try FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            let images = files.filter { ["jpg", "jpeg", "png", "webp", "tiff"].contains($0.pathExtension.lowercased()) }
            let preferred = images.first {
                let name = $0.lastPathComponent.lowercased()
                return name.contains("cover") || name.contains("front") || name.contains("folder") || name.contains("封面")
            } ?? images.first
            guard let image = preferred else { self.coverIssue = "local-no-image(\(files.count))"; return nil }
            let data = try Data(contentsOf: image)
            guard data.count < 8_000_000 else { self.coverIssue = "local-too-large"; return nil }
            self.lastFile = file.path
            self.lastCover = data
            return data
        } catch {
            self.coverIssue = "local-error"
            return nil
        }
    }

    private func probeTags(_ file: URL) -> [String: String] {
        let candidates = ["/usr/local/bin/ffprobe", "/opt/homebrew/bin/ffprobe", "/usr/bin/ffprobe"]
        guard let binary = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else { return [:] }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: binary)
        task.arguments = ["-v", "quiet", "-print_format", "json", "-show_format", file.path]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        try? task.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let format = object["format"] as? [String: Any] else { return [:] }
        var result: [String: String] = [:]
        if let tags = format["tags"] as? [String: String] {
            for key in ["TITLE", "ARTIST", "ALBUM"] {
                if let value = tags[key], !value.isEmpty { result[key] = value }
            }
        }
        if let duration = format["duration"] as? String { result["DURATION"] = duration }
        else if let duration = format["duration"] as? NSNumber { result["DURATION"] = duration.stringValue }
        return result
    }
}
