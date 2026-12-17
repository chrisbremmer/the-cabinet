import Darwin
import Foundation
import IOKit

struct DeviceError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
    static let lost = DeviceError("The plugin connection was interrupted. Check the original operation before proceeding.")
    static let invalid = DeviceError("The plugin returned an unexpected response.")
}

/// Local rejection before a tool request has been sent to the plugin.
struct NotSent: LocalizedError {
    let errorDescription: String?
}

struct TargetDevice: Codable, Hashable, Identifiable {
    struct Location: Codable, Hashable {
        let bus_id: String
        let port_chain: [Int]
    }

    let player: Int
    let location: Location
    let deviceToken: String
    let expiresAt: String
    var id: String { deviceToken }
    var label: String {
        "Player \(player)   ·   USB \(location.bus_id) / \(location.port_chain.map(String.init).joined(separator: "."))"
    }
    var valid: Bool {
        let date = ISO8601DateFormatter()
        date.formatOptions.insert(.withFractionalSeconds)
        return !deviceToken.isEmpty && (1...8).contains(player) && !location.bus_id.isEmpty &&
            !location.port_chain.isEmpty && (date.date(from: expiresAt) ?? .distantPast) > Date()
    }
}

struct Inspection: Codable, Equatable {
    let path: String
    let sizeBytes: Int
    let sha256: String
    let mapper: String?
    let declaredRamSizeBytes: Int?
    let declaredRomSizeBytes: Int?
    let valid: Bool
    let headerChecksumValid: Bool
    let nintendoLogoValid: Bool
}

struct Operation: Decodable {
    struct Notice: Decodable { let message: String; let code: String? }
    struct Failure: Decodable {
        struct Details: Decodable { let vendorCode: String?; let recovery: Notice? }
        let message: String?
        let code: String?
        let details: Details?
    }
    struct Result: Decodable {
        struct Vendor: Decodable {
            struct Cartridge: Decodable {
                struct Flash: Decodable { let model: String? }
                let flash: Flash?
            }
            let cartridge: Cartridge?
        }
        struct Device: Decodable { let player: Int; let location: TargetDevice.Location }
        let devices: [TargetDevice]?
        let diagnostics: [Notice]?
        let recovery: Notice?
        let vendorResult: Vendor?
        let rom: Inspection?
        let selectedDevice: Device?
    }
    let state: String?
    let command: String?
    let stage: String?
    let requestId: String?
    let operationId: String?
    let operationStarted: Bool?
    let success: Bool?
    let cartridgeWrite: String?
    let recoveredFromJournal: Bool?
    let result: Result?
    let error: Failure?
    var failure: String {
        let code = error?.details?.vendorCode ?? error?.code
        let summary = [code, error?.message, error?.details?.recovery?.message].compactMap { $0 }.joined(separator: "  ")
        return summary.isEmpty ? "No cause reported. Check the original operation." : String(summary.prefix(1200))
    }
}

// All device-changing requests are constructed here. No method, flag or
// executable name comes from library metadata.
enum PluginCall {
    case scan(String)
    case inspect(URL)
    case status(request: String, operation: String?)
    case detect(String, TargetDevice)
    case flash(String, TargetDevice, Inspection)

    var parameters: [String: Any] {
        let name: String
        var arguments: [String: Any]
        switch self {
        case let .scan(id):
            name = "device"
            arguments = ["command": "list_devices", "requestId": id]
        case let .inspect(url):
            name = "rom_inspect"
            arguments = ["romPath": url.path]
        case let .status(id, operation):
            name = "device"
            arguments = ["command": "operation_status"]
            if let operation { arguments["operationId"] = operation }
            else { arguments["requestId"] = id }
        case let .detect(id, device):
            name = "setup"
            arguments = ["requestId": id, "command": "detect_cartridge", "deviceToken": device.id, "confirm": true]
        case let .flash(id, device, rom):
            name = "flash"
            arguments = ["requestId": id, "deviceToken": device.id, "confirm": true, "romPath": rom.path,
                         "expectedSizeBytes": rom.sizeBytes, "expectedSha256": rom.sha256]
        }
        return ["name": name, "arguments": arguments]
    }
}

protocol Plugin {
    func call(_ call: PluginCall) async throws -> Data
}

/// Single persistent public MCP stdio session. EOF is the only shutdown signal.
/// Timeouts never send cancellation or restart a device action.
actor InstalledPlugin: Plugin {
    private let vault: URL
    private var session: Stdio?

    init(vault: URL) { self.vault = vault }

    static func launchEnvironment(vault: URL) -> [String: String] {
        let files = FileManager.default
        // macOS keeps system identity tools such as ioreg in /usr/sbin.
        // Prefer system binaries and never inherit the host's shell or runtime hooks.
        return ["HOME": files.homeDirectoryForCurrentUser.path,
                "PATH": "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin",
                "TMPDIR": files.temporaryDirectory.path,
                "GB_STUDIO_WORKSPACE_ROOT": vault.path]
    }

    func call(_ call: PluginCall) throws -> Data {
        if session?.running != true {
            switch call {
            case .flash, .detect:
                throw NotSent(errorDescription: "The original device session closed. Refresh USB and select the target again.")
            default:
                do { session = try Stdio(vault: vault) }
                catch { throw NotSent(errorDescription: error.localizedDescription) }
            }
        }
        guard let session else { throw DeviceError.lost }
        switch call {
        case .scan, .detect, .flash:
            // Other apps and Codex sessions share the plugin's reservation.
            // The plugin's own atomic admission check still runs after this read.
            do {
                let status = try session.request("tools/call", params: [
                    "name": "device", "arguments": ["command": "status"]
                ])
                guard let facts = status["structuredContent"] as? [String: Any],
                      facts["acceptingOperations"] as? Bool == true,
                      facts["activeOperation"] == nil,
                      facts["retainedReservation"] is NSNull else {
                    throw DeviceError("Check the original plugin session for a pending operation or local status file access issue.")
                }
            } catch { throw NotSent(errorDescription: error.localizedDescription) }
        case .inspect, .status: break
        }
        let result = try session.request("tools/call", params: call.parameters)
        guard let value = result["structuredContent"] as? [String: Any] else { throw DeviceError.invalid }
        return try JSONSerialization.data(withJSONObject: value)
    }
}

