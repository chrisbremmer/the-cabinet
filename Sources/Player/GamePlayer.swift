import SwiftUI

private let amber = Color(red: 1, green: 0.725, blue: 0.388)
private let paper = Color(red: 0.98, green: 0.956, blue: 0.916)
private let graphite = Color(red: 0.094, green: 0.098, blue: 0.114)

/// A full-window, local-only emulator. Capture, keyboard and gamepad input
/// are confined to this view's lifetime.
@MainActor
public struct GamePlayer: View {
    private let title: String
    private let onClose: () -> Void
    private let onStarted: () -> Void
    @StateObject private var session: PlayerSession
    @State private var restart = false
    @State private var previousVolume = 0.6
    @AppStorage("cabinet.player.bezel") private var bezel = true
    @AppStorage("cabinet.player.lines") private var lines = false

    public init(rom: URL, sha256: String, title: String, saveRoot: URL,
                onClose: @escaping () -> Void, onStarted: @escaping () -> Void) {
        self.title = title
        self.onClose = onClose
        self.onStarted = onStarted
        _session = StateObject(wrappedValue: PlayerSession(rom: rom, sha256: sha256, saveRoot: saveRoot))
    }

    public var body: some View {
        VStack(spacing: 0) {
            toolbar.padding(.horizontal, 23).frame(height: 68)
            Divider()
            ZStack {
                PixelScreen(screen: session.screen, bezel: bezel, lines: lines)
                    .accessibilityLabel("Gameplay for " + title)
                if let message = session.failure {
                    problem("Playback stopped", message, retry: { session.restart(onStarted: onStarted) })
                } else if session.paused && !session.controls && session.saveError == nil {
                    Button(action: session.resume) {
                        Label("Resume", systemImage: "play.fill")
                            .font(.headline).padding(.horizontal, 20).padding(.vertical, 13)
                            .foregroundStyle(graphite).background(amber, in: Capsule())
                    }
                    .buttonStyle(.plain).help("Resume (Esc)")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black.opacity(0.38))
            .overlay(alignment: .bottom) { screenshotNotice }
            Divider()
            keyLegend.padding(.horizontal, 24).frame(height: 64)
        }
        .disabled(session.controls || session.saveError != nil)
        .overlay {
            if session.controls { controlsPanel }
            if let message = session.saveError {
                problem("Couldn’t save emulator progress", message, retry: session.flush)
            }
        }
        .tint(amber)
        .foregroundStyle(paper)
        .background(graphite.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onAppear { session.appear(onStarted: onStarted) }
        .onDisappear { session.disappear() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)) { _ in
            session.pause()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { note in
            if let window = note.object as? NSWindow, window.isMainWindow { session.pause() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            session.pause()
        }
        .alert("Restart game?", isPresented: $restart) {
            Button("Restart") { session.restart(onStarted: onStarted) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Progress since your last in-game save will be lost.")
        }
        .alert("Screenshot couldn’t be saved", isPresented: Binding(
            get: { session.captureError != nil }, set: { if !$0 { session.captureError = nil } }
        )) { Button("OK") { session.captureError = nil } } message: { Text(session.captureError ?? "") }
    }

    private var toolbar: some View {
        HStack(spacing: 9) {
            icon("chevron.backward", "Back to game") {
                session.pause()
                if session.saveError == nil { onClose() }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: title).font(.system(size: 17, weight: .bold, design: .rounded)).lineLimit(1)
                HStack(spacing: 6) {
                    Circle().fill(session.paused ? amber : Color.mint).frame(width: 6, height: 6)
                    Text(session.failure != nil ? "STOPPED" : session.paused ? "PAUSED" : "EMULATOR")
                    Text("·  " + session.sha256.prefix(8)).foregroundStyle(Color(white: 0.73))
                }
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .help("Selected ROM SHA-256  " + session.sha256)
            }
            Spacer()
            if session.audioFailed {
                icon("speaker.slash", "Audio unavailable. Try again") { session.audioFailed = false }
            } else {
                icon(session.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill",
                     session.volume == 0 ? "Unmute" : "Mute") {
                    if session.volume == 0 { session.volume = previousVolume }
                    else { previousVolume = session.volume; session.volume = 0 }
                }
                Slider(value: $session.volume, in: 0...1)
                    .controlSize(.small).frame(width: 88).accessibilityLabel("Game volume")
            }
            Divider().frame(height: 20).padding(.horizontal, 6)
            icon(session.paused ? "play.fill" : "pause.fill", session.paused ? "Resume (Esc)" : "Pause (Esc)") {
                if session.paused { session.resume() } else { session.pause() }
            }.disabled(session.failure != nil)
            icon("arrow.counterclockwise", "Restart game") { session.pause(); restart = true }
            icon("camera", "Capture screenshot") { session.takeScreenshot() }.disabled(session.screen.image == nil)
            icon("slider.horizontal.3", "Display and controls", session.showControls)
            icon("arrow.up.left.and.arrow.down.right", "Toggle full screen") { NSApp.mainWindow?.toggleFullScreen(nil) }
        }
    }

    private func icon(_ symbol: String, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold))
                .frame(width: 34, height: 32).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(name).help(name)
    }

    @ViewBuilder private var screenshotNotice: some View {
        if let capture = session.capture {
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([capture])
                session.capture = nil
            } label: {
                Label("Screenshot saved  ·  Show in Finder", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(paper).padding(10).background(graphite, in: Capsule())
            }.buttonStyle(.plain).padding(.bottom, 12)
        }
    }

    private func problem(_ heading: String, _ message: String, retry: @escaping () -> Void) -> some View {
        ZStack {
            Color.black.opacity(0.75)
            VStack(spacing: 16) {
                Image(systemName: "exclamationmark.triangle").font(.title).foregroundStyle(amber)
                Text(heading).font(.title2.bold())
                Text(message).multilineTextAlignment(.center).foregroundStyle(.secondary)
                HStack {
                    Button(session.saveError == nil ? "Back" : "Leave without saving", action: onClose)
                    Button("Show saves") { NSWorkspace.shared.open(session.saveFolder) }
                    Button("Try again", action: retry).buttonStyle(.borderedProminent)
                }.controlSize(.large)
            }.padding(28).frame(width: 480).background(graphite, in: RoundedRectangle(cornerRadius: 16))
        }
    }

    private func cap(_ button: PlayerButton) -> some View {
        let pressed = session.held & button.mask != 0
        return Text(session.bindings.name(button))
            .font(.system(size: 12, weight: .bold, design: .monospaced))
            .padding(.horizontal, 6).frame(minWidth: 25, minHeight: 24)
            .foregroundStyle(pressed ? graphite : paper)
            .background(pressed ? amber : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.white.opacity(0.12)))
    }

