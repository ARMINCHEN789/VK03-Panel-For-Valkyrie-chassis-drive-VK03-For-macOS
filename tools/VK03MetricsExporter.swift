#!/usr/bin/env swift
// VK03MetricsExporter — local metrics feed for VK03 Panel (macOS 26, user space only).
//
// Writes the JSON contract documented in docs/METRICS.md to:
//   ~/Library/Application Support/Stats/VK03Panel/
//
// All numbers come from the same user-space sources Stats itself uses:
//   host_statistics / host_statistics64 / sysctl / AppleSMC / IOAccelerator.
// No kernel extension, no root privileges, no EFI or OpenCore changes.
//
// Build:  xcrun swiftc -O -swift-version 5 -framework IOKit \
//           tools/VK03MetricsExporter.swift -o VK03MetricsExporter
// Modes:  --probe   print what can be read, do not write files
//         --once    write one snapshot and exit
//         (none)    run forever at 1.5 s cadence (LaunchAgent)

import Foundation
import Darwin
import IOKit

// MARK: - Output helpers

let outputDirectory = FileManager.default
    .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("Stats/VK03Panel", isDirectory: true)

func writeJSON(_ name: String, _ object: [String: Any]) {
    guard let data = try? JSONSerialization.data(withJSONObject: object, options: []) else { return }
    try? FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
    try? data.write(to: outputDirectory.appendingPathComponent(name + ".json"), options: .atomic)
}

func writeSample(_ name: String, _ key: String, _ value: Double?) {
    guard let value, value.isFinite else { return }
    writeJSON(name, ["timestamp": Date().timeIntervalSince1970, key: value])
}

// MARK: - sysctl / shell helpers

func sysctlString(_ name: String) -> String {
    var size = 0
    guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return "" }
    var buffer = [CChar](repeating: 0, count: size + 1)
    guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return "" }
    return String(cString: buffer)
}

func sysctlUInt64(_ name: String) -> UInt64 {
    var value: UInt64 = 0
    var size = MemoryLayout<UInt64>.size
    guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return 0 }
    return value
}

func shell(_ path: String, _ arguments: [String]) -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = Pipe()
    try? process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    return String(data: data, encoding: .utf8) ?? ""
}

func valueAfterColon(_ line: String) -> String {
    guard let range = line.range(of: ":") else { return "" }
    return String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
}

// MARK: - CPU load (difference of two host_cpu_load_info samples)

private struct CPUTicks {
    let user: UInt64
    let system: UInt64
    let idle: UInt64
    let nice: UInt64
    var total: UInt64 { user + system + idle + nice }
}

private var previousTicks: CPUTicks?

private func cpuTicks() -> CPUTicks? {
    var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
    var info = host_cpu_load_info()
    let result = withUnsafeMutablePointer(to: &info) { pointer -> kern_return_t in
        pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
            host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, rebound, &count)
        }
    }
    guard result == KERN_SUCCESS else { return nil }
    return CPUTicks(user: UInt64(info.cpu_ticks.0), system: UInt64(info.cpu_ticks.1),
                    idle: UInt64(info.cpu_ticks.2), nice: UInt64(info.cpu_ticks.3))
}

private func cpuUsage() -> Double? {
    guard let current = cpuTicks() else { return nil }
    defer { previousTicks = current }
    guard let previous = previousTicks else { return nil }
    let total = current.total - previous.total
    let idle = current.idle - previous.idle
    guard total > 0 else { return nil }
    return min(1, max(0, Double(total - idle) / Double(total)))
}

// MARK: - Memory (vm_statistics64)

private func memory() -> (used: Double, total: Double)? {
    let total = sysctlUInt64("hw.memsize")
    guard total > 0 else { return nil }
    var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
    var stats = vm_statistics64()
    let result = withUnsafeMutablePointer(to: &stats) { pointer -> kern_return_t in
        pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
            host_statistics64(mach_host_self(), HOST_VM_INFO64, rebound, &count)
        }
    }
    guard result == KERN_SUCCESS else { return nil }
    let pageSize = UInt64(getpagesize())
    let used = (UInt64(stats.active_count) + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)) * pageSize
    return (Double(used), Double(total))
}

// MARK: - AppleSMC temperature (two-step user-client read, no root required)

