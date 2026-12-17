import AppKit
import GameController

enum PlayerButton: Int, CaseIterable, Identifiable {
    case a, b, select, start, right, left, up, down
    var id: Int { rawValue }
    var mask: UInt8 { 1 << rawValue }
    var label: String { ["A", "B", "Select", "Start", "Right", "Left", "Up", "Down"][rawValue] }
}

struct Bindings {
    private static let defaults: [UInt16] = [6, 7, 49, 36, 124, 123, 126, 125]
    static let names: [UInt16: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
        11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T", 18: "1", 19: "2",
        20: "3", 21: "4", 22: "6", 23: "5", 25: "9", 26: "7", 28: "8", 29: "0", 31: "O",
        32: "U", 34: "I", 35: "P", 36: "Return", 37: "L", 38: "J", 40: "K", 45: "N", 46: "M",
        49: "Space", 123: "←", 124: "→", 125: "↓", 126: "↑"
    ]
    private var codes: [UInt16]
    private static let key = "cabinet.player.keys.v1"

    init(defaults: UserDefaults = .standard) {
        let saved = defaults.array(forKey: Self.key) as? [UInt16] ?? []
        if saved.count == Self.defaults.count && Set(saved).count == saved.count
            && saved.allSatisfy({ Self.names[$0] != nil }) {
            codes = saved
        } else {
            codes = Self.defaults
        }
    }

    func name(_ button: PlayerButton) -> String { Self.names[codes[button.rawValue]] ?? "?" }

    func button(_ code: UInt16) -> PlayerButton? {
        if let index = codes.firstIndex(of: code) { return PlayerButton(rawValue: index) }
        // Existing development previews use Shift or P for Select. Honor
        // those aliases only until Select is remapped or P is assigned.
        if (code == 35 || code == 56) && codes[PlayerButton.select.rawValue] == 49 { return .select }
        return nil
    }

    mutating func bind(_ button: PlayerButton, to code: UInt16, defaults: UserDefaults = .standard) {
        guard Self.names[code] != nil else { return }
        // If already used, exchange the keys so every action remains reachable.
        if let previous = codes.firstIndex(of: code) { codes[previous] = codes[button.rawValue] }
        codes[button.rawValue] = code
        defaults.set(codes, forKey: Self.key)
    }

    mutating func reset(defaults: UserDefaults = .standard) {
        codes = Self.defaults
        defaults.removeObject(forKey: Self.key)
    }
}

@MainActor
enum ControllerInput {
    static var controller: GCController? {
        if let current = GCController.current, current.extendedGamepad != nil { return current }
        return GCController.controllers().first { $0.extendedGamepad != nil }
    }

    static func buttons() -> UInt8 {
        guard let pad = controller?.extendedGamepad else { return 0 }
        var result: UInt8 = 0
        if pad.buttonA.isPressed { result |= PlayerButton.a.mask }
        if pad.buttonB.isPressed { result |= PlayerButton.b.mask }
        if pad.buttonOptions?.isPressed == true || pad.leftShoulder.isPressed { result |= PlayerButton.select.mask }
        if pad.buttonMenu.isPressed || pad.rightShoulder.isPressed { result |= PlayerButton.start.mask }
        if pad.dpad.right.isPressed || pad.leftThumbstick.xAxis.value > 0.5 { result |= PlayerButton.right.mask }
        if pad.dpad.left.isPressed || pad.leftThumbstick.xAxis.value < -0.5 { result |= PlayerButton.left.mask }
        if pad.dpad.up.isPressed || pad.leftThumbstick.yAxis.value > 0.5 { result |= PlayerButton.up.mask }
        if pad.dpad.down.isPressed || pad.leftThumbstick.yAxis.value < -0.5 { result |= PlayerButton.down.mask }
        return result
    }
}
