import XCTest
@testable import DailyLevels

final class ActiveFocusMarkerTests: XCTestCase {
    private func defaults() throws -> (UserDefaults, String) {
        let suiteName = "ActiveFocusMarkerTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        return (defaults, suiteName)
    }

    func testSaveRoundTripsOneMarkerPayload() throws {
        let (defaults, suiteName) = try defaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let marker = ActiveFocusMarker(
            startAt: Date(timeIntervalSince1970: 1_700_000_000),
            isLocked: true
        )

        ActiveFocusMarkerStore.save(marker, defaults: defaults)

        XCTAssertEqual(ActiveFocusMarkerStore.load(defaults: defaults), marker)
        XCTAssertNotNil(defaults.data(forKey: ActiveFocusMarkerStore.key))
        XCTAssertNil(defaults.object(forKey: ActiveFocusMarkerStore.legacyStartKey))
        XCTAssertNil(defaults.object(forKey: ActiveFocusMarkerStore.legacyLockedKey))
    }

    func testInvalidSaveClearsEarlierMarkerInsteadOfLeavingStaleRecoveryState() throws {
        let (defaults, suiteName) = try defaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let valid = ActiveFocusMarker(
            startAt: Date(timeIntervalSince1970: 1_700_000_000),
            isLocked: true
        )

        for invalidTime in [Double.nan, .infinity, -.infinity] {
            ActiveFocusMarkerStore.save(valid, defaults: defaults)

            ActiveFocusMarkerStore.save(
                ActiveFocusMarker(
                    startAt: Date(timeIntervalSinceReferenceDate: invalidTime),
                    isLocked: true
                ),
                defaults: defaults
            )

            XCTAssertNil(ActiveFocusMarkerStore.load(defaults: defaults))
            XCTAssertNil(defaults.object(forKey: ActiveFocusMarkerStore.key))
        }
    }

    func testValidCurrentMarkerRemovesStaleLegacyValues() throws {
        let (defaults, suiteName) = try defaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let marker = ActiveFocusMarker(
            startAt: Date(timeIntervalSince1970: 1_700_000_000),
            isLocked: true
        )
        ActiveFocusMarkerStore.save(marker, defaults: defaults)
        defaults.set(
            marker.startAt.addingTimeInterval(-60),
            forKey: ActiveFocusMarkerStore.legacyStartKey
        )
        defaults.set(false, forKey: ActiveFocusMarkerStore.legacyLockedKey)

        XCTAssertEqual(ActiveFocusMarkerStore.load(defaults: defaults), marker)
        XCTAssertNil(defaults.object(forKey: ActiveFocusMarkerStore.legacyStartKey))
        XCTAssertNil(defaults.object(forKey: ActiveFocusMarkerStore.legacyLockedKey))
    }

    func testClearRemovesCurrentAndLegacyMarkerValues() throws {
        let (defaults, suiteName) = try defaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let startAt = Date(timeIntervalSince1970: 1_700_000_000)
        ActiveFocusMarkerStore.save(
            ActiveFocusMarker(startAt: startAt, isLocked: false),
            defaults: defaults
        )
        defaults.set(startAt, forKey: ActiveFocusMarkerStore.legacyStartKey)
        defaults.set(true, forKey: ActiveFocusMarkerStore.legacyLockedKey)

        ActiveFocusMarkerStore.clear(defaults: defaults)

        XCTAssertNil(defaults.object(forKey: ActiveFocusMarkerStore.key))
        XCTAssertNil(defaults.object(forKey: ActiveFocusMarkerStore.legacyStartKey))
        XCTAssertNil(defaults.object(forKey: ActiveFocusMarkerStore.legacyLockedKey))
    }

    func testLoadMigratesLegacyLockedMarker() throws {
        let (defaults, suiteName) = try defaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let startAt = Date(timeIntervalSince1970: 1_700_000_000)
        defaults.set(startAt, forKey: ActiveFocusMarkerStore.legacyStartKey)
        defaults.set(true, forKey: ActiveFocusMarkerStore.legacyLockedKey)

        let marker = ActiveFocusMarkerStore.load(defaults: defaults)

        XCTAssertEqual(marker, ActiveFocusMarker(startAt: startAt, isLocked: true))
        XCTAssertNotNil(defaults.data(forKey: ActiveFocusMarkerStore.key))
        XCTAssertNil(defaults.object(forKey: ActiveFocusMarkerStore.legacyStartKey))
        XCTAssertNil(defaults.object(forKey: ActiveFocusMarkerStore.legacyLockedKey))
    }

