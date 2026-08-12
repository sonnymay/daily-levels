//
//  ReviewPromptPolicy.swift
//  Daily Levels
//
//  Pure policy for the app's deliberately rare review request.
//

import Foundation

enum ReviewPromptPolicy {
    static let minimumUsageDays = 3.0

    static func normalizedFirstLaunchAt(_ storedValue: TimeInterval,
                                        now: TimeInterval) -> TimeInterval {
        guard now.isFinite, now > 0 else { return 0 }
        guard storedValue.isFinite,
              storedValue > 0,
              storedValue <= now else {
            return now
        }
        return storedValue
    }

    static func shouldRequest(classChanged: Bool,
                              firstLaunchAt: TimeInterval,
                              now: TimeInterval,
                              currentVersion: String,
                              lastReviewVersion: String) -> Bool {
        guard classChanged,
              firstLaunchAt.isFinite,
              now.isFinite,
              firstLaunchAt > 0,
              now >= firstLaunchAt,
              !currentVersion.isEmpty,
              currentVersion != lastReviewVersion else {
            return false
        }
        return now - firstLaunchAt >= minimumUsageDays * 86_400
    }
}
