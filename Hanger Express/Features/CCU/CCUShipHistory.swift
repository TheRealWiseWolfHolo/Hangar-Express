import Foundation

/// Only selected catalog keys are saved. Search text and prices stay out of history.
struct CCUShipHistory {
    private static let storageKey = "ccu.recentShips.v1"
    private let defaults: UserDefaults
    private let accountHash: String

    init(defaults: UserDefaults, account: String) {
        self.defaults = defaults
        accountHash = UserSession.storageHash(for: account)
    }

    private var records: [String: [String]] {
        get { defaults.dictionary(forKey: Self.storageKey) as? [String: [String]] ?? [:] }
        nonmutating set { defaults.set(newValue, forKey: Self.storageKey) }
    }

    var keys: [String] { records[accountHash] ?? [] }

    func record(_ key: String) {
        var updated = records
        let previous = updated[accountHash] ?? []
        updated[accountHash] = [key] + previous.filter { $0 != key }.prefix(4)
        records = updated
    }

    func clear() { records[accountHash] = nil }

    static func clearAll(in defaults: UserDefaults) {
        defaults.removeObject(forKey: storageKey)
    }
}
