import XCTest
@testable import GlossaCore

final class GlossaCoreTests: XCTestCase {
    func testVersionIsNotEmpty() {
        XCTAssertFalse(GlossaCoreVersion.current.isEmpty)
    }
}
