import Foundation

enum EventRewardsNotice {
    nonisolated static func key(for account: String) -> String {
        "eventRewards.disclaimer.v1." + UserSession.storageHash(for: account)
    }
}

/// Records only confirmed days. This is never a source of claim eligibility.
struct RewardHistory {
    let defaults: UserDefaults
    private let key = "eventRewards.claimedDays.v1"
    private var records: [String: [String: [Int]]] {
        get { defaults.dictionary(forKey: key) as? [String: [String: [Int]]] ?? [:] }
        nonmutating set { defaults.set(newValue, forKey: key) }
    }

    func days(for account: String, event: RewardEvent) -> Set<Int> {
        let days = records[UserSession.storageHash(for: account)]?[event.id] ?? []
        return Set(days.filter(event.days.contains))
    }

    func record(_ calendar: RewardCalendar, for account: String, event: RewardEvent) {
        guard calendar.states.count == event.giftCount else { return }
        let saved = days(for: account, event: event)
        let confirmed = saved.union(event.days.filter { calendar[$0] == .redeemed })
        guard confirmed != saved else { return }
        records[UserSession.storageHash(for: account), default: [:]][event.id] = confirmed.sorted()
    }

    func remove(account: String) { records[UserSession.storageHash(for: account)] = nil }
    func clear() { defaults.removeObject(forKey: key) }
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
    nonisolated static func matchedDay(title: String, event: RewardEvent = .luminalia) -> Int? {
        guard title.range(of: "day", options: .caseInsensitive) != nil else { return nil }
        let words = title.lowercased().split { !$0.isLetter && !$0.isNumber }
        let titleWords = event.title.lowercased().split(separator: " ")
        guard let index = words.firstIndex(of: "day"), index + 1 < words.count,
              words[..<index].suffix(titleWords.count).elementsEqual(titleWords),
              let day = Int(words[index + 1]), event.days.contains(day) else { return nil }
        return day
    }

    nonisolated static func packagesByDay(_ packages: [HangarPackage], event: RewardEvent) -> [Int: [HangarPackage]] {
        var result: [Int: [HangarPackage]] = [:]
        for package in packages {
            if let day = matchedDay(title: package.title, event: event) {
                result[day, default: []].append(package)
            }
        }
        return result
    }

    nonisolated static func uniquePackages(_ packages: [HangarPackage], event: RewardEvent = .luminalia) -> [Int: HangarPackage] {
        packagesByDay(packages, event: event).compactMapValues { $0.count == 1 ? $0.first : nil }
    }

    // Freeze the confirmed selection. Recheck availability immediately before each click.
    static func run(
        days: [Int], event: RewardEvent = .luminalia, canContinue: () -> Bool,
        read: () async throws -> RewardCalendar,
        submit: (Int) async throws -> RewardCalendar,
        update: (RewardProgress) -> Void
    ) async throws {
        guard days.allSatisfy(event.days.contains) else { throw RewardError.calendar }
        for day in Set(days).sorted() {
            try Task.checkCancellation()
            guard event.isActive(at: .now) else { throw RewardError.inactive }
            guard canContinue() else { return }
            let current = try await read()
            guard current.states.count == event.giftCount else { throw RewardError.calendar }
            update(.checked(current))
            guard current[day] == .enabled else { continue }
            guard !current.states.contains(.loading) else { throw RewardError.calendar }
            try Task.checkCancellation()
            guard event.isActive(at: .now) else { throw RewardError.inactive }
            guard canContinue() else { return }
            update(.claiming(day))
            let result = try await submit(day)
            guard result.states.count == event.giftCount, result[day] == .redeemed else { throw RewardError.uncertain }
            update(.claimed(result))
        }
    }
}
