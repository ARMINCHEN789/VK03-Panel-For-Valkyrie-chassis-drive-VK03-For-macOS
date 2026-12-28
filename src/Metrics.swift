import Foundation

struct Metrics: Codable {
    var date = Date()
    var temperature: Double?
    var frequency: Double?
    var cpu: Double?
    var gpu: Double?
    var memoryUsed: Double?
    var memoryTotal: Double?
    var source = "Stats"
    var cpuModel = ""
    var physicalCores: Int?
    var logicalCores: Int?
    var memoryModules = ""
    var memorySpeed = ""
    var gpuModel = ""

    // 1.3.0 — extended hardware page fields (all optional; the base feed stays compatible).
    var cpuBrand = ""
    var nominalGHz: Double?
    var gpuTemperature: Double?
    var gpuCoreClock: Double?
    var gpuMemoryClock: Double?
    var gpuPower: Double?
    var gpuFan: Double?
    var gpuVramUsed: Double?
    var gpuVramTotal: Double?
    var gpuDeviceID = ""
    var gpuMetal = ""
    var osVersion = ""
    var osBuild = ""
    var machineModel = ""
    var bootloader = ""

    // Hand-drawn theme: live network + optional SMC sensors (all optional).
    var networkDown: Double?      // bytes/sec
    var networkUp: Double?        // bytes/sec
    var cpuVoltage: Double?
    var gpuVoltage: Double?
    var mainboardTemp: Double?
    var memoryTemp: Double?
    var vrmTemp: Double?

    var hasStats: Bool { self.frequency != nil && self.cpu != nil }
}

// The panel never samples hardware. Every numeric metric is exported by the local
// exporter (or the companion Stats patch) from user-space readers.
final class MetricsReader {
    private let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Stats/VK03Panel", isDirectory: true)

    private func channel(_ name: String) -> [String: Double]? {
        guard let bytes = try? Data(contentsOf: self.directory.appendingPathComponent(name + ".json")),
              let object = try? JSONSerialization.jsonObject(with: bytes) as? [String: Double],
              let timestamp = object["timestamp"],
              (0...30).contains(Date().timeIntervalSince1970 - timestamp),
              object.values.allSatisfy({ $0.isFinite }) else { return nil }
        return object
    }

    private func object(_ name: String) -> [String: Any]? {
        guard let bytes = try? Data(contentsOf: self.directory.appendingPathComponent(name + ".json")),
              let value = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any] else { return nil }
        return value
    }

    func read() -> Metrics {
        var result = Metrics()
        result.temperature = self.channel("cpu-temperature")?["celsius"]
        result.frequency = self.channel("cpu-frequency")?["ghz"]
        result.cpu = self.channel("cpu-load")?["usage"]
        result.gpu = self.channel("gpu")?["usage"]
        if let gpu = self.object("gpu-info") { result.gpuModel = gpu["model"] as? String ?? "" }
        if let memory = self.channel("memory") {
            result.memoryUsed = memory["used"].map { $0 / 1_073_741_824 }
            result.memoryTotal = memory["total"].map { $0 / 1_073_741_824 }
        }
        if let detail = self.channel("gpu-detail") {
            result.gpuTemperature = detail["temperature"]
            result.gpuCoreClock = detail["coreClock"]
            result.gpuMemoryClock = detail["memoryClock"]
            result.gpuPower = detail["power"]
            result.gpuFan = detail["fan"]
            result.gpuVramUsed = detail["vramUsed"].map { $0 / 1_073_741_824 }
            result.gpuVramTotal = detail["vramTotal"].map { $0 / 1_073_741_824 }
        }
        if let network = self.channel("network") {
            result.networkDown = network["down"]
            result.networkUp = network["up"]
        }
        if let extra = self.channel("sensors-extra") {
            result.cpuVoltage = extra["cpuVoltage"]
            result.gpuVoltage = extra["gpuVoltage"]
            result.mainboardTemp = extra["mainboardTemp"]
            result.memoryTemp = extra["memoryTemp"]
            result.vrmTemp = extra["vrmTemp"]
        }
        if let hardware = self.object("hardware") {
            if let cpu = hardware["cpu"] as? [String: Any] {
                result.cpuModel = (cpu["name"] as? String ?? "")
                    .replacingOccurrences(of: "AMD ", with: "")
                    .replacingOccurrences(of: " 8-Core Processor", with: "")
                result.cpuBrand = cpu["brand"] as? String ?? result.cpuModel
                result.physicalCores = cpu["physicalCores"] as? Int
                result.logicalCores = cpu["logicalCores"] as? Int
                result.nominalGHz = cpu["nominalGHz"] as? Double
            }
            if let dimms = (hardware["ram"] as? [String: Any])?["dimms"] as? [[String: Any]], !dimms.isEmpty {
                let sizes = dimms.compactMap { $0["size"] as? String }
                if Set(sizes).count == 1, let size = sizes.first { result.memoryModules = "\(sizes.count) × \(size)" }
                else { result.memoryModules = sizes.joined(separator: " + ") }
                result.memorySpeed = (dimms.first?["speed"] as? String ?? "").replacingOccurrences(of: "MHz", with: "MT/s")
            }
            if let gpu = hardware["gpu"] as? [String: Any] {
                if result.gpuModel.isEmpty { result.gpuModel = gpu["model"] as? String ?? "" }
                result.gpuDeviceID = gpu["deviceID"] as? String ?? ""
                result.gpuMetal = gpu["metal"] as? String ?? ""
                if result.gpuVramTotal == nil, let vram = gpu["vram"] as? String {
                    result.gpuVramTotal = Double(vram.components(separatedBy: " ").first ?? "")
                    if result.gpuVramTotal == 0 { result.gpuVramTotal = nil }
                }
            }
            if let system = hardware["system"] as? [String: Any] {
                result.osVersion = system["os"] as? String ?? ""
                result.osBuild = system["build"] as? String ?? ""
                result.machineModel = system["model"] as? String ?? ""
                result.bootloader = system["bootloader"] as? String ?? ""
            }
        }
        return result
    }
}
