import XCTest
@testable import PulseBarCore

final class UpdateCheckerTests: XCTestCase {
    func testSemanticVersionComparison() {
        XCTAssertTrue(UpdateChecker.isVersion("1.2.0", newerThan: "1.1.0"))
        XCTAssertTrue(UpdateChecker.isVersion("v1.2.0", newerThan: "1.1.9"))
        XCTAssertTrue(UpdateChecker.isVersion("2.0.0", newerThan: "1.9.9"))
        XCTAssertTrue(UpdateChecker.isVersion("1.10.0", newerThan: "1.2.0"))
        XCTAssertTrue(UpdateChecker.isVersion("1.2.1", newerThan: "1.2.0"))

        XCTAssertFalse(UpdateChecker.isVersion("1.2.0", newerThan: "1.2.0"))
        XCTAssertFalse(UpdateChecker.isVersion("v1.2.0", newerThan: "1.2.0"))
        XCTAssertFalse(UpdateChecker.isVersion("1.1.0", newerThan: "1.2.0"))
        XCTAssertFalse(UpdateChecker.isVersion("0.9.9", newerThan: "1.0.0"))
        XCTAssertFalse(UpdateChecker.isVersion("1.2.0-beta.1", newerThan: "1.2.0"))
    }
}
