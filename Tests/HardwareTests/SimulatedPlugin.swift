import Foundation
import CryptoKit
@testable import Hardware

/// In-process test double. No USB commands, plugin launch or device I/O.
actor SimulatedPlugin: Plugin {
    enum Mode {
        case success, disconnected, failed, uncertain, badEvidence, lostReply, duplicate, delayed
        case expired, incomplete, notSent, lostDiscovery, unrelatedStatus, identityUnavailable
        case reconnect, conflictingResult
    }
    let mode: Mode
    var writes = 0
    var scans = 0
    var statusReads = 0
    var writtenHash: String?
    var deadline: String
    private var response: Data?

    init(_ mode: Mode = .success) {
        self.mode = mode
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions.insert(.withFractionalSeconds)
        deadline = formatter.string(from: Date().addingTimeInterval(mode == .expired ? -1 : 300))
    }

    func call(_ call: PluginCall) async throws -> Data {
        let encoder = JSONEncoder()
        let location = TargetDevice.Location(bus_id: "simulated", port_chain: [2])
        var body: [String: Any] = ["success": true, "state": "succeeded"]
        func bind(_ command: String, _ id: String) {
            body["command"] = command
            body["requestId"] = id
            body["operationId"] = "test-" + id
        }
        switch call {
        case let .inspect(url):
            let data = try Data(contentsOf: url)
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            return try encoder.encode(Inspection(path: url.path, sizeBytes: data.count, sha256: digest,
                mapper: "ROM", declaredRamSizeBytes: 0, declaredRomSizeBytes: data.count, valid: true,
                headerChecksumValid: true, nintendoLogoValid: true))
        case let .scan(id):
            bind("list_devices", id)
            scans += 1
            if mode == .reconnect && scans == 2 {
                body["result"] = ["devices": []]
                break
            }
            if mode == .incomplete {
                body["result"] = ["devices": [], "diagnostics": [
                    ["message": "Partial association", "code": "CHROMATIC_DEVICE_ASSOCIATION_INCOMPLETE"]
                ]]
                break
            }
            let devices = [1, mode == .duplicate ? 1 : 2].map {
                TargetDevice(player: $0, location: location, deviceToken: "test-\($0)-\(scans)", expiresAt: deadline)
            }
            body["result"] = ["devices": try JSONSerialization.jsonObject(with: encoder.encode(devices))]
            if mode == .lostDiscovery {
                response = try JSONSerialization.data(withJSONObject: body)
                throw DeviceError.lost
            }
        case let .detect(id, _):
            bind("detect_cartridge", id)
            body["result"] = ["vendorResult": ["cartridge": ["flash": ["model": "simulated"]]]]
        case let .flash(id, target, rom):
            if mode == .notSent { throw NotSent(errorDescription: "Closed session") }
            bind("flash", id)
            writes += 1
            writtenHash = rom.sha256
            body["cartridgeWrite"] = "vendor-reported-success"
            body["result"] = ["rom": try JSONSerialization.jsonObject(with: encoder.encode(rom)),
                "selectedDevice": try JSONSerialization.jsonObject(with: encoder.encode(target))]
            switch mode {
            case .conflictingResult:
                body["state"] = "failed"
                body["success"] = false
            case .identityUnavailable:
                body["success"] = false
                body["state"] = "failed"
                body["cartridgeWrite"] = "outcome-unverified"
                body["result"] = nil
                body["error"] = ["message": "Simulated local identity failure",
                                 "details": ["vendorCode": "user.identity_unavailable"]] as [String: Any]
            case .failed, .disconnected:
                body["success"] = false
                body["state"] = "failed"
                body["cartridgeWrite"] = mode == .failed ? "outcome-unverified" : "not-dispatched"
                body["error"] = ["message": "Simulated failure"]
            case .uncertain:
                body["state"] = "unresolved"
            case .badEvidence:
                body["result"] = [:] as [String: Any]
            case .lostReply:
                response = try JSONSerialization.data(withJSONObject: body)
                throw DeviceError.lost
            case .unrelatedStatus:
                response = try JSONSerialization.data(withJSONObject: body.merging(["operationId": "other"]) { _, new in new })
                body["state"] = "running"
            case .delayed:
                try await Task.sleep(for: .milliseconds(150))
            default: break
            }
        case .status:
            statusReads += 1
            if let response { return response }
            throw DeviceError.lost
        }
        return try JSONSerialization.data(withJSONObject: body)
    }
}