private final class SMCReader {
    // SMCKeyData_t is exactly 80 bytes; byte offsets follow the classic smc.h layout.
    private let keyOffset = 0
    private let dataSizeOffset = 28
    private let dataTypeOffset = 32
    private let data8Offset = 42
    private let data32Offset = 44
    private let bytesOffset = 48
    private let commandKeyInfo: UInt8 = 9
    private let commandReadBytes: UInt8 = 5
    private let methodIndex: UInt32 = 2

    private var connection: io_connect_t = 0
    private var workingKey: String?
    private var workingReversed = false
    private var lastProbe = Date.distantPast

    // Intel / VirtualSMC SMCProcessor style temperature keys.
    private let candidates = ["TC0P", "TCPC", "TC0D", "TC0E", "TC1P", "TCSA", "CPU0D", "CPU0P",
                              "CPU0T", "TC0F", "TC0G", "TC0H", "TC0J", "TA0P", "TW0P", "TG0P",
                              "Tg0P", "TZ0P", "TH0P", "Tp0C", "Tm0P", "PC0C"]

    init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == KERN_SUCCESS else { return nil }
    }

    deinit { if connection != 0 { IOServiceClose(connection) } }

    private func fourCC(_ text: String, reversed: Bool) -> UInt32 {
        let bytes = Array(text.utf8)
        if reversed {
            return (UInt32(bytes[3]) << 24) | (UInt32(bytes[2]) << 16) | (UInt32(bytes[1]) << 8) | UInt32(bytes[0])
        }
        return (UInt32(bytes[0]) << 24) | (UInt32(bytes[1]) << 16) | (UInt32(bytes[2]) << 8) | UInt32(bytes[3])
    }

    private func putUInt32(_ value: UInt32, into buffer: inout [UInt8], at offset: Int) {
        let bytes = withUnsafeBytes(of: value) { Array($0) }
        for index in 0..<4 { buffer[offset + index] = bytes[index] }
    }

    private func call(_ input: inout [UInt8]) -> (kern_return_t, [UInt8]) {
        var output = [UInt8](repeating: 0, count: 80)
        var outputSize = 80
        let result = input.withUnsafeMutableBytes { rawInput -> kern_return_t in
            output.withUnsafeMutableBytes { rawOutput -> kern_return_t in
                IOConnectCallStructMethod(connection, methodIndex, rawInput.baseAddress, 80,
                                          rawOutput.baseAddress, &outputSize)
            }
        }
        return (result, output)
    }

    private func readKey(_ key: String, reversed: Bool) -> Double? {
        var input = [UInt8](repeating: 0, count: 80)
        putUInt32(fourCC(key, reversed: reversed), into: &input, at: keyOffset)
        input[data8Offset] = commandKeyInfo
        let (firstResult, firstOutput) = call(&input)
        guard firstResult == KERN_SUCCESS, firstOutput.count >= 80 else { return nil }
        let dataSize = firstOutput[dataSizeOffset..<(dataSizeOffset + 4)]
            .enumerated().reduce(UInt32(0)) { $0 | (UInt32($1.element) << (8 * $1.offset)) }
        guard dataSize > 0, dataSize <= 32 else { return nil }
        let typeBytes = Array(firstOutput[dataTypeOffset..<(dataTypeOffset + 4)])
        // The kernel returns the FourCC as a big-endian UInt32; in memory it is byte-reversed.
        let type = String(bytes: Array(typeBytes.reversed()), encoding: .ascii) ?? ""

        input = [UInt8](repeating: 0, count: 80)
        putUInt32(fourCC(key, reversed: reversed), into: &input, at: keyOffset)
        // smc.c writes the returned size back into keyInfo.dataSize before the READ_BYTES call.
        putUInt32(dataSize, into: &input, at: dataSizeOffset)
        input[data8Offset] = commandReadBytes
        let (secondResult, secondOutput) = call(&input)
        guard secondResult == KERN_SUCCESS, secondOutput.count >= 80 else { return nil }
        let raw = Array(secondOutput[bytesOffset..<(bytesOffset + 32)])

        let value: Double
        switch type {
        case "sp78", "sp87":
            value = Double(Int8(bitPattern: raw[0])) + Double(raw[1]) / 256.0
        case "flt ", "flt":
            var bits: UInt32 = 0
            for index in 0..<4 { bits |= UInt32(raw[index]) << (8 * index) }
            value = Double(Float(bitPattern: bits))
        case "ui8 ", "ui8":
            value = Double(raw[0])
        case "ui16":
            value = Double(UInt16(raw[0]) | (UInt16(raw[1]) << 8))
        case "ui32":
            var bits: UInt32 = 0
            for index in 0..<4 { bits |= UInt32(raw[index]) << (8 * index) }
            value = Double(bits)
        default:
            return nil
        }
        // Reject nonsense readings the way Stats/MacThrottle do.
        return value > 20 && value < 150 ? value : nil
    }

    func temperature() -> Double? {
        if let key = workingKey, let value = readKey(key, reversed: workingReversed) { return value }
        if Date().timeIntervalSince(lastProbe) < 60 { return nil }
        lastProbe = Date()
        for reversed in [false, true] {
            for key in candidates {
                if let value = readKey(key, reversed: reversed) {
                    workingKey = key
                    workingReversed = reversed
                    return value
                }
            }
        }
        return nil
    }

    func debug() -> String {
        var input = [UInt8](repeating: 0, count: 80)
        putUInt32(fourCC("TC0P", reversed: false), into: &input, at: keyOffset)
        input[data8Offset] = commandKeyInfo
        let (result, output) = call(&input)
        let size = output[dataSizeOffset..<(dataSizeOffset + 4)]
            .enumerated().reduce(UInt32(0)) { $0 | (UInt32($1.element) << (8 * $1.offset)) }
        let type = String(bytes: Array(output[dataTypeOffset..<(dataTypeOffset + 4)].reversed()), encoding: .ascii) ?? "?"
        let raw = Array(output[48..<52]).map { String(format: "%02x", $0) }.joined(separator: " ")
        return String(format: "kr=0x%08x result=%d status=%d dataSize=%d type=%@ raw=%@", result,
                      output[40], output[41], size, type, raw)
    }

    func probe() -> String {
        var found: [String] = []
        for reversed in [false, true] {
            for key in candidates {
                if let value = readKey(key, reversed: reversed) {
                    found.append("\(key)\(reversed ? "(rev)" : "")=\(String(format: "%.1f", value))°C")
                }
            }
        }
        return found.isEmpty ? "no SMC temperature keys" : found.joined(separator: " ")
    }
}

