import CryptoKit
import Foundation

enum EventRewardsNotice {
    nonisolated static func key(for account: String) -> String {
        let hash = SHA256.hash(data: Data(account.utf8)).map { String(format: "%02x", $0) }.joined()
        return "eventRewards.disclaimer.v1." + hash
    }
}

enum RewardProgress {
    case checked(RewardCalendar)
    case claiming(Int)
    case claimed(RewardCalendar)
}

@MainActor
enum RewardBatch {
    // A delayed delivery can arrive during another day's refresh. Only link
    // items whose own title identifies both this event and the selected day.
    nonisolated static func matchedDay(title: String) -> Int? {
        let words = title.lowercased().split { !$0.isLetter && !$0.isNumber }
        guard words.contains("luminalia"), words.contains("2956"),
              let index = words.firstIndex(of: "day"), index + 1 < words.count else { return nil }
        return Int(words[index + 1])
    }

    nonisolated static func uniquePackages(_ packages: [HangarPackage]) -> [Int: HangarPackage] {
        let rewards = packages.filter { $0.title.localizedCaseInsensitiveContains("Luminalia") }
        return Dictionary(grouping: rewards) { matchedDay(title: $0.title) ?? 0 }
            .filter { (1...13).contains($0.key) }
            .compactMapValues { $0.count == 1 ? $0.first : nil }
    }

    // Freeze the confirmed selection. Recheck availability immediately before each click.
    static func run(
        days: [Int], canContinue: () -> Bool,
        read: () async throws -> RewardCalendar,
        submit: (Int) async throws -> RewardCalendar,
        update: (RewardProgress) -> Void
    ) async throws {
        guard days.allSatisfy((1...13).contains) else { throw RewardError.calendar }
        for day in Set(days).sorted() {
            try Task.checkCancellation()
            guard canContinue() else { return }
            let current = try await read()
            update(.checked(current))
            guard current[day] == .enabled else { continue }
            guard !current.states.contains(.loading) else { throw RewardError.calendar }
            try Task.checkCancellation()
            guard canContinue() else { return }
            update(.claiming(day))
            let result = try await submit(day)
            guard result[day] == .redeemed else { throw RewardError.uncertain }
            update(.claimed(result))
        }
    }
}
