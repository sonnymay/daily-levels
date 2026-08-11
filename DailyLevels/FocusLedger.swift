//
//  FocusLedger.swift
//  Daily Levels
//
//  Pure aggregation for completed focus time. Keeping this out of FocusEngine
//  lets trust-sensitive date math be unit-tested without SwiftData or UI state.
//

import Foundation

struct FocusSegment: Equatable {
    let startAt: Date
    let durationSeconds: Int
}

enum FocusLedger {
    /// Real records are split at midnight. This generous ceiling keeps legacy data readable while
    /// preventing a corrupt interval from expanding into an impractically large daily ledger.
    static let maximumSegmentSeconds = 366 * 24 * 60 * 60

    static func secondsByDay(segments: [FocusSegment],
                             calendar: Calendar = .current) -> [Date: Int] {
        var secondsByDay: [Date: Int] = [:]
        for interval in mergedIntervals(from: segments) {
            for slice in DateUtils.splitAtMidnights(
                start: interval.start,
                end: interval.end,
                calendar: calendar
            ) {
                let day = calendar.startOfDay(for: slice.start)
                let roundedSeconds = slice.end.timeIntervalSince(slice.start).rounded()
                guard roundedSeconds.isFinite,
                      roundedSeconds >= 0,
                      roundedSeconds < TimeInterval(Int.max)
                else { continue }
                secondsByDay[day] = FocusSeconds.adding(
                    secondsByDay[day, default: 0],
                    Int(roundedSeconds)
                )
            }
        }
        return secondsByDay
    }

    /// SwiftData recovery is designed to be idempotent, but treating persisted intervals as a
    /// union makes the ledger resilient to duplicate or partially overlapping legacy rows too.
    private static func mergedIntervals(from segments: [FocusSegment]) -> [DateInterval] {
        let sorted = segments.compactMap { segment -> DateInterval? in
            guard segment.startAt.timeIntervalSinceReferenceDate.isFinite,
                  segment.durationSeconds > 0,
                  segment.durationSeconds <= maximumSegmentSeconds else { return nil }
            let end = segment.startAt.addingTimeInterval(TimeInterval(segment.durationSeconds))
            guard end.timeIntervalSinceReferenceDate.isFinite,
                  end > segment.startAt else { return nil }
            return DateInterval(start: segment.startAt, end: end)
        }.sorted { lhs, rhs in
            lhs.start == rhs.start ? lhs.end < rhs.end : lhs.start < rhs.start
        }

        guard var current = sorted.first else { return [] }
        var merged: [DateInterval] = []
        for interval in sorted.dropFirst() {
            if interval.start <= current.end {
                current = DateInterval(start: current.start, end: max(current.end, interval.end))
            } else {
                merged.append(current)
                current = interval
            }
        }
        merged.append(current)
        return merged
    }
}