// MARK: - Intel Power Gadget (optional: instantaneous IA frequency / package temperature)

private final class PowerGadgetReader {
    private typealias InitFunction = @convention(c) () -> UInt8
    private typealias ReadFunction = @convention(c) (Int32, UnsafeMutablePointer<Int32>) -> UInt8
    private var initialize: InitFunction?
    private var iaFrequency: ReadFunction?
    private var temperature: ReadFunction?

    init?() {
        let path = "/Library/Frameworks/IntelPowerGadget.framework/IntelPowerGadget"
        guard let handle = dlopen(path, RTLD_NOW | RTLD_LOCAL) else { return nil }
        if let symbol = dlsym(handle, "IntelEnergyLibInitialize") {
            initialize = unsafeBitCast(symbol, to: InitFunction.self)
        }
        if let symbol = dlsym(handle, "GetIAFrequency") {
            iaFrequency = unsafeBitCast(symbol, to: ReadFunction.self)
        }
        if let symbol = dlsym(handle, "GetTemperature") {
            temperature = unsafeBitCast(symbol, to: ReadFunction.self)
        }
        guard let initialize, initialize() != 0 else { return nil }
    }

    func frequencyGHz() -> Double? {
        guard let iaFrequency else { return nil }
        var mhz: Int32 = 0
        guard iaFrequency(0, &mhz) != 0, mhz > 100, mhz < 10_000 else { return nil }
        return Double(mhz) / 1_000
    }

    func celsius() -> Double? {
        guard let temperature else { return nil }
        var degrees: Int32 = 0
        guard temperature(0, &degrees) != 0, degrees > 10, degrees < 120 else { return nil }
        return Double(degrees)
    }
}

// MARK: - GPU runtime statistics (IOAccelerator / PerformanceStatistics)

