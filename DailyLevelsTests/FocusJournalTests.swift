import SwiftData
import XCTest
@testable import DailyLevels

@MainActor
final class FocusJournalTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func defaults() throws -> (UserDefaults, String) {
        let suiteName = "FocusJournalTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        return (defaults, suiteName)
    }

    private func storeJournal(
        _ records: [PendingFocusRecord],
        withMalformedEntryAt index: Int,
        defaults: UserDefaults
    ) throws {
        let encoded = try JSONEncoder().encode(records)
        var objects = try XCTUnwrap(
            JSONSerialization.jsonObject(with: encoded) as? [[String: Any]]
        )
        objects.insert(["id": "not-a-uuid"], at: index)
        defaults.set(
            try JSONSerialization.data(withJSONObject: objects),
            forKey: FocusJournal.key
        )
    }

    func testRecordsSplitAtLocalMidnight() throws {
        let start = try XCTUnwrap(calendar.date(from: DateComponents(
            year: 2026, month: 7, day: 30, hour: 23, minute: 58
        )))
        let ids = [
            UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
            UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        ]
        var index = 0

        let records = FocusJournal.records(
            start: start,
            end: start.addingTimeInterval(5 * 60),
            calendar: calendar,
            makeID: {
                defer { index += 1 }
                return ids[index]
            }
        )

        XCTAssertEqual(records.count, 2)
        XCTAssertEqual(records.map(\.id), ids)
        XCTAssertEqual(records.map(\.durationSeconds), [2 * 60, 3 * 60])
        XCTAssertEqual(records[0].endAt, records[1].startAt)
    }

    func testAppendPreservesEarlierRecordsAndDeduplicatesRetries() throws {
        let (defaults, suiteName) = try defaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let first = PendingFocusRecord(
            id: UUID(),
            startAt: start,
            endAt: start.addingTimeInterval(60),
            durationSeconds: 60
        )
        let second = PendingFocusRecord(
            id: UUID(),
            startAt: start.addingTimeInterval(120),
            endAt: start.addingTimeInterval(180),
            durationSeconds: 60
        )

        FocusJournal.append([first], defaults: defaults)
        FocusJournal.append([first, second], defaults: defaults)

        XCTAssertEqual(FocusJournal.load(defaults: defaults), [first, second])
    }

    func testAppendNormalizesDurationAndSkipsInvalidIntervals() throws {
        let (defaults, suiteName) = try defaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let validID = UUID()
        let mismatched = PendingFocusRecord(
            id: validID,
            startAt: start,
            endAt: start.addingTimeInterval(60),
            durationSeconds: 60 * 60
        )
        let reversed = PendingFocusRecord(
            id: UUID(),
            startAt: start,
            endAt: start.addingTimeInterval(-60),
            durationSeconds: 60
        )
        let subsecond = PendingFocusRecord(
            id: UUID(),
            startAt: start,
            endAt: start.addingTimeInterval(0.5),
            durationSeconds: 1
        )

        FocusJournal.append([mismatched, reversed, subsecond], defaults: defaults)

        XCTAssertEqual(FocusJournal.load(defaults: defaults), [
            PendingFocusRecord(
                id: validID,
                startAt: start,
                endAt: start.addingTimeInterval(60),
                durationSeconds: 60
            )
        ])
    }

    func testAppendSkipsRecordLongerThanAnyDailyJournalSlice() throws {
        let (defaults, suiteName) = try defaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let valid = PendingFocusRecord(
            id: UUID(),
            startAt: start,
            endAt: start.addingTimeInterval(60),
            durationSeconds: 60
        )
        let oversized = PendingFocusRecord(
            id: UUID(),
            startAt: start.addingTimeInterval(120),
            endAt: start.addingTimeInterval(
                120 + TimeInterval(FocusJournal.maximumRecordSeconds + 1)
            ),
            durationSeconds: FocusJournal.maximumRecordSeconds + 1
        )

        FocusJournal.append([oversized, valid], defaults: defaults)

        XCTAssertEqual(FocusJournal.load(defaults: defaults), [valid])
    }

    func testClearRemovesPendingRecords() throws {
        let (defaults, suiteName) = try defaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let record = PendingFocusRecord(
            id: UUID(),
            startAt: start,
            endAt: start.addingTimeInterval(60),
            durationSeconds: 60
        )
        FocusJournal.append([record], defaults: defaults)

        FocusJournal.clear(defaults: defaults)

        XCTAssertTrue(FocusJournal.load(defaults: defaults).isEmpty)
        XCTAssertNil(defaults.object(forKey: FocusJournal.key))
    }

    func testMalformedJournalDoesNotCrashRecovery() throws {
        let (defaults, suiteName) = try defaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(Data("not-json".utf8), forKey: FocusJournal.key)

        XCTAssertTrue(FocusJournal.load(defaults: defaults).isEmpty)
        XCTAssertNil(defaults.object(forKey: FocusJournal.key))
    }

    func testWrongTypeJournalIsRemoved() throws {
        let (defaults, suiteName) = try defaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("not-journal-data", forKey: FocusJournal.key)

        XCTAssertTrue(FocusJournal.load(defaults: defaults).isEmpty)
        XCTAssertNil(defaults.object(forKey: FocusJournal.key))
    }

    func testEncodedEmptyJournalIsRemoved() throws {
        let (defaults, suiteName) = try defaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(try JSONEncoder().encode([PendingFocusRecord]()), forKey: FocusJournal.key)

        XCTAssertTrue(FocusJournal.load(defaults: defaults).isEmpty)
        XCTAssertNil(defaults.object(forKey: FocusJournal.key))
    }

    func testJournalWithNoRecoverableRecordsIsRemoved() throws {
        let (defaults, suiteName) = try defaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        try storeJournal([], withMalformedEntryAt: 0, defaults: defaults)

        XCTAssertTrue(FocusJournal.load(defaults: defaults).isEmpty)
        XCTAssertNil(defaults.object(forKey: FocusJournal.key))
    }

    func testJournalWithOutOfRangeIntervalIsRemoved() throws {
        let (defaults, suiteName) = try defaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let record = PendingFocusRecord(
            id: UUID(),
            startAt: start,
            endAt: Date(timeIntervalSinceReferenceDate: TimeInterval(Int.max)),
            durationSeconds: 1
        )
        defaults.set(try JSONEncoder().encode([record]), forKey: FocusJournal.key)

        XCTAssertTrue(FocusJournal.load(defaults: defaults).isEmpty)
        XCTAssertNil(defaults.object(forKey: FocusJournal.key))
    }

    func testLoadSalvagesValidRecordAroundOutOfRangeInterval() throws {
        let (defaults, suiteName) = try defaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let valid = PendingFocusRecord(
            id: UUID(),
            startAt: start,
            endAt: start.addingTimeInterval(60),
            durationSeconds: 60
        )
        let outOfRange = PendingFocusRecord(
            id: UUID(),
            startAt: Date(timeIntervalSinceReferenceDate: 0),
            endAt: Date(timeIntervalSinceReferenceDate: TimeInterval(Int.max)),
            durationSeconds: 1
        )
        defaults.set(try JSONEncoder().encode([outOfRange, valid]), forKey: FocusJournal.key)

        XCTAssertEqual(FocusJournal.load(defaults: defaults), [valid])
        XCTAssertNotNil(defaults.object(forKey: FocusJournal.key))
    }

    func testLoadSalvagesValidRecordAroundOversizedInterval() throws {
        let (defaults, suiteName) = try defaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let valid = PendingFocusRecord(
            id: UUID(),
            startAt: start,
            endAt: start.addingTimeInterval(60),
            durationSeconds: 60
        )
        let oversized = PendingFocusRecord(
            id: UUID(),
            startAt: start.addingTimeInterval(120),
            endAt: start.addingTimeInterval(
                120 + TimeInterval(FocusJournal.maximumRecordSeconds + 1)
            ),
            durationSeconds: FocusJournal.maximumRecordSeconds + 1
        )
        defaults.set(
            try JSONEncoder().encode([oversized, valid]),
            forKey: FocusJournal.key
        )

        XCTAssertEqual(FocusJournal.load(defaults: defaults), [valid])
        XCTAssertNotNil(defaults.object(forKey: FocusJournal.key))
    }

    func testLoadSalvagesValidRecordsAroundMalformedEntry() throws {
        let (defaults, suiteName) = try defaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let records = [
            PendingFocusRecord(
                id: UUID(),
                startAt: start,
                endAt: start.addingTimeInterval(60),
                durationSeconds: 60
            ),
            PendingFocusRecord(
                id: UUID(),
                startAt: start.addingTimeInterval(120),
                endAt: start.addingTimeInterval(180),
                durationSeconds: 60
            )
        ]
        try storeJournal(records, withMalformedEntryAt: 1, defaults: defaults)

        XCTAssertEqual(FocusJournal.load(defaults: defaults), records)
        let repairedData = try XCTUnwrap(defaults.data(forKey: FocusJournal.key))
        XCTAssertEqual(
            try JSONDecoder().decode([PendingFocusRecord].self, from: repairedData),
            records
        )
    }

    func testLoadRepairsMissingAndMalformedDurationsFromTimestamps() throws {
        let (defaults, suiteName) = try defaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let records = [
            PendingFocusRecord(
                id: UUID(),
                startAt: start,
                endAt: start.addingTimeInterval(60),
                durationSeconds: 60
            ),
            PendingFocusRecord(
                id: UUID(),
                startAt: start.addingTimeInterval(120),
                endAt: start.addingTimeInterval(240),
                durationSeconds: 120
            )
        ]
        let encoded = try JSONEncoder().encode(records)
        var objects = try XCTUnwrap(
            JSONSerialization.jsonObject(with: encoded) as? [[String: Any]]
        )
        objects[0].removeValue(forKey: "durationSeconds")
        objects[1]["durationSeconds"] = "damaged"
        defaults.set(
            try JSONSerialization.data(withJSONObject: objects),
            forKey: FocusJournal.key
        )

        XCTAssertEqual(FocusJournal.load(defaults: defaults), records)
        let repairedData = try XCTUnwrap(defaults.data(forKey: FocusJournal.key))
        XCTAssertEqual(
            try JSONDecoder().decode([PendingFocusRecord].self, from: repairedData),
            records
        )
    }

    func testLoadKeepsFirstRecordWhenStoredIDsRepeat() throws {
        let (defaults, suiteName) = try defaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let id = UUID()
        let first = PendingFocusRecord(
            id: id,
            startAt: start,
            endAt: start.addingTimeInterval(60),
            durationSeconds: 60
        )
        let conflictingRetry = PendingFocusRecord(
            id: id,
            startAt: start,
            endAt: start.addingTimeInterval(120),
            durationSeconds: 120
        )
        defaults.set(
            try JSONEncoder().encode([first, conflictingRetry]),
            forKey: FocusJournal.key
        )

        XCTAssertEqual(FocusJournal.load(defaults: defaults), [first])
        let repairedData = try XCTUnwrap(defaults.data(forKey: FocusJournal.key))
        XCTAssertEqual(
            try JSONDecoder().decode([PendingFocusRecord].self, from: repairedData),
            [first]
        )
    }

    func testEngineReplaysValidRecordsFromPartiallyDamagedJournal() throws {
        let (defaults, suiteName) = try defaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: FocusSession.self,
            configurations: configuration
        )
        let launchDate = try XCTUnwrap(calendar.date(from: DateComponents(
            year: 2026, month: 7, day: 31, hour: 10
        )))
        let records = [
            PendingFocusRecord(
                id: UUID(),
                startAt: launchDate.addingTimeInterval(-3 * 60),
                endAt: launchDate.addingTimeInterval(-2 * 60),
                durationSeconds: 60
            ),
            PendingFocusRecord(
                id: UUID(),
                startAt: launchDate.addingTimeInterval(-60),
                endAt: launchDate,
                durationSeconds: 60
            )
        ]
        try storeJournal(records, withMalformedEntryAt: 1, defaults: defaults)

        let engine = FocusEngine(
            context: container.mainContext,
            calendar: calendar,
            defaults: defaults,
            launchDate: launchDate
        )

        let sessions = try container.mainContext.fetch(FetchDescriptor<FocusSession>())
        XCTAssertEqual(Set(sessions.map(\.id)), Set(records.map(\.id)))
        XCTAssertEqual(sessions.map(\.durationSeconds).reduce(0, +), 2 * 60)
        XCTAssertEqual(engine.todaySeconds, 2 * 60)
        XCTAssertTrue(FocusJournal.load(defaults: defaults).isEmpty)
    }

    func testEngineReplaysValidRecordBesideOutOfRangeJournalInterval() throws {
        let (defaults, suiteName) = try defaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: FocusSession.self,
            configurations: configuration
        )
        let launchDate = try XCTUnwrap(calendar.date(from: DateComponents(
            year: 2026, month: 8, day: 5, hour: 10
        )))
        let valid = PendingFocusRecord(
            id: UUID(),
            startAt: launchDate.addingTimeInterval(-60),
            endAt: launchDate,
            durationSeconds: 60
        )
        let outOfRange = PendingFocusRecord(
            id: UUID(),
            startAt: Date(timeIntervalSinceReferenceDate: 0),
            endAt: Date(timeIntervalSinceReferenceDate: TimeInterval(Int.max)),
            durationSeconds: 1
        )
        defaults.set(try JSONEncoder().encode([outOfRange, valid]), forKey: FocusJournal.key)

        let engine = FocusEngine(
            context: container.mainContext,
            calendar: calendar,
            defaults: defaults,
            launchDate: launchDate
        )

        let sessions = try container.mainContext.fetch(FetchDescriptor<FocusSession>())
        XCTAssertEqual(sessions.map(\.id), [valid.id])
        XCTAssertEqual(engine.todaySeconds, 60)
        XCTAssertNil(defaults.object(forKey: FocusJournal.key))
    }

    func testEngineReplaysValidRecordBesideOversizedJournalInterval() throws {
        let (defaults, suiteName) = try defaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: FocusSession.self,
            configurations: configuration
        )
        let launchDate = try XCTUnwrap(calendar.date(from: DateComponents(
            year: 2026, month: 8, day: 5, hour: 10
        )))
        let valid = PendingFocusRecord(
            id: UUID(),
            startAt: launchDate.addingTimeInterval(-60),
            endAt: launchDate,
            durationSeconds: 60
        )
        let oversizedEnd = launchDate.addingTimeInterval(-120)
        let oversized = PendingFocusRecord(
            id: UUID(),
            startAt: oversizedEnd.addingTimeInterval(
                -TimeInterval(FocusJournal.maximumRecordSeconds + 1)
            ),
            endAt: oversizedEnd,
            durationSeconds: FocusJournal.maximumRecordSeconds + 1
        )
        defaults.set(try JSONEncoder().encode([oversized, valid]), forKey: FocusJournal.key)

        let engine = FocusEngine(
            context: container.mainContext,
            calendar: calendar,
            defaults: defaults,
            launchDate: launchDate
        )

        let sessions = try container.mainContext.fetch(FetchDescriptor<FocusSession>())
        XCTAssertEqual(sessions.map(\.id), [valid.id])
        XCTAssertEqual(engine.todaySeconds, 60)
        XCTAssertNil(defaults.object(forKey: FocusJournal.key))
    }

    func testEngineLaunchClearsUnusableJournalWithoutCreatingFocus() throws {
        let (defaults, suiteName) = try defaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: FocusSession.self,
            configurations: configuration
        )
        defaults.set(Data("not-json".utf8), forKey: FocusJournal.key)
        let launchDate = try XCTUnwrap(calendar.date(from: DateComponents(
            year: 2026, month: 8, day: 4, hour: 10
        )))

        let engine = FocusEngine(
            context: container.mainContext,
            calendar: calendar,
            defaults: defaults,
            launchDate: launchDate
        )

        let sessions = try container.mainContext.fetch(FetchDescriptor<FocusSession>())
        XCTAssertTrue(sessions.isEmpty)
        XCTAssertEqual(engine.todaySeconds, 0)
        XCTAssertNil(defaults.object(forKey: FocusJournal.key))
    }

    func testEngineReplaysPendingRecordAndClearsJournal() throws {
        let (defaults, suiteName) = try defaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: FocusSession.self,
            configurations: configuration
        )
        let launchDate = try XCTUnwrap(calendar.date(from: DateComponents(
            year: 2026, month: 7, day: 30, hour: 10
        )))
        let record = PendingFocusRecord(
            id: UUID(),
            startAt: launchDate.addingTimeInterval(-5 * 60),
            endAt: launchDate,
            durationSeconds: 5 * 60
        )
        FocusJournal.append([record], defaults: defaults)

        let engine = FocusEngine(
            context: container.mainContext,
            calendar: calendar,
            defaults: defaults,
            launchDate: launchDate
        )

        let sessions = try container.mainContext.fetch(FetchDescriptor<FocusSession>())
        XCTAssertEqual(sessions.map(\.id), [record.id])
        XCTAssertEqual(engine.todaySeconds, 5 * 60)
        XCTAssertTrue(FocusJournal.load(defaults: defaults).isEmpty)
    }

    func testEngineDoesNotDuplicateJournalRecordAlreadyInSwiftData() throws {
        let (defaults, suiteName) = try defaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: FocusSession.self,
            configurations: configuration
        )
        let launchDate = try XCTUnwrap(calendar.date(from: DateComponents(
            year: 2026, month: 7, day: 30, hour: 10
        )))
        let record = PendingFocusRecord(
            id: UUID(),
            startAt: launchDate.addingTimeInterval(-5 * 60),
            endAt: launchDate,
            durationSeconds: 5 * 60
        )
        container.mainContext.insert(FocusSession(
            id: record.id,
            startAt: record.startAt,
            endAt: record.endAt,
            durationSeconds: record.durationSeconds
        ))
        try container.mainContext.save()
        FocusJournal.append([record], defaults: defaults)

        let engine = FocusEngine(
            context: container.mainContext,
            calendar: calendar,
            defaults: defaults,
            launchDate: launchDate
        )

        let sessions = try container.mainContext.fetch(FetchDescriptor<FocusSession>())
        XCTAssertEqual(sessions.count, 1)
        XCTAssertEqual(engine.todaySeconds, 5 * 60)
        XCTAssertTrue(FocusJournal.load(defaults: defaults).isEmpty)
    }

    func testEngineReplaysMidnightJournalIntoTheCorrectDays() throws {
        let (defaults, suiteName) = try defaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: FocusSession.self,
            configurations: configuration
        )
        let start = try XCTUnwrap(calendar.date(from: DateComponents(
            year: 2026, month: 7, day: 30, hour: 23, minute: 58
        )))
        let launchDate = start.addingTimeInterval(5 * 60)
        let records = FocusJournal.records(
            start: start,
            end: launchDate,
            calendar: calendar
        )
        FocusJournal.append(records, defaults: defaults)

        let engine = FocusEngine(
            context: container.mainContext,
            calendar: calendar,
            defaults: defaults,
            launchDate: launchDate
        )

        let sessions = try container.mainContext.fetch(FetchDescriptor<FocusSession>())
        XCTAssertEqual(sessions.count, 2)
        XCTAssertEqual(sessions.map(\.durationSeconds).reduce(0, +), 5 * 60)
        XCTAssertEqual(engine.completedSecondsByDay.values.reduce(0, +), 5 * 60)
        XCTAssertEqual(engine.todaySeconds, 3 * 60)
        XCTAssertTrue(FocusJournal.load(defaults: defaults).isEmpty)
    }

    func testEngineReplayPreservesPausedGapBetweenCheckpoints() throws {
        let (defaults, suiteName) = try defaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: FocusSession.self,
            configurations: configuration
        )
        let launchDate = try XCTUnwrap(calendar.date(from: DateComponents(
            year: 2026, month: 7, day: 30, hour: 10
        )))
        let firstStart = launchDate.addingTimeInterval(-10 * 60)
        let secondStart = launchDate.addingTimeInterval(-3 * 60)
        let records = [
            PendingFocusRecord(
                id: UUID(),
                startAt: firstStart,
                endAt: firstStart.addingTimeInterval(2 * 60),
                durationSeconds: 2 * 60
            ),
            PendingFocusRecord(
                id: UUID(),
                startAt: secondStart,
                endAt: launchDate,
                durationSeconds: 3 * 60
            )
        ]
        FocusJournal.append(records, defaults: defaults)

        let engine = FocusEngine(
            context: container.mainContext,
            calendar: calendar,
            defaults: defaults,
            launchDate: launchDate
        )

        let descriptor = FetchDescriptor<FocusSession>(
            sortBy: [SortDescriptor(\.startAt)]
        )
        let sessions = try container.mainContext.fetch(descriptor)
        XCTAssertEqual(sessions.count, 2)
        XCTAssertEqual(sessions.map(\.durationSeconds), [2 * 60, 3 * 60])
        XCTAssertEqual(sessions[0].endAt, firstStart.addingTimeInterval(2 * 60))
        XCTAssertEqual(sessions[1].startAt, secondStart)
        XCTAssertEqual(engine.todaySeconds, 5 * 60)
        XCTAssertTrue(FocusJournal.load(defaults: defaults).isEmpty)
    }
}
