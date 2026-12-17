import XCTest
import CryptoKit
@testable import Hardware

@MainActor
final class HardwareTests: XCTestCase {
    func testPluginFindsMacSystemToolsWithoutInheritingShellEnvironment() throws {
        let vault = FileManager.default.temporaryDirectory.appendingPathComponent("Example Vault")
        let environment = InstalledPlugin.launchEnvironment(vault: vault)
        XCTAssertEqual(Set(environment.keys), ["HOME", "PATH", "TMPDIR", "GB_STUDIO_WORKSPACE_ROOT"])
        XCTAssertEqual(environment["GB_STUDIO_WORKSPACE_ROOT"], vault.path)

        // Resolve names only. Never run a system profiler or collect identifiers.
        let lookup = Process()
        lookup.executableURL = URL(fileURLWithPath: "/usr/bin/which")
        lookup.arguments = ["ioreg", "system_profiler"]
        lookup.environment = environment
        let output = Pipe()
        lookup.standardOutput = output
        try lookup.run()
        lookup.waitUntilExit()
        let paths = try output.fileHandleForReading.readToEnd() ?? Data()
        XCTAssertEqual(lookup.terminationStatus, 0)
        XCTAssertEqual(String(decoding: paths, as: UTF8.self).split(separator: "\n"),
                       ["/usr/sbin/ioreg", "/usr/sbin/system_profiler"])
    }

    private func fixture(_ mode: SimulatedPlugin.Mode = .success) async throws -> (Chromatic, SimulatedPlugin, Inspection) {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        let vault = root.appendingPathComponent("ROMs")
        let fake = SimulatedPlugin(mode)
        let device = Chromatic(vault: vault, plugin: fake)
        let data = Data(repeating: 1, count: 32768)
        let file = vault.appendingPathComponent("test.gbc")
        try data.write(to: file)
        let sha = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        await device.scan()
        let inspected = try await device.inspect(url: file, digest: sha)
        return (device, fake, inspected)
    }

    func testSelectionConsentAndExactArtifact() async throws {
        let (device, fake, rom) = try await fixture()
        XCTAssertEqual(device.devices.count, 2)
        let target = try XCTUnwrap(device.devices.last)
        await device.write(rom, title: "Fixture", target: target, authored: true, eraseAndWrite: false)
        await device.write(rom, title: "Fixture", target: target, authored: false, eraseAndWrite: true)
        let before = await fake.writes
        XCTAssertEqual(before, 0)
        await device.write(rom, title: "Fixture", target: target, authored: true, eraseAndWrite: true)
        XCTAssertTrue(device.lastWrite?.contains("P2") == true)
        XCTAssertTrue(device.devices.isEmpty)
        let digest = await fake.writtenHash
        XCTAssertEqual(digest, rom.sha256)
        await device.write(rom, title: "Fixture", target: target, authored: true, eraseAndWrite: true)
        let after = await fake.writes
        XCTAssertEqual(after, 1, "Consumed device tokens cannot be reused.")
    }

    func testExpiredEnumerationOffersNoWritableDevice() async throws {
        let (device, fake, rom) = try await fixture(.expired)
        XCTAssertTrue(device.devices.isEmpty)
        let deadline = await fake.deadline
        let stale = TargetDevice(player: 1, location: .init(bus_id: "simulated", port_chain: [2]),
                                 deviceToken: "test-1", expiresAt: deadline)
        XCTAssertFalse(stale.valid)
        await device.write(rom, title: "Fixture", target: stale, authored: true, eraseAndWrite: true)
        let writes = await fake.writes
        XCTAssertEqual(writes, 0)
        XCTAssertNil(device.lastWrite)
    }

    func testReplugDiscardsOldTargetAndRequiresFreshConsent() async throws {
        let (device, fake, rom) = try await fixture(.reconnect)
        let original = try XCTUnwrap(device.devices.first)
        await device.refreshIfNeeded([])
        XCTAssertFalse(device.connected)
        await device.refreshIfNeeded([42])
        let fresh = try XCTUnwrap(device.devices.first)
        XCTAssertNotEqual(fresh.id, original.id)
        await device.write(rom, title: "Fixture", target: original, authored: true, eraseAndWrite: true)
        await device.write(rom, title: "Fixture", target: fresh, authored: true, eraseAndWrite: false)
        let writes = await fake.writes
        XCTAssertEqual(writes, 0)
        XCTAssertNil(device.receipt)
    }

