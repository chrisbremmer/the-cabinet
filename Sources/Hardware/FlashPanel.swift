import SwiftUI
import UniformTypeIdentifiers

private let amber = Color(red: 1, green: 0.725, blue: 0.388)
private let ink = Color(red: 24/255, green: 25/255, blue: 29/255)
private let cream = Color(red: 1, green: 0.97, blue: 0.9)
private let updater = URL(string: "https://support.modretro.com/en_us/chromatic-firmware-updater-ryhoYnzCx")!

public struct FlashPanel: View {
    @ObservedObject private var device: Chromatic
    @Environment(\.dismiss) private var dismiss
    private let rom: URL?
    private let sha256: String?
    private let title: String
    private let version: String
    @State private var selected: TargetDevice?
    @State private var verified: Inspection?
    @State private var error: String?
    @State private var author = false
    @State private var accepted = false
    @State private var detectRequest: TargetDevice?
    @State private var showingSaves = false
    @State private var checking = false
    @State private var completed: WriteReceipt?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(device: Chromatic, rom: URL?, sha256: String?, title: String, version: String) {
        self.device = device
        self.rom = rom
        self.sha256 = sha256
        self.title = title
        self.version = version
    }

    private var validSelection: Bool {
        guard let selected else { return false }
        return selected.valid && device.devices.contains(selected) && device.idle && !device.requiresAcknowledgment
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("Chromatic", systemImage: "gamecontroller.fill").font(.title2.bold())
                Spacer()
                if completed == nil {
                    Picker("Mode", selection: $showingSaves) {
                        Text("Install").tag(false)
                        Text("Save archive").tag(true)
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 214)
                        .disabled(device.busy || device.pending)
                }
            }
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.title3.bold()).lineLimit(1)
                    Text(version).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if checking { ProgressView().controlSize(.small) }
                else if let verified {
                    Label("ROM validated", systemImage: "checkmark.shield.fill").foregroundStyle(.mint)
                    Text("\(verified.sizeBytes) B · \(verified.mapper ?? "Unknown mapper")").font(.caption)
                }
            }
            if let completed {
                WriteConfirmation(receipt: completed)
                    .transition(.opacity.combined(with: .scale(scale: reduceMotion ? 1 : 0.97)))
            } else if showingSaves, let sha256 {
                ArchivePanel(archive: device.saves, title: title + " · " + version, digest: sha256,
                             ramBytes: verified?.declaredRamSizeBytes)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if showingSaves {
                            Text("Open the game and version your backup belongs to, then choose Save archive from its Flash to Chromatic review.")
                        } else {
                            if let rom, let sha256 {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(rom.path)
                                    Text("SHA-256  " + sha256)
                                }.font(.system(size: 11, design: .monospaced))
                                    .textSelection(.enabled).foregroundStyle(.secondary)
                            }
                            if let error { Text(error).foregroundStyle(amber) }
                            if let progress = device.progress, device.busy {
                                HStack { ProgressView().controlSize(.small); Text(progress) }
                            }
                            if let report = device.report {
                                Text(report).fontWeight(.semibold).foregroundStyle(cream).textSelection(.enabled)
                            }
                            if let warning = device.warning { Text(warning).foregroundStyle(amber).textSelection(.enabled) }
                            if let last = device.lastFailure, device.requiresAcknowledgment {
                                Text("Previous failure · " + last).font(.caption).foregroundStyle(amber)
                                    .textSelection(.enabled)
                                if let guidance = device.failureGuidance {
                                    Text(guidance).fixedSize(horizontal: false, vertical: true)
                                }
                                HStack(spacing: 10) {
                                    Button("Acknowledge failure") { device.acknowledge() }
                                        .disabled(!device.idle)
                                    Text("Dismisses this warning without retrying the operation.")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            if device.pending && !device.busy && !device.scanning {
                                if let id = device.pendingID {
                                    Text("Reference · " + id).font(.caption.monospaced()).textSelection(.enabled)
                                }
                                Button("Check original status") { Task { await device.recover() } }
                            } else if !device.busy && !device.disabled {
                                targetControls
                                if let digest = verified?.sha256, digest == sha256, !device.pending, !device.requiresAcknowledgment {
                                    consent
                                }
                            }
                            if let last = device.lastWrite {
                                VStack(alignment: .leading, spacing: 5) {
                                    Label("Last vendor-reported write", systemImage: "clock.arrow.circlepath")
                                        .font(.headline)
                                    Text(last).textSelection(.enabled)
                                    Text("History only. Current cartridge contents are unknown.")
                                        .font(.caption).foregroundStyle(.secondary)
                                    if let receipt = device.receipt {
                                        DisclosureGroup("Write details") { ReceiptDetails(receipt: receipt) }
                                            .font(.caption)
                                    }
                                }
                                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
                            }
                            Link("Developer Mode & Cart Clinic guide ↗", destination: updater).font(.caption)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Divider()
            HStack {
                if completed == nil {
                    Button("Close") { dismiss() }.keyboardShortcut(.cancelAction).disabled(device.busy)
                }
                Spacer()
                if completed != nil {
                    Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent).controlSize(.large)
                } else if !showingSaves && rom != nil {
                    Button {
                        guard let selected, let verified, verified.sha256 == sha256,
                              accepted, author, validSelection else { return }
                        accepted = false
                        author = false
                        Task {
                            await device.write(verified, title: title + " · " + version, target: selected,
                                               authored: true, eraseAndWrite: true)
                        }
                    } label: {
                        Text(selected.map { "Erase & write to Player \($0.player)" } ?? "Erase & write")
                            .fontWeight(.semibold).padding(.horizontal, 8)
                    }
                    .buttonStyle(.borderedProminent).tint(.red).controlSize(.large)
                    .disabled(!validSelection || verified == nil || !accepted || !author || verified?.sha256 != sha256)
                }
            }
        }
        .padding(24).frame(width: 620, height: 650)
        .foregroundStyle(cream).tint(amber).background(ink).preferredColorScheme(.dark)
        .interactiveDismissDisabled(device.busy)
        .onChange(of: device.completedWrite) { old, receipt in
            guard let receipt, old?.operation != receipt.operation,
                  receipt.digest == sha256, !showingSaves else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) { completed = receipt }
        }
        .onChange(of: device.devices) { _, choices in
            if let selected, !choices.contains(selected) { self.selected = nil }
        }
        .onChange(of: selected) { _, _ in accepted = false; author = false }
        .onChange(of: showingSaves) { _, _ in selected = nil }
        .task(id: sha256) {
            completed = nil
            selected = nil
            verified = nil
            error = nil
            checking = true
            defer { checking = false }
            if device.idle { await device.scan() }
            guard !device.disabled, let rom, let sha256 else { return }
            do {
                let candidate = try await device.inspect(url: rom, digest: sha256)
                if !Task.isCancelled { verified = candidate }
            } catch { self.error = error.localizedDescription }
        }
        .alert("Detect cartridge?", isPresented: Binding(get: { detectRequest != nil },
            set: { if !$0 { detectRequest = nil } }), presenting: detectRequest) { target in
            Button("Cancel", role: .cancel) {}
            Button("Detect on Player \(target.player)") { Task { await device.detect(target) } }
        } message: { target in
            Text("\(target.label)\nDetection may interrupt play and reconfigure the FPGA. Save first. You’ll need to select the device again.")
        }
    }

    private var targetControls: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("USB target").font(.headline)
                Spacer()
                if device.scanning { ProgressView().controlSize(.small) }
                Button("Refresh", systemImage: "arrow.clockwise") { Task { await device.scan() } }
                    .disabled(!device.idle)
            }
            if device.devices.isEmpty && device.idle {
                Text(device.requiresAcknowledgment || device.report != nil
                     ? "No device is selected. Refresh to check connected devices."
                     : "Connect and power on your Chromatic with a USB data cable and a compatible ModRetro homebrew cartridge.")
                    .foregroundStyle(.secondary)
            } else if !device.devices.isEmpty {
                HStack {
                    Picker("Device", selection: $selected) {
                        Text("Choose a Chromatic…").tag(nil as TargetDevice?)
                        ForEach(device.devices) { target in Text(target.label).tag(Optional(target)) }
                    }.labelsHidden()
                    Button("Detect cartridge…") { detectRequest = selected }.disabled(!validSelection)
                }
            }
        }
    }

    private var consent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Existing game data will be erased", systemImage: "exclamationmark.triangle.fill")
                .font(.headline).foregroundStyle(amber)
            Text("Saves may be lost. No backup is made. Use Cart Clinic first if you need to preserve progress.")
            Toggle("I or my team created this original homebrew ROM.", isOn: $author)
            Toggle("I accept this loss and authorize erasing and writing the selected cartridge.", isOn: $accepted)
        }
        .toggleStyle(.checkbox)
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(amber.opacity(0.085), in: RoundedRectangle(cornerRadius: 12))
        .disabled(!validSelection)
    }
}