private struct GPUSnapshot {
    var utilization: Double?
    var temperature: Double?
    var coreClock: Double?
    var memoryClock: Double?
    var power: Double?
    var fanRPM: Double?
    var vramUsed: Double?
    var vramTotal: Double?
    var model: String?
}

private func registryProperty(_ service: io_service_t, _ key: String) -> Any? {
    guard let raw = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0) else { return nil }
    return raw.takeRetainedValue()
}

private func gpuSnapshot() -> GPUSnapshot {
    var result = GPUSnapshot()
    var iterator: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else { return result }
    defer { IOObjectRelease(iterator) }
    while true {
        let service = IOIteratorNext(iterator)
        if service == 0 { break }
        defer { IOObjectRelease(service) }
        guard let performance = registryProperty(service, "PerformanceStatistics") as? [String: Any] else { continue }
        func number(_ key: String) -> Double? { (performance[key] as? NSNumber)?.doubleValue }
        // Stats uses "Device Utilization %" then falls back to "GPU Activity(%)".
        let usage = number("GPU Activity(%)") ?? number("Device Utilization %")
        guard usage != nil else { continue }
        result.utilization = usage
        result.temperature = number("Temperature(C)")
        result.coreClock = number("Core Clock(MHz)")
        result.memoryClock = number("Memory Clock(MHz)")
        result.power = number("Total Power(W)")
        result.fanRPM = number("Fan Speed(RPM)")
        let free = number("vramFreeBytes")
        let gart = number("gartSizeBytes")
        let inUse = number("inUseVidMemoryBytes")
        if let total = gart, total > 0 {
            result.vramTotal = total
            result.vramUsed = inUse ?? (free.map { total - $0 })
        }
        if let model = registryProperty(service, "model") as? String, !model.isEmpty { result.model = model }
        break
    }
    return result
}

// MARK: - Static hardware description (collected once)

private func staticHardware() -> [String: Any] {
    let brand = sysctlString("machdep.cpu.brand_string")
    let cleanBrand = brand
        .replacingOccurrences(of: "(R)", with: "")
        .replacingOccurrences(of: "(TM)", with: "")
        .trimmingCharacters(in: .whitespaces)
    let physical = Int(sysctlUInt64("hw.physicalcpu"))
    let logical = Int(sysctlUInt64("hw.logicalcpu"))
    let nominal = Double(sysctlUInt64("hw.cpufrequency")) / 1_000_000_000

    let memoryText = shell("/usr/sbin/system_profiler", ["SPMemoryDataType"])
    var sizes: [String] = []
    var speeds: [String] = []
    for line in memoryText.split(separator: "\n") {
        let text = String(line).trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("Size:"), !text.contains("Empty") { sizes.append(valueAfterColon(text)) }
        if text.hasPrefix("Speed:"), !text.contains("Empty") { speeds.append(valueAfterColon(text)) }
    }
    let dimms: [[String: String]] = (0..<min(sizes.count, speeds.count)).map { index in
        ["size": sizes[index], "speed": speeds[index]]
    }

    let displayText = shell("/usr/sbin/system_profiler", ["SPDisplaysDataType"])
    var gpuModel = "", gpuDeviceID = "", gpuVRAM = "", gpuMetal = ""
    for line in displayText.split(separator: "\n") {
        let text = String(line).trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("Chipset Model:"), gpuModel.isEmpty { gpuModel = valueAfterColon(text) }
        if text.hasPrefix("Device ID:"), gpuDeviceID.isEmpty { gpuDeviceID = valueAfterColon(text) }
        if text.hasPrefix("VRAM (Total):"), gpuVRAM.isEmpty { gpuVRAM = valueAfterColon(text) }
        if text.hasPrefix("Metal Support:"), gpuMetal.isEmpty { gpuMetal = valueAfterColon(text) }
    }

    let version = ProcessInfo.processInfo.operatingSystemVersion
    let build = shell("/usr/bin/sw_vers", ["-buildVersion"]).trimmingCharacters(in: .whitespacesAndNewlines)
    let machine = sysctlString("hw.model")
    return [
        "cpu": ["name": cleanBrand, "brand": brand, "physicalCores": physical,
                "logicalCores": logical, "nominalGHz": nominal],
        "ram": ["dimms": dimms],
        "gpu": ["model": gpuModel, "deviceID": gpuDeviceID, "vram": gpuVRAM, "metal": gpuMetal],
        "system": ["os": "macOS \(version.majorVersion).\(version.minorVersion).\(version.patchVersion)",
                   "build": build, "model": machine, "bootloader": "OpenCore"],
    ]
}

