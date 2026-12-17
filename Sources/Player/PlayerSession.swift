import AppKit
import Combine

@MainActor
final class ScreenOutput: ObservableObject {
    @Published var image: CGImage?
}

@MainActor
final class PlayerSession: ObservableObject {
    let screen = ScreenOutput()
    let rom: URL
    let sha256: String
    let saveRoot: URL

    @Published var paused = true
    @Published var bindings = Bindings()
    @Published var remapping: PlayerButton?
    @Published var controls = false
    @Published var capture: URL?
    @Published var failure: String?
    @Published var saveError: String?
    @Published var captureError: String?
    @Published var volume = UserDefaults.standard.object(forKey: "cabinet.player.volume") as? Double ?? 0.6 {
        didSet { UserDefaults.standard.set(volume, forKey: "cabinet.player.volume") }
    }
    @Published var audioFailed = false
    @Published var held: UInt8 = 0

    private var core: PlayerCore?
    private var timer: Timer?
    private var monitor: Any?
    private var audio: AudioOutput?
    private var keys = Set<UInt16>()
    private var framesSinceSave = 0
    private var hadStarted = false
    private var visibleUntil = Date.distantPast
    private var resumeAfterControls = false

    init(rom: URL, sha256: String, saveRoot: URL) {
        self.rom = rom
        self.sha256 = sha256
        self.saveRoot = saveRoot
    }

    var saveFolder: URL { core?.saveDirectory ?? saveRoot }
    var hasBattery: Bool { (core?.batteryBytes ?? 0) > 0 }

    func appear(onStarted: () -> Void) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] event in
            guard let self, event.window?.isMainWindow == true, event.window?.isKeyWindow == true else { return event }
            return self.handle(event) ? nil : event
        }
        restart(onStarted: onStarted)
    }

    func disappear() {
        pause()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        core = nil
    }

    func restart(onStarted: () -> Void) {
        pause()
        guard saveError == nil else { return }
        failure = nil
        capture = nil
        screen.image = nil
        core = nil
        do {
            let loaded = try PlayerCore(rom: rom, sha256: sha256, saveRoot: saveRoot)
            screen.image = try loaded.step()
            core = loaded
            if !hadStarted { onStarted() }
            hadStarted = true
            framesSinceSave = 0
            resume()
        } catch {
            failure = error.localizedDescription
        }
    }

    func pause() {
        timer?.invalidate()
        timer = nil
        audio?.stop()
        paused = true
        keys.removeAll()
        held = 0
        flush()
    }

    func resume() {
        guard paused, core != nil, failure == nil, !controls, saveError == nil else { return }
        paused = false
        let clock = Timer(timeInterval: 70224.0 / 4194304, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer = clock
        RunLoop.main.add(clock, forMode: .common)
    }

    func showControls() {
        resumeAfterControls = !paused
        pause()
        controls = true
    }

    func hideControls() {
        controls = false
        remapping = nil
        if resumeAfterControls { resume() }
    }

    func flush() {
        do {
            try core?.flush()
            saveError = nil
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func tick() {
        guard let core, !paused else { return }
        do {
            let input = keys.reduce(ControllerInput.buttons()) { $0 | (bindings.button($1)?.mask ?? 0) }
            if input != held { held = input }
            screen.image = try core.step(buttons: input)
            if volume == 0 {
                audio?.stop()
                audio = nil
            } else if !audioFailed {
                if audio == nil { audio = AudioOutput() }
                core.withAudio { samples in
                    do { try audio?.play(samples, volume: volume) }
                    catch { audio?.stop(); audio = nil; audioFailed = true }
                }
            }
            if capture != nil && Date.now >= visibleUntil { capture = nil }
            framesSinceSave += 1
            if framesSinceSave >= 600 {
                framesSinceSave = 0
                flush()
                if saveError != nil { pause() }
            }
        } catch {
            pause()
            failure = error.localizedDescription
        }
    }

    private func handle(_ event: NSEvent) -> Bool {
        let code = event.keyCode
        if event.type == .keyUp {
            keys.remove(code)
            return false
        }
        if event.type == .flagsChanged {
            if event.modifierFlags.contains(.shift) && !paused { keys.insert(56) }
            else { keys.remove(56) }
            return false
        }
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        if code == 53 {
            if !event.isARepeat {
                if remapping != nil { remapping = nil }
                else if controls { hideControls() }
                else if paused { resume() }
                else { pause() }
            }
            return true
        }
        if let remapping {
            if !event.isARepeat && Bindings.names[code] != nil {
                bindings.bind(remapping, to: code)
                self.remapping = nil
            }
            return true
        }
        guard !paused, bindings.button(code) != nil else { return false }
        if !event.isARepeat { keys.insert(code) }
        return true
    }

    func takeScreenshot() {
        guard let image = screen.image, let core else { return }
        do {
            let root = saveRoot.appendingPathComponent("Screenshots", isDirectory: true)
            try root.preparePlayerFolder()
            let timestamp = String(Int64(Date.now.timeIntervalSince1970 * 1000))
            let target = root.appendingPathComponent(core.sha256 + "-" + timestamp + "-" + UUID().uuidString + ".png")
            guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
            else { throw CocoaError(.fileWriteUnknown) }
            try png.write(to: target, options: .atomic)
            capture = target
            visibleUntil = Date.now.addingTimeInterval(4)
        } catch {
            pause()
            captureError = error.localizedDescription
        }
    }
}