private struct ReceiptDetails: View {
    let receipt: WriteReceipt
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("SHA-256  " + receipt.digest)
            Text("Reference  " + receipt.operation)
        }.font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct WriteConfirmation: View {
    let receipt: WriteReceipt
    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 54)).foregroundStyle(.mint).accessibilityHidden(true)
            VStack(spacing: 9) {
                Text("ModRetro reported success")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                Text("Player \(receipt.player)  ·  \(receipt.recorded.formatted())")
                    .foregroundStyle(.mint).fontWeight(.semibold)
            }
            Text("Check the title screen, controls and sound on your Chromatic.\nCartridge read-back and gameplay remain unverified.")
                .multilineTextAlignment(.center).lineSpacing(3)
            Spacer()
            ReceiptDetails(receipt: receipt)
                .padding(14).background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
        }
        .padding(.horizontal, 8)
    }
}

private struct ArchivePanel: View {
    let archive: SaveArchive
    let title: String
    let digest: String
    let ramBytes: Int?
    @State private var entries = [SaveArchive.Entry]()
    @State private var problem: String?
    @State private var sourceMatches = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Manual Cart Clinic backups", systemImage: "externaldrive.fill").font(.headline)
            Text("This archive is for \(title). If the cartridge holds another game, open that game’s build to archive its backup.")
                .foregroundStyle(amber)
            Text("Choose Cart Clinic → Backup in ModRetro Updater before switching games. Close Updater before flashing.")
            Text("The Cabinet cannot read or restore cartridge saves over USB. Use Cart Clinic → Restore only with a compatible ModRetro cartridge and matching game version. Restoration may overwrite current progress.")
                .foregroundStyle(.secondary)
            HStack {
                Button("Open Updater ↗") {
                    if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.modretro.mrupdater") {
                        NSWorkspace.shared.open(app)
                    } else { NSWorkspace.shared.open(updater) }
                }
                Button("Import .sav…", action: add).buttonStyle(.borderedProminent).disabled(!sourceMatches)
                Spacer()
                Text("Build · " + digest.prefix(12)).font(.caption.monospaced())
            }
            Toggle("My backup comes from this game and build.", isOn: $sourceMatches).toggleStyle(.checkbox)
            if let problem { Text(problem).foregroundStyle(amber) }
            if entries.isEmpty {
                Text("No archived files for this build. Emulator saves are separate.").foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollView {
                    ForEach(entries) { entry in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(entry.title + " · " + entry.date.formatted())
                                Text("\(entry.bytes.count) B · SHA-256 " + entry.saveSHA256.prefix(16))
                                    .font(.caption.monospaced()).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Export…") { export(entry) }
                        }.padding(.vertical, 6)
                    }
                }
            }
        }.task(id: digest) { reload() }
    }

    private func reload() {
        entries = []
        do {
            let history = try archive.history(digest)
            entries = history.verified
            problem = history.damaged > 0
                ? "Unreadable backups · \(history.damaged). Those files are preserved. Only verified copies appear below."
                : nil
        }
        catch { problem = error.localizedDescription }
    }

    private func add() {
        let panel = NSOpenPanel()
        panel.title = "Archive an existing Cart Clinic backup"
        panel.message = "Only select a save you know belongs to \(title). File contents cannot establish game identity."
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [UTType(filenameExtension: "sav") ?? .data]
        guard sourceMatches, panel.runModal() == .OK, let url = panel.url else { return }
        sourceMatches = false
        do { try archive.store(url, title: title, digest: digest, ramBytes: ramBytes); reload() }
        catch { problem = error.localizedDescription }
    }

    private func export(_ entry: SaveArchive.Entry) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "backup-\(digest.prefix(12))-\(entry.id.uuidString.prefix(8)).sav"
        panel.message = "Choose a new local file. Existing saves are never replaced."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try archive.export(entry.id, digest: digest, to: url); problem = nil }
        catch { problem = error.localizedDescription }
    }
}