    func testSuccessfulReceiptIsHistoricalAfterRestart() async throws {
        let (device, fake, rom) = try await fixture()
        let target = try XCTUnwrap(device.devices.first)
        await device.write(rom, title: "Fixture", target: target, authored: true, eraseAndWrite: true)
        let receipt = try XCTUnwrap(device.receipt)
        XCTAssertEqual(device.completedWrite, receipt)
        XCTAssertEqual(receipt.digest, rom.sha256)
        XCTAssertEqual(receipt.player, target.player)
        XCTAssertTrue(receipt.operation.hasPrefix("test-"))
        let reopened = Chromatic(vault: URL(fileURLWithPath: rom.path).deletingLastPathComponent(), plugin: fake)
        XCTAssertEqual(reopened.receipt, receipt)
        XCTAssertFalse(reopened.connected)
        XCTAssertNil(reopened.report)
        XCTAssertNil(reopened.completedWrite)
        XCTAssertFalse(reopened.pending)
        let writes = await fake.writes
        XCTAssertEqual(writes, 1)
    }

    func testOnlyOneWriteCanEnter() async throws {
        let (device, fake, rom) = try await fixture(.delayed)
        let target = try XCTUnwrap(device.devices.first)
        let task = Task { await device.write(rom, title: "One", target: target, authored: true, eraseAndWrite: true) }
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertTrue(device.busy)
        await device.scan()
        await device.write(rom, title: "Two", target: target, authored: true, eraseAndWrite: true)
        await task.value
        let writes = await fake.writes
        XCTAssertEqual(writes, 1)
    }

    func testLostReplyReadsOriginalOnly() async throws {
        let (device, fake, rom) = try await fixture(.lostReply)
        let target = try XCTUnwrap(device.devices.first)
        await device.write(rom, title: "One", target: target, authored: true, eraseAndWrite: true)
        let reads = await fake.statusReads
        let writes = await fake.writes
        XCTAssertEqual(reads, 1)
        XCTAssertEqual(writes, 1)
        XCTAssertNotNil(device.lastWrite)
    }

    func testUnknownOrContradictoryEvidenceBlocksNewWritesAfterRelaunch() async throws {
        for mode in [SimulatedPlugin.Mode.uncertain, .badEvidence, .unrelatedStatus, .conflictingResult] {
            let (device, fake, rom) = try await fixture(mode)
            let target = try XCTUnwrap(device.devices.first)
            await device.write(rom, title: "One", target: target, authored: true, eraseAndWrite: true)
            XCTAssertTrue(device.pending)
            XCTAssertNil(device.receipt)
            XCTAssertNil(device.lastWrite)
            let reopened = Chromatic(vault: URL(fileURLWithPath: rom.path).deletingLastPathComponent(), plugin: fake)
            XCTAssertEqual(reopened.pendingID, device.pendingID)
            await reopened.scan()
            XCTAssertTrue(reopened.devices.isEmpty)
            await reopened.write(rom, title: "Two", target: target, authored: true, eraseAndWrite: true)
            let writes = await fake.writes
            XCTAssertEqual(writes, 1)
        }
    }

    func testFailureAndDisconnectPreserveEvidence() async throws {
        for mode in [SimulatedPlugin.Mode.failed, .disconnected] {
            let (device, fake, rom) = try await fixture(mode)
            let target = try XCTUnwrap(device.devices.first)
            await device.write(rom, title: "One", target: target, authored: true, eraseAndWrite: true)
            XCTAssertFalse(device.pending)
            XCTAssertNil(device.lastWrite)
            XCTAssertTrue(device.lastFailure?.contains(mode == .failed ? "uncertain" : "did not start") == true)
            XCTAssertTrue(device.requiresAcknowledgment)
            XCTAssertNil(device.failureGuidance)
            device.acknowledge()
            XCTAssertFalse(device.requiresAcknowledgment)
            let writes = await fake.writes
            XCTAssertEqual(writes, 1)
        }
    }

    func testIdentityFailureSurvivesLaunchWithoutReplayingOrClearingEvidence() async throws {
        let (device, fake, rom) = try await fixture(.identityUnavailable)
        let target = try XCTUnwrap(device.devices.first)
        await device.write(rom, title: "Fixture", target: target, authored: true, eraseAndWrite: true)
        let evidence = try XCTUnwrap(device.lastFailure)
        XCTAssertTrue(evidence.contains("Cartridge contents uncertain"))
        XCTAssertTrue(evidence.contains("user.identity_unavailable"))
        XCTAssertTrue(evidence.contains("Reference · test-"))
        XCTAssertFalse(device.pending)
        XCTAssertNil(device.lastWrite)

        let vault = URL(fileURLWithPath: rom.path).deletingLastPathComponent()
        let reopened = Chromatic(vault: vault, plugin: fake)
        XCTAssertTrue(reopened.requiresAcknowledgment)
        XCTAssertNotNil(reopened.failureGuidance)
        await reopened.scan()
        let fresh = try XCTUnwrap(reopened.devices.first)
        let checked = try await reopened.inspect(url: URL(fileURLWithPath: rom.path), digest: rom.sha256)
        await reopened.write(checked, title: "Fixture", target: fresh, authored: true, eraseAndWrite: true)
        XCTAssertEqual(reopened.lastFailure, evidence)
        reopened.acknowledge()
        XCTAssertNil(reopened.failureGuidance)
        XCTAssertEqual(reopened.lastFailure, evidence)
        XCTAssertNil(reopened.lastWrite)
        let writes = await fake.writes
        XCTAssertEqual(writes, 1)
    }