private func gpuModelName(_ hardware: [String: Any], _ snapshot: GPUSnapshot) -> String {
    if let model = snapshot.model, !model.isEmpty { return model }
    if let gpu = hardware["gpu"] as? [String: Any], let model = gpu["model"] as? String, !model.isEmpty { return model }
    return "AMD Radeon"
}

// MARK: - Main

let arguments = CommandLine.arguments
if arguments.contains("--probe") {
    let smc = SMCReader()
    print("CPU:        \(sysctlString("machdep.cpu.brand_string"))")
    print("Cores:      \(sysctlUInt64("hw.physicalcpu")) physical / \(sysctlUInt64("hw.logicalcpu")) logical")
    print("Frequency:  \(Double(sysctlUInt64("hw.cpufrequency")) / 1_000_000_000) GHz (sysctl)")
    print("SMC:        \(smc?.probe() ?? "AppleSMC unavailable")")
    let ipg = PowerGadgetReader()
    print("IPG:        frequency=\(ipg?.frequencyGHz() ?? -1) GHz temperature=\(ipg?.celsius() ?? -1) C")
    previousTicks = cpuTicks()
    Thread.sleep(forTimeInterval: 0.4)
    print("CPU load:   \(cpuUsage().map { String(format: "%.1f%%", $0 * 100) } ?? "unavailable")")
    if let memory = memory() { print("Memory:     \(String(format: "%.1f", memory.used / 1_073_741_824)) / \(String(format: "%.0f", memory.total / 1_073_741_824)) GB") }
    let gpu = gpuSnapshot()
    print("GPU:        utilization=\(gpu.utilization ?? -1)% temp=\(gpu.temperature ?? -1)C core=\(gpu.coreClock ?? -1)MHz power=\(gpu.power ?? -1)W model=\(gpu.model ?? "-")")
    let hardware = staticHardware()
    print("Hardware:   \(hardware)")
    exit(0)
}

private let hardware = staticHardware()
private let smc = SMCReader()
private let ipg = PowerGadgetReader()
private let nominalGHz = Double(sysctlUInt64("hw.cpufrequency")) / 1_000_000_000
_ = gpuSnapshot() // discard the first read: interval counters inherit an unknown window
previousTicks = cpuTicks()

func snapshot() {
    let now = Date().timeIntervalSince1970
    if let usage = cpuUsage() { writeSample("cpu-load", "usage", usage) }
    writeSample("cpu-frequency", "ghz", ipg?.frequencyGHz() ?? nominalGHz)
    if let temperature = ipg?.celsius() ?? smc?.temperature() { writeSample("cpu-temperature", "celsius", temperature) }
    if let memory = memory() { writeJSON("memory", ["timestamp": now, "used": memory.used, "total": memory.total]) }

    let gpu = gpuSnapshot()
    if let utilization = gpu.utilization { writeSample("gpu", "usage", min(1, max(0, utilization / 100))) }
    var detail: [String: Any] = ["timestamp": now]
    for (key, value) in [("temperature", gpu.temperature), ("coreClock", gpu.coreClock),
                         ("memoryClock", gpu.memoryClock), ("power", gpu.power),
                         ("fan", gpu.fanRPM), ("vramUsed", gpu.vramUsed),
                         ("vramTotal", gpu.vramTotal), ("utilization", gpu.utilization)] {
        if let value, value.isFinite { detail[key] = value }
    }
    writeJSON("gpu-detail", detail)
    writeJSON("gpu-info", ["model": gpuModelName(hardware, gpu)])
    writeJSON("hardware", hardware)
}

// Give host_cpu_load_info a real interval before the first sample.
Thread.sleep(forTimeInterval: 0.4)
snapshot()
if arguments.contains("--once") { exit(0) }
while true {
    Thread.sleep(forTimeInterval: 1.5)
    autoreleasepool { snapshot() }
}
