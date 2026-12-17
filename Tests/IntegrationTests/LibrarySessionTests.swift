import XCTest
@testable import Cabinet

@MainActor
final class LibrarySessionTests: XCTestCase {
    func testSecondWindowCannotOwnSameLibraryUntilFirstSessionEnds() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        var owner: LibrarySession? = LibrarySession(root: root, usbEnabled: false)
        XCTAssertNotNil(owner?.library)
        owner?.library?.prefs.pinned["orbit"] = "test"
        let duplicate = LibrarySession(root: root, usbEnabled: false)
        XCTAssertNil(duplicate.library)
        XCTAssertTrue(duplicate.failure.contains("Another copy"))
        owner = nil
        let restarted = LibrarySession(root: root, usbEnabled: false)
        XCTAssertEqual(restarted.library?.prefs.pinned["orbit"], "test")
    }
}