    func testPluginRejectedBeforeDispatch() async throws {
        let (device, fake, rom) = try await fixture(.notSent)
        let target = try XCTUnwrap(device.devices.first)
        await device.write(rom, title: "One", target: target, authored: true, eraseAndWrite: true)
        let reads = await fake.statusReads
        let writes = await fake.writes
        XCTAssertEqual(reads, 0)
        XCTAssertEqual(writes, 0)
        XCTAssertFalse(device.pending)
        XCTAssertTrue(device.lastFailure?.contains("Closed session") == true)
    }

    func testIncompleteAndLostDiscovery() async throws {
        let (incomplete, _, _) = try await fixture(.incomplete)
        XCTAssertFalse(incomplete.connected)
        XCTAssertEqual(incomplete.statusLabel, "Incomplete USB link")
        XCTAssertEqual(incomplete.warning, "Partial association")
        let (restored, fake, _) = try await fixture(.lostDiscovery)
        let reads = await fake.statusReads
        XCTAssertEqual(reads, 1)
        XCTAssertTrue(restored.connected)
    }

    func testDuplicatePlayersCannotBeSelected() async throws {
        let (device, fake, _) = try await fixture(.duplicate)
        XCTAssertTrue(device.devices.isEmpty)
        XCTAssertNotNil(device.warning)
        let writes = await fake.writes
        XCTAssertEqual(writes, 0)
    }

    func testDetectionConsumesTokenAndNeverWrites() async throws {
        let (device, fake, rom) = try await fixture()
        let target = try XCTUnwrap(device.devices.first)
        await device.detect(target)
        XCTAssertTrue(device.devices.isEmpty)
        XCTAssertTrue(device.report?.contains("simulated") == true)
        await device.write(rom, title: "Fixture", target: target, authored: true, eraseAndWrite: true)
        let writes = await fake.writes
        XCTAssertEqual(writes, 0)
    }

    func testOutOfVaultAndChangedDigestRejected() async throws {
        let (device, _, rom) = try await fixture()
        let file = URL(fileURLWithPath: rom.path)
        let outside = file.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("outside.gbc")
        try FileManager.default.copyItem(at: file, to: outside)
        let redirect = file.deletingLastPathComponent().appendingPathComponent("alias.gbc")
        try FileManager.default.createSymbolicLink(at: redirect, withDestinationURL: outside)
        for url in [outside, redirect, file] {
            do {
                _ = try await device.inspect(url: url, digest: url == file ? String(repeating: "0", count: 64) : rom.sha256)
                XCTFail("Inspection admitted redirected or mismatched ROM.")
            } catch {}
        }
    }

    func testArchiveIntegrityCompatibilityAndNoOverwrite() async throws {
        let (device, _, rom) = try await fixture()
        let archive = device.saves
        let parent = URL(fileURLWithPath: rom.path).deletingLastPathComponent().deletingLastPathComponent()
        let save = parent.appendingPathComponent("backup.sav")
        let data = Data(repeating: 1, count: 8192)
        try data.write(to: save)
        let hash = rom.sha256
        XCTAssertThrowsError(try archive.store(save, title: "Fixture", digest: "../outside", ramBytes: 8192))
        XCTAssertThrowsError(try archive.store(save, title: "Fixture", digest: hash, ramBytes: 2048))
        for _ in 1...2 { try archive.store(save, title: "Fixture", digest: hash, ramBytes: 8192) }
        let entries = try archive.history(hash).verified
        XCTAssertEqual(entries.count, 2)
        let entry = try XCTUnwrap(entries.first)
        XCTAssertThrowsError(try archive.export(entry.id, digest: hash, to: save))
        let copy = parent.appendingPathComponent("export.sav")
        try archive.export(entry.id, digest: hash, to: copy)
        XCTAssertEqual(try Data(contentsOf: copy), data)
        let record = archive.root.appendingPathComponent(hash).appendingPathComponent(entry.id.uuidString + ".json")
        let json = try String(contentsOf: record, encoding: .utf8)
        try json.replacingOccurrences(of: entry.saveSHA256, with: "tampered").write(to: record, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try archive.export(entry.id, digest: hash, to: parent.appendingPathComponent("bad.sav")))
        let history = try archive.history(hash)
        XCTAssertEqual(history.damaged, 1)
        XCTAssertEqual(history.verified.count, 1)
    }
}
