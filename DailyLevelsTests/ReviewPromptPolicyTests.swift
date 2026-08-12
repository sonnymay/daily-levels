import XCTest
@testable import DailyLevels

final class ReviewPromptPolicyTests: XCTestCase {
    private let firstLaunch = 1_000_000.0
    private let version = "1.1"

    func testOrdinaryLevelUpDoesNotRequestReview() {
        XCTAssertFalse(shouldRequest(classChanged: false, daysLater: 10))
    }

    func testPromotionBeforeThreeDaysDoesNotRequestReview() {
        XCTAssertFalse(shouldRequest(classChanged: true, daysLater: 2.99))
    }

    func testPromotionAtThreeDaysCanRequestReview() {
        XCTAssertTrue(shouldRequest(classChanged: true, daysLater: 3))
    }

    func testSameVersionNeverRequestsTwice() {
        XCTAssertFalse(
            ReviewPromptPolicy.shouldRequest(
                classChanged: true,
                firstLaunchAt: firstLaunch,
                now: firstLaunch + 10 * 86_400,
                currentVersion: version,
                lastReviewVersion: version
            )
        )
    }

    func testNewVersionCanRequestAfterAnOlderVersion() {
        XCTAssertTrue(
            ReviewPromptPolicy.shouldRequest(
                classChanged: true,
                firstLaunchAt: firstLaunch,
                now: firstLaunch + 10 * 86_400,
                currentVersion: version,
                lastReviewVersion: "1.0"
            )
        )
    }

    func testInvalidOrFutureLaunchDateFailsClosed() {
        XCTAssertFalse(
            ReviewPromptPolicy.shouldRequest(
                classChanged: true,
                firstLaunchAt: 0,
                now: firstLaunch,
                currentVersion: version,
                lastReviewVersion: ""
            )
        )
        XCTAssertFalse(
            ReviewPromptPolicy.shouldRequest(
                classChanged: true,
                firstLaunchAt: firstLaunch + 1,
                now: firstLaunch,
                currentVersion: version,
                lastReviewVersion: ""
            )
        )
    }

    func testNonfiniteUsageClocksFailClosed() {
        for invalid in [Double.nan, .infinity, -.infinity] {
            XCTAssertFalse(
                ReviewPromptPolicy.shouldRequest(
                    classChanged: true,
                    firstLaunchAt: invalid,
                    now: firstLaunch + 10 * 86_400,
                    currentVersion: version,
                    lastReviewVersion: ""
                )
            )
            XCTAssertFalse(
                ReviewPromptPolicy.shouldRequest(
                    classChanged: true,
                    firstLaunchAt: firstLaunch,
                    now: invalid,
                    currentVersion: version,
                    lastReviewVersion: ""
                )
            )
        }
    }

    func testFirstLaunchNormalizationPreservesValidStoredDate() {
        XCTAssertEqual(
            ReviewPromptPolicy.normalizedFirstLaunchAt(firstLaunch, now: firstLaunch + 100),
            firstLaunch
        )
    }

    func testFirstLaunchNormalizationRepairsInvalidAndFutureDates() {
        let now = firstLaunch + 100
        for invalid in [0, -1, Double.nan, .infinity, -.infinity, now + 1] {
            XCTAssertEqual(
                ReviewPromptPolicy.normalizedFirstLaunchAt(invalid, now: now),
                now
            )
        }
    }

    func testFirstLaunchNormalizationFailsClosedForInvalidCurrentClock() {
        for invalidNow in [0, -1, Double.nan, .infinity, -.infinity] {
            XCTAssertEqual(
                ReviewPromptPolicy.normalizedFirstLaunchAt(firstLaunch, now: invalidNow),
                0
            )
        }
    }

    private func shouldRequest(classChanged: Bool, daysLater: Double) -> Bool {
        ReviewPromptPolicy.shouldRequest(
            classChanged: classChanged,
            firstLaunchAt: firstLaunch,
            now: firstLaunch + daysLater * 86_400,
            currentVersion: version,
            lastReviewVersion: ""
        )
    }
}