    private var keyLegend: some View {
        HStack(spacing: 20) {
            HStack(spacing: 4) {
                ForEach([PlayerButton.left, .up, .down, .right]) { cap($0) }
                Text("Move").padding(.leading, 3)
            }
            ForEach([PlayerButton.a, .b, .select, .start]) { button in
                HStack(spacing: 7) { cap(button); Text(button.label) }
            }
            Spacer()
            Button(action: session.showControls) {
                Label("Controls", systemImage: "keyboard").foregroundStyle(amber)
            }.buttonStyle(.plain)
        }
        .font(.system(size: 13, weight: .medium))
        .lineLimit(1)
    }

    private var controlsPanel: some View {
        ZStack {
            Color.black.opacity(0.74).onTapGesture { session.hideControls() }
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Controls & display").font(.title2.bold())
                    Spacer()
                    Button("Done") { session.hideControls() }.buttonStyle(.borderedProminent)
                }
                Text(session.remapping == nil
                     ? "Choose an action, then press a key. Esc pauses or resumes."
                     : "Press a letter, number, arrow, Return or Space. Esc cancels.")
                    .foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(), GridItem()], spacing: 8) {
                    ForEach(PlayerButton.allCases) { button in
                        Button {
                            session.remapping = button
                        } label: {
                            HStack {
                                Text(button.label)
                                Spacer()
                                if button == session.remapping { Text("Press a key").foregroundStyle(amber) }
                                else { cap(button) }
                            }
                            .padding(.horizontal, 12).frame(height: 40)
                            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                        }.buttonStyle(.plain)
                    }
                }
                HStack {
                    Label(ControllerInput.controller?.vendorName ?? "No gamepad", systemImage: "gamecontroller")
                    Spacer()
                    Button("Reset keyboard") { session.bindings.reset(); session.remapping = nil }
                }
                if ControllerInput.controller != nil {
                    Text("Move with the D-pad or left stick. Use A and B, L for Select and R for Start.")
                        .foregroundStyle(.secondary)
                }
                Divider()
                HStack(spacing: 24) {
                    Toggle("Device frame", isOn: $bezel)
                    Toggle("Scanlines", isOn: $lines)
                }.toggleStyle(.switch)
                Divider()
                HStack {
                    Text(session.hasBattery ? "Emulator saves stay on this Mac, separate for each build."
                         : "No battery-backed RAM detected for this build.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if session.hasBattery {
                        Spacer()
                        Button("Show saves") { NSWorkspace.shared.open(session.saveFolder) }
                    }
                }
            }.padding(26).frame(width: 510).background(graphite, in: RoundedRectangle(cornerRadius: 16))
        }
    }
}

@MainActor
private struct PixelScreen: View {
    @ObservedObject var screen: ScreenOutput
    let bezel: Bool
    let lines: Bool

    var body: some View {
        GeometryReader { geometry in
            let border: CGFloat = bezel ? 18 : 0
            let factor = max(1, floor(min((geometry.size.width - 2 * border) / 160,
                                         (geometry.size.height - 2 * border) / 144)))
            if let image = screen.image {
                NearestPixels(frame: image)
                    .frame(width: 160 * factor, height: 144 * factor)
                    .overlay {
                        if lines && factor > 1 {
                            Canvas { context, size in
                                for row in 0..<144 {
                                    context.fill(Path(CGRect(x: 0, y: CGFloat(row) * factor, width: size.width, height: 1)),
                                                 with: .color(.black.opacity(0.18)))
                                }
                            }
                        }
                    }
                    .padding(border)
                    .background {
                        if bezel {
                            RoundedRectangle(cornerRadius: 18).fill(Color(white: 0.15))
                                .overlay(RoundedRectangle(cornerRadius: 18).stroke(.white.opacity(0.14)))
                                .shadow(color: .black.opacity(0.4), radius: 15, y: 9)
                        }
                    }
                    .position(x: floor(geometry.size.width / 2), y: floor(geometry.size.height / 2))
            }
        }
    }
}

/// SwiftUI's scaling path can still blend adjacent pixels in macOS snapshots.
/// Draw directly into the backing context at the exact integer target size.
private struct NearestPixels: NSViewRepresentable {
    let frame: CGImage

    final class Raster: NSView {
        var image: CGImage? { didSet { needsDisplay = true } }
        override var isOpaque: Bool { true }

        override func draw(_ dirtyRect: NSRect) {
            guard let context = NSGraphicsContext.current?.cgContext, let image else { return }
            context.interpolationQuality = .none
            context.setShouldAntialias(false)
            context.draw(image, in: bounds)
        }
    }

    func makeNSView(context: Context) -> Raster { Raster() }
    func updateNSView(_ view: Raster, context: Context) { view.image = frame }
}
