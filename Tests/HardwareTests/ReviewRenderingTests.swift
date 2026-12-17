import CabinetCore
import SwiftUI
import XCTest
@testable import Hardware

/// Offscreen views use the in-process double. No installed plugin, USB or personal data.
@MainActor
final class ReviewRenderingTests: XCTestCase {
    func testRenderSimulatedReviewAndConfirmation() async throws {
        guard let path = ProcessInfo.processInfo.environment["CABINET_CAPTURE_DIR"] else {
            throw XCTSkip("Provide a private capture directory for the simulated review.")
        }
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let fake = SimulatedPlugin()
        let vault = root.appendingPathComponent("ROMs")
        let device = Chromatic(vault: vault, plugin: fake)
        let url = vault.appendingPathComponent("orbit.gb")
        try syntheticROM().write(to: url)
        let digest = try CabinetCore.ROM.inspect(url).sha256
        let view = NSHostingView(rootView: FlashPanel(device: device, rom: url, sha256: digest,
                                                       title: "Orbit · Simulated test", version: "v1.0.0"))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 650),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        window.appearance = NSAppearance(named: .darkAqua)
        defer { window.orderOut(nil) }
        func capture(_ name: String) async throws {
            view.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(550))
            view.layoutSubtreeIfNeeded()
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: URL(fileURLWithPath: path).appendingPathComponent("simulated-" + name + ".png"))
        }
        try await capture("review")
        let target = try XCTUnwrap(device.devices.first)
        let rom = try await device.inspect(url: url, digest: digest)
        await device.write(rom, title: "Orbit", target: target, authored: true, eraseAndWrite: true)
        try await capture("confirmation")
        XCTAssertEqual(device.completedWrite?.digest, digest)
    }
}
