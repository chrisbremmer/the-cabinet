import Foundation
import Combine

private struct Attempt: Codable {
    let command: String
    let id: String
    let title: String
    let rom: Inspection?
    let player: Int?
    let location: TargetDevice.Location?
    var operation: String?

    init(_ command: String, target: TargetDevice? = nil, title: String = "", rom: Inspection? = nil) {
        self.command = command
        id = UUID().uuidString
        self.title = title
        self.rom = rom
        player = target?.player
        location = target?.location
    }

    func matches(_ report: Operation) -> Bool {
        report.requestId == id && report.command == command &&
        report.operationId?.isEmpty == false && (operation == nil || operation == report.operationId)
    }

    func confirmsWrite(_ report: Operation) -> Bool {
        matches(report) && command == "flash" && report.state == "succeeded" && report.success == true &&
        report.cartridgeWrite == "vendor-reported-success" && rom != nil && report.result?.rom == rom &&
        player != nil && report.result?.selectedDevice?.player == player &&
        location != nil && report.result?.selectedDevice?.location == location
    }
}

/// Local history, never a live cartridge reading or a reusable target.
struct WriteReceipt: Codable, Equatable {
    let title: String
    let player: Int
    let digest: String
    let recorded: Date
    let operation: String
}

private struct Ledger: Codable {
    var pending: Attempt?
    var receipt: WriteReceipt?
    var lastWrite: String?
    var lastFailure: String?
    var acknowledged: Bool?
}

@MainActor
public final class Chromatic: ObservableObject {
    @Published private(set) var devices: [TargetDevice] = []
    @Published private(set) var warning: String?
    @Published private(set) var report: String?
    @Published private(set) var completedWrite: WriteReceipt?
    @Published private(set) var progress: String?
    @Published private(set) var scanning = false
    @Published private var incomplete = false
    @Published private(set) public var busy = false
    @Published private var ledger = Ledger()
    private let plugin: Plugin
    private(set) var disabled = false
    private let vault: URL
    private let journal: URL
    private var watcher: Task<Void, Never>?
    private var locked = false
    private var attachments: Set<UInt64>?
    private var inspection: Inspection?

    public var inFlight: Bool { busy || scanning }
    public var connected: Bool { !devices.isEmpty }
    public var statusLabel: String {
        if disabled { return "USB disabled" }
        if busy { return "Chromatic busy" }
        if scanning { return "Checking USB…" }
        if pending { return "Check operation" }
        if requiresAcknowledgment { return "Review failure" }
        if incomplete && devices.isEmpty { return "Incomplete USB link" }
        if warning != nil && devices.isEmpty { return "USB needs attention" }
        if devices.count > 1 { return "\(devices.count) Chromatics" }
        if let first = devices.first { return "Player \(first.player) connected" }
        if report != nil { return "Refresh USB" }
        return "No Chromatic"
    }
    var pending: Bool { ledger.pending != nil }
    var pendingID: String? { ledger.pending.map { $0.operation ?? $0.id } }
    var idle: Bool { !scanning && !busy && !pending && !locked }
    var lastWrite: String? { ledger.lastWrite }
    var receipt: WriteReceipt? { ledger.receipt }
    var lastFailure: String? { ledger.lastFailure }
    var requiresAcknowledgment: Bool { lastFailure != nil && ledger.acknowledged != true }
    var failureGuidance: String? {
        // Older journals store the vendor code inline. Keep that evidence intact.
        guard requiresAcknowledgment, let lastFailure,
              lastFailure.split(whereSeparator: \.isWhitespace).contains("user.identity_unavailable") else { return nil }
        return "ModRetro couldn’t identify this Mac or its user. Keep the reference above. If the error persists with the latest app and plugin, contact ModRetro support."
    }
    var saves: SaveArchive { SaveArchive(root: journal.deletingLastPathComponent().appendingPathComponent("Cart Clinic")) }

    public convenience init(vault: URL, enabled: Bool = true) {
        self.init(vault: vault, plugin: InstalledPlugin(vault: vault))
        if !enabled {
            disabled = true
            locked = true
            warning = "USB is disabled for this launch. Reopen The Cabinet normally to connect."
        }
    }

    init(vault: URL, plugin: Plugin) {
        self.plugin = plugin
        self.vault = vault.standardizedFileURL.resolvingSymlinksInPath()
        journal = self.vault.deletingLastPathComponent().appendingPathComponent("Chromatic/operations.json")
        do {
            try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try FileManager.default.createDirectory(at: journal.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            guard journal.resolvingSymlinksInPath().path == journal.path,
                  self.vault.path == vault.standardizedFileURL.path else { throw DeviceError.invalid }
            ledger = try readLedger()
        } catch {
            locked = true
            warning = "Can’t read the local operation journal. Preserve the original files and check storage permissions."
        }
    }

    deinit { watcher?.cancel() }

    /// Watch the registry rather than generating an endless disk journal of USB scans.
    public func start() {
        guard watcher == nil, !locked else { return }
        watcher = Task { [weak self] in
            self?.attachments = usbAttachments()
            if self?.pending == true { await self?.recover() }
            else { await self?.scan() }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard let self else { return }
                await refreshIfNeeded(usbAttachments())
            }
        }
    }

