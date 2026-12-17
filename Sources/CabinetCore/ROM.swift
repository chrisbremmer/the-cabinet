import CryptoKit
import Foundation

extension Data {
    var digest: String {
        SHA256.hash(data: self).map { String(format: "%02x", $0) }.joined()
    }
}

/// Structural validation only. A valid header does not establish target cartridge support.
public struct ROM: Sendable {
    public let sha256: String
    public let mapper: String
    public let size: Int
    public let platform: String
    public let cartridgeType: UInt8
    public let ramCode: UInt8

    public static func inspect(_ url: URL) throws -> ROM {
        try inspect(LocalFile(url, maxBytes: 8 << 20).data)
    }

    public static func inspect(_ data: Data) throws -> ROM {
        guard (32768...(8 << 20)).contains(data.count) else {
            throw LibraryError("Expected a Game Boy ROM between 32 KiB and 8 MiB.")
        }
        // Data slices can start at a nonzero index.
        let bytes = data.startIndex == 0 ? data : Data(data)
        let sizeCode = Int(bytes[0x148])
        guard sizeCode <= 8, 32768 << sizeCode == bytes.count else {
            throw LibraryError("ROM length differs from its header. Wait for a complete build.")
        }
        guard bytes[0x104..<0x134].digest == "daf4cabdc852baa0291849203f0b41fd0b4ecd58e0d7aff4a509f5de4d7f9a2e",
              bytes[0x134...0x14c].reduce(UInt8(0), { $0 &- $1 &- 1 }) == bytes[0x14d] else {
            throw LibraryError("Invalid Game Boy logo or header checksum.")
        }
        let checksum = bytes.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) -> UInt16 in
            var sum: UInt16 = 0
            for value in buffer { sum &+= UInt16(value) }
            return sum &- UInt16(buffer[0x14e]) &- UInt16(buffer[0x14f])
        }
        guard checksum == UInt16(bytes[0x14e]) << 8 | UInt16(bytes[0x14f]) else {
            throw LibraryError("Global checksum mismatch. Rebuild or reimport the original cartridge.")
        }

        let mapper: String
        switch bytes[0x147] {
        case 0, 8, 9: mapper = "ROM"
        case 1...3: mapper = "MBC1"
        case 5, 6: mapper = "MBC2"
        case 0x0b...0x0d: mapper = "MMM01"
        case 0x0f...0x13: mapper = "MBC3"
        case 0x19...0x1b: mapper = "MBC5"
        case 0x1c...0x1e: mapper = "MBC5 + Rumble"
        default: throw LibraryError("Unrecognized or unsupported cartridge mapper.")
        }
        guard [0, 2, 3, 4, 5].contains(bytes[0x149]) else {
            throw LibraryError("Unsupported cartridge RAM size.")
        }
        return ROM(sha256: bytes.digest, mapper: mapper, size: bytes.count,
                   platform: bytes[0x143] & 0x80 != 0 ? "gbc" : "gb",
                   cartridgeType: bytes[0x147], ramCode: bytes[0x149])
    }
}