private final class Stdio {
    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private var buffer = Data()
    var running: Bool { process.isRunning }

    init(vault: URL) throws {
        let files = FileManager.default
        let home = files.homeDirectoryForCurrentUser
        let cache = home.appendingPathComponent(".codex/plugins/cache/openai-curated-remote/modretro-chromatic")
        let paths = (try? files.contentsOfDirectory(at: cache, includingPropertiesForKeys: nil)) ?? []
        guard let root = paths.filter({ url in
            url.lastPathComponent.range(of: #"^1\.\d+\.\d+\+codex\.distribution\.[a-f0-9]+$"#, options: .regularExpression) != nil &&
            url.resolvingSymlinksInPath().path == url.path &&
            files.isReadableFile(atPath: url.appendingPathComponent("scripts/start-mcp.mjs").path)
        }).max(by: { $0.path.compare($1.path, options: .numeric) == .orderedAscending }) else {
            throw DeviceError("Install the ModRetro Chromatic Plugin in Codex to use USB. Local play remains available.")
        }
        let nodes = ["/opt/homebrew/bin/node", "/usr/local/bin/node",
                     home.appendingPathComponent(".cache/codex-runtimes/codex-primary-runtime/dependencies/node/bin/node").path]
        guard let node = nodes.first(where: { files.isExecutableFile(atPath: $0) }) else {
            throw DeviceError("Install Node.js 24 or newer to run the ModRetro plugin locally.")
        }
        process.executableURL = URL(fileURLWithPath: node)
        process.arguments = ["./scripts/start-mcp.mjs"]
        process.currentDirectoryURL = root
        process.environment = InstalledPlugin.launchEnvironment(vault: vault)
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let version = "2025-06-18"
        let hello = try request("initialize", params: [
            "protocolVersion": version, "capabilities": [String: String](),
            "clientInfo": ["name": "the-cabinet", "version": "1"]
        ])
        guard hello["protocolVersion"] as? String == version,
              (hello["serverInfo"] as? [String: Any])?["name"] as? String == "modretro-chromatic" else {
            throw DeviceError.invalid
        }
        try send(["jsonrpc": "2.0", "method": "notifications/initialized"])
    }

    deinit { try? input.fileHandleForWriting.close() }

    private func send(_ payload: [String: Any]) throws {
        var data = try JSONSerialization.data(withJSONObject: payload)
        data.append(10)
        try input.fileHandleForWriting.write(contentsOf: data)
    }

    func request(_ method: String, params: [String: Any]) throws -> [String: Any] {
        let id = UUID().uuidString
        try send(["jsonrpc": "2.0", "id": id, "method": method, "params": params])
        let deadline = ProcessInfo.processInfo.systemUptime + 20
        while ProcessInfo.processInfo.systemUptime < deadline {
            if let end = buffer.firstIndex(of: 10) {
                let line = buffer[..<end]
                buffer.removeSubrange(...end)
                guard let json = try JSONSerialization.jsonObject(with: line) as? [String: Any] else {
                    throw DeviceError.invalid
                }
                // Ignore notifications and late replies to superseded status reads.
                guard json["id"] as? String == id else { continue }
                guard let result = json["result"] as? [String: Any] else { throw DeviceError.invalid }
                return result
            }
            let handle = output.fileHandleForReading
            var fd = pollfd(fd: handle.fileDescriptor, events: Int16(POLLIN), revents: 0)
            let ready = poll(&fd, 1, 1000)
            if ready == 0 || ready < 0 && errno == EINTR { continue }
            guard ready > 0 else { throw DeviceError.lost }
            var bytes = [UInt8](repeating: 0, count: 65536)
            let count = Darwin.read(handle.fileDescriptor, &bytes, bytes.count)
            if count < 0 && errno == EINTR { continue }
            guard count > 0 else { throw DeviceError.lost }
            guard buffer.count + count <= 16 * 1024 * 1024 else { throw DeviceError.invalid }
            buffer.append(contentsOf: bytes.prefix(count))
        }
        throw DeviceError.lost
    }
}

/// Observe USB attachment changes without touching a device or retaining IDs.
/// Only plugin discovery can supply an actionable device.
func usbAttachments() -> Set<UInt64>? {
    var iterator: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &iterator)
        == KERN_SUCCESS else { return nil }
    defer { IOObjectRelease(iterator) }
    var ids: Set<UInt64> = []
    while case let service = IOIteratorNext(iterator), service != 0 {
        defer { IOObjectRelease(service) }
        func property(_ key: String) -> Int? {
            IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? Int
        }
        guard let vendor = property("idVendor"), let product = property("idProduct"),
              (vendor == 0x374e && (0x101...0x108).contains(product)) ||
              (vendor == 0x33aa && product == 0x0120) else { continue }
        var id: UInt64 = 0
        if IORegistryEntryGetRegistryEntryID(service, &id) == KERN_SUCCESS { ids.insert(id) }
    }
    return ids
}