    func refreshIfNeeded(_ current: Set<UInt64>?) async {
        guard !inFlight, current != attachments || devices.contains(where: { !$0.valid }) else { return }
        attachments = current
        devices = []
        if idle { await scan() }
    }

    func scan() async {
        guard idle else { return }
        scanning = true
        defer { scanning = false }
        devices = []
        report = nil
        incomplete = false
        warning = nil
        let attempt = Attempt("list_devices")
        await submit(attempt, call: .scan(attempt.id))
    }

    func inspect(url: URL, digest: String) async throws -> Inspection {
        guard !disabled else { throw DeviceError("USB disabled for this launch.") }
        inspection = nil
        let file = url.standardizedFileURL
        guard file.isFileURL, file.path.hasPrefix(vault.path + "/"),
              file.resolvingSymlinksInPath().path == file.path,
              ["gb", "gbc"].contains(file.pathExtension.lowercased()),
              digest.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil,
              try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw DeviceError("Select a valid build from the private ROM library.")
        }
        let data = try await plugin.call(.inspect(file))
        guard let checked = try? JSONDecoder().decode(Inspection.self, from: data),
              checked.path == file.path, checked.valid, checked.nintendoLogoValid, checked.headerChecksumValid,
              checked.sizeBytes == checked.declaredRomSizeBytes, checked.sha256 == digest,
              (32768...8388608).contains(checked.sizeBytes) else {
            throw DeviceError("ROM validation failed. Refresh the build and check its header, size and SHA-256.")
        }
        inspection = checked
        return checked
    }

    func detect(_ target: TargetDevice) async {
        guard idle, !requiresAcknowledgment, devices.contains(target), target.valid else { return }
        let attempt = Attempt("detect_cartridge", target: target)
        await submit(attempt, call: .detect(attempt.id, target))
    }

    func write(_ rom: Inspection, title: String, target: TargetDevice,
               authored: Bool, eraseAndWrite: Bool) async {
        guard idle, !requiresAcknowledgment, authored, eraseAndWrite, target.valid, devices.contains(target),
              inspection == rom else { return }
        let attempt = Attempt("flash", target: target, title: title, rom: rom)
        await submit(attempt, call: .flash(attempt.id, target, rom))
    }

    func recover() async {
        guard !busy, !scanning, !locked, let attempt = ledger.pending else { return }
        await submit(attempt, call: nil)
    }

    private func readLedger() throws -> Ledger {
        guard FileManager.default.fileExists(atPath: journal.path) else { return Ledger() }
        return try JSONDecoder().decode(Ledger.self, from: Data(contentsOf: journal))
    }

    private func claimJournal() -> Int32? {
        let fd = open(journal.deletingLastPathComponent().path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0, flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            if fd >= 0 { close(fd) }
            warning = "Another instance may be using the device. Check its original operation first."
            return nil
        }
        return fd
    }

    func acknowledge() {
        guard idle, let fd = claimJournal() else { return }
        defer { close(fd) }
        do {
            var next = try readLedger()
            guard next.pending == nil, next.lastFailure == ledger.lastFailure else {
                ledger = next
                return
            }
            next.acknowledged = true
            try persist(next)
        } catch { warning = "Couldn’t preserve the original failure. Check disk access." }
    }

    private func persist(_ updated: Ledger) throws {
        let data = try JSONEncoder().encode(updated)
        try data.write(to: journal, options: .atomic)
        ledger = updated
    }

    // Save the caller ID before dispatch. From this point onward, a missing reply
    // permits only operation_status for that same request, even across relaunches.
    private func submit(_ original: Attempt, call: PluginCall?) async {
        guard let fd = claimJournal() else { return }
        defer { close(fd) }
        var attempt = original
        let scanningOnly = attempt.command == "list_devices"
        busy = !scanningOnly
        if scanningOnly { scanning = true }
        else {
            devices = []
            report = nil
            completedWrite = nil
            progress = call == nil ? "Checking the original operation…" : "Checking the selected device…"
        }
        defer { busy = false; scanning = false; progress = nil }
        do {
            ledger = try readLedger()
            guard ledger.pending?.id == (call == nil ? attempt.id : nil),
                  scanningOnly || call == nil || !requiresAcknowledgment else {
                warning = "Another instance updated the original operation. Review its outcome before continuing."
                return
            }
            if call != nil {
                var next = ledger
                next.pending = attempt
                try persist(next)
            }
            var current = call
            var readErrors = 0
            while true {
                let initial = current != nil
                let request = current ?? .status(request: attempt.id, operation: attempt.operation)
                current = nil
                let response: Operation
                do {
                    let data = try await plugin.call(request)
                    response = try JSONDecoder().decode(Operation.self, from: data)
                } catch let error as NotSent where initial {
                    try finish(attempt, message: "Request not sent. " + error.localizedDescription)
                    return
                } catch {
                    guard readErrors < 2 else { throw error }
                    readErrors += 1
                    try? await Task.sleep(for: .milliseconds(400))
                    continue
                }
                if initial && response.operationStarted == false {
                    try finish(attempt, message: "Operation declined before starting. " + response.failure)
                    return
                }
                guard attempt.matches(response) else {
                    if initial { continue }
                    throw DeviceError(response.failure)
                }
                if attempt.operation == nil {
                    attempt.operation = response.operationId
                    var next = ledger
                    next.pending = attempt
                    try persist(next)
                }
                switch response.state {
                case "running":
                    switch response.stage {
                    case "inspect-rom": progress = "Rechecking the approved ROM…"
                    case "write-homebrew": progress = "Writing the cartridge. Keep USB connected."
                    case "detect-cart": progress = "Detecting cartridge. Keep USB connected."
                    case "list-devices": progress = "Checking USB identity…"
                    default: progress = "Operation accepted. Keep USB connected."
                    }
                    try? await Task.sleep(for: .milliseconds(450))
                case "succeeded", "failed":
                    try complete(attempt, response)
                    return
                default:
                    throw DeviceError("No conclusive result. " + response.failure)
                }
            }
        } catch {
            devices = []
            if !pending {
                warning = "Cannot save the request ID. No action started. Check local storage."
            } else {
                warning = (scanningOnly ? "Discovery was interrupted. No write was requested. Check the original scan. " : "Outcome unknown. Keep the device connected. Check status for the original request only. ") +
                    error.localizedDescription
            }
        }
    }

    private func complete(_ attempt: Attempt, _ response: Operation) throws {
        guard response.success == (response.state == "succeeded"),
              !(response.state == "failed" && response.cartridgeWrite == "vendor-reported-success") else {
            throw DeviceError("The plugin reported conflicting results. Check the original operation.")
        }
        guard response.state == "succeeded", response.success == true else {
            let effect = attempt.command == "flash"
                ? (response.cartridgeWrite == "not-dispatched" ? "Write did not start. " : "Cartridge contents uncertain. ")
                : ""
            try finish(attempt, message: effect + response.failure)
            return
        }
        let result = response.result
        let diagnostics = result?.diagnostics?.map(\.message) ?? []
        var next = ledger
        next.pending = nil
        var message: String?
        switch attempt.command {
        case "list_devices":
            incomplete = result?.diagnostics?.contains { $0.code == "CHROMATIC_DEVICE_ASSOCIATION_INCOMPLETE" } == true
            guard let found = result?.devices,
                  Set(found.map(\.player)).count == found.count, Set(found.map(\.id)).count == found.count else {
                try finish(attempt, message: "Ambiguous discovery. Set distinct player numbers and reconnect each device.")
                return
            }
            // Tokens from a previous server are never actionable after recovery.
            devices = response.recoveredFromJournal == true ? [] : found.filter(\.valid)
        case "detect_cartridge":
            let chip = result?.vendorResult?.cartridge?.flash?.model
            let summary = chip.map { "Flash chip · \($0)" } ?? "No identified flash model reported."
            message = [summary, result?.recovery?.message, "Refresh USB and select the device again before writing."]
                .compactMap { $0 }.joined(separator: " ")
        case "flash":
            guard attempt.confirmsWrite(response), let rom = attempt.rom, let player = attempt.player,
                  let operation = attempt.operation else {
                throw DeviceError("No matching vendor write evidence for the approved ROM and target.")
            }
            let recorded = Date()
            next.receipt = WriteReceipt(title: attempt.title, player: player, digest: rom.sha256,
                                        recorded: recorded, operation: operation)
            next.lastWrite = "\(attempt.title) · P\(player) · \(rom.sha256.prefix(12)) · \(recorded.formatted())"
            next.lastFailure = nil
            message = "Vendor reported write success for \(attempt.title) on Player \(player). Read-back and physical play remain unverified. Check the title screen, controls and audio on your Chromatic."
        default: throw DeviceError.invalid
        }
        try persist(next)
        if attempt.command == "flash" { completedWrite = next.receipt }
        warning = diagnostics.isEmpty ? nil : diagnostics.joined(separator: " ")
        if let message { report = message }
    }

    private func finish(_ attempt: Attempt, message: String) throws {
        var next = ledger
        next.pending = nil
        if attempt.command != "list_devices" {
            next.lastFailure = message + "\nReference · " + (attempt.operation ?? attempt.id)
            next.acknowledged = false
        }
        try persist(next)
        if attempt.command == "list_devices" { warning = message }
    }
}