    func testLoadMigratesLegacyUnlockedMarkerWithoutPromotingIt() throws {
        let (defaults, suiteName) = try defaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let startAt = Date(timeIntervalSince1970: 1_700_000_000)
        defaults.set(startAt, forKey: ActiveFocusMarkerStore.legacyStartKey)
        defaults.set(false, forKey: ActiveFocusMarkerStore.legacyLockedKey)

        let marker = ActiveFocusMarkerStore.load(defaults: defaults)

        XCTAssertEqual(marker, ActiveFocusMarker(startAt: startAt, isLocked: false))
        XCTAssertFalse(try XCTUnwrap(marker).isLocked)
        XCTAssertNotNil(defaults.data(forKey: ActiveFocusMarkerStore.key))
        XCTAssertNil(defaults.object(forKey: ActiveFocusMarkerStore.legacyStartKey))
        XCTAssertNil(defaults.object(forKey: ActiveFocusMarkerStore.legacyLockedKey))
    }

    func testLoadRemovesNonfiniteLegacyMarkers() throws {
        let (defaults, suiteName) = try defaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        for invalidTime in [Double.nan, .infinity, -.infinity] {
            defaults.set(
                Date(timeIntervalSinceReferenceDate: invalidTime),
                forKey: ActiveFocusMarkerStore.legacyStartKey
            )
            defaults.set(true, forKey: ActiveFocusMarkerStore.legacyLockedKey)

            XCTAssertNil(ActiveFocusMarkerStore.load(defaults: defaults))
            XCTAssertNil(defaults.object(forKey: ActiveFocusMarkerStore.key))
            XCTAssertNil(defaults.object(forKey: ActiveFocusMarkerStore.legacyStartKey))
            XCTAssertNil(defaults.object(forKey: ActiveFocusMarkerStore.legacyLockedKey))
        }
    }

    func testMalformedCurrentPayloadFallsBackToLegacyMarker() throws {
        let (defaults, suiteName) = try defaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let startAt = Date(timeIntervalSince1970: 1_700_000_000)
        defaults.set(Data("not-json".utf8), forKey: ActiveFocusMarkerStore.key)
        defaults.set(startAt, forKey: ActiveFocusMarkerStore.legacyStartKey)
        defaults.set(true, forKey: ActiveFocusMarkerStore.legacyLockedKey)

        let marker = ActiveFocusMarkerStore.load(defaults: defaults)
        let rewrittenData = try XCTUnwrap(defaults.data(forKey: ActiveFocusMarkerStore.key))
        let rewritten = try JSONDecoder().decode(ActiveFocusMarker.self, from: rewrittenData)

        XCTAssertEqual(marker, ActiveFocusMarker(startAt: startAt, isLocked: true))
        XCTAssertEqual(rewritten, marker)
        XCTAssertNil(defaults.object(forKey: ActiveFocusMarkerStore.legacyStartKey))
        XCTAssertNil(defaults.object(forKey: ActiveFocusMarkerStore.legacyLockedKey))
    }

    func testMalformedCurrentPayloadWithoutLegacyMarkerIsRemoved() throws {
        let (defaults, suiteName) = try defaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(Data("not-json".utf8), forKey: ActiveFocusMarkerStore.key)

        let marker = ActiveFocusMarkerStore.load(defaults: defaults)

        XCTAssertNil(marker)
        XCTAssertNil(defaults.object(forKey: ActiveFocusMarkerStore.key))
    }

    func testWrongTypeCurrentPayloadIsRemoved() throws {
        let (defaults, suiteName) = try defaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("not-marker-data", forKey: ActiveFocusMarkerStore.key)

        let marker = ActiveFocusMarkerStore.load(defaults: defaults)

        XCTAssertNil(marker)
        XCTAssertNil(defaults.object(forKey: ActiveFocusMarkerStore.key))
    }
}
