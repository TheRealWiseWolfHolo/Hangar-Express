import CryptoKit
import Foundation

nonisolated struct StoredSessionsSnapshot: Hashable, Sendable {
    let activeSession: UserSession?
    let savedSessions: [UserSession]

    static let empty = StoredSessionsSnapshot(activeSession: nil, savedSessions: [])
}

nonisolated struct StoredSessionsPayload: Hashable, Sendable, Codable {
    static let maxSavedSessionCount = ProSubscriptionConfiguration.proSavedAccountLimit

    let activeSessionID: UserSession.ID?
    let sessions: [UserSession]

    var snapshot: StoredSessionsSnapshot {
        let orderedSessions = sessions.sorted { lhs, rhs in
            if lhs.id == activeSessionID {
                return true
            }

            if rhs.id == activeSessionID {
                return false
            }

            if lhs.createdAt != rhs.createdAt {
                return lhs.createdAt > rhs.createdAt
            }

            return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
        }

        let activeSession = orderedSessions.first { $0.id == activeSessionID } ?? orderedSessions.first
        return StoredSessionsSnapshot(activeSession: activeSession, savedSessions: orderedSessions)
    }

    init(activeSessionID: UserSession.ID?, sessions: [UserSession]) {
        let deduplicatedSessions = Self.limitedSessions(Self.deduplicatedSessions(sessions))
        let resolvedActiveSessionID: UserSession.ID?

        if deduplicatedSessions.contains(where: { $0.id == activeSessionID }) {
            resolvedActiveSessionID = activeSessionID
        } else {
            resolvedActiveSessionID = deduplicatedSessions.first?.id
        }

        self.activeSessionID = resolvedActiveSessionID
        self.sessions = deduplicatedSessions
    }

    func saving(_ session: UserSession, makeActive: Bool = true) -> StoredSessionsPayload {
        var updatedSessions = sessions.filter {
            $0.id != session.id && $0.accountKey != session.accountKey
        }
        updatedSessions.append(session)

        return StoredSessionsPayload(
            activeSessionID: makeActive ? session.id : activeSessionID,
            sessions: updatedSessions
        )
    }

    func selecting(id: UserSession.ID) -> StoredSessionsPayload {
        StoredSessionsPayload(activeSessionID: id, sessions: sessions)
    }

    func deleting(id: UserSession.ID) -> StoredSessionsPayload {
        let updatedSessions = sessions.filter { $0.id != id }
        let nextActiveSessionID: UserSession.ID?

        if activeSessionID == id {
            nextActiveSessionID = updatedSessions.max { lhs, rhs in
                lhs.createdAt < rhs.createdAt
            }?.id
        } else {
            nextActiveSessionID = activeSessionID
        }

        return StoredSessionsPayload(activeSessionID: nextActiveSessionID, sessions: updatedSessions)
    }

    static let empty = StoredSessionsPayload(activeSessionID: nil, sessions: [])

    private static func deduplicatedSessions(_ sessions: [UserSession]) -> [UserSession] {
        var uniqueByAccountKey: [String: UserSession] = [:]

        for session in sessions {
            uniqueByAccountKey[session.accountKey] = session
        }

        return Array(uniqueByAccountKey.values)
    }

    private static func limitedSessions(_ sessions: [UserSession]) -> [UserSession] {
        guard sessions.count > maxSavedSessionCount else {
            return sessions
        }

        return Array(
            sessions
                .sorted {
                    if $0.createdAt != $1.createdAt {
                        return $0.createdAt > $1.createdAt
                    }

                    return $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
                }
                .prefix(maxSavedSessionCount)
        )
    }
}

nonisolated struct UserSession: Hashable, Sendable, Codable, Identifiable {
    let id: UUID

    enum AccessLevel: String, Hashable, Sendable, Codable {
        case full
        case readOnly = "read_only"

        var isReadOnly: Bool { self == .readOnly }
    }

    enum AuthMode: String, Hashable, Sendable, Codable {
        case rsiNativeLogin = "RSI Login"
        case importedCookies = "Imported cookies"
        case developerPreview = "Demo data"

        var displayTitle: String {
            AppLocalizer.string(rawValue)
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            let rawValue = try container.decode(String.self)

            self = AuthMode(rawValue: rawValue) ?? .rsiNativeLogin
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(rawValue)
        }
    }

    let handle: String
    let displayName: String
    let email: String
    let authMode: AuthMode
    let accessLevel: AccessLevel
    let notes: String
    let avatarURL: URL?
    let credentials: AccountCredentials?
    let cookies: [SessionCookie]
    let createdAt: Date

    var hasStoredCredentials: Bool {
        accessLevel == .full && credentials != nil
    }

    var isReadOnly: Bool { accessLevel.isReadOnly }

    static func storageHash(for account: String) -> String {
        SHA256.hash(data: Data(account.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    var accountKey: String {
        if let loginIdentifier = credentials?.loginIdentifier.normalizedAccountKeyComponent {
            return "login:\(loginIdentifier)"
        }

        if let email = email.normalizedAccountKeyComponent {
            return "email:\(email)"
        }

        if let handle = handle.normalizedAccountKeyComponent {
            return "handle:\(handle)"
        }

        return "session:\(id.uuidString.lowercased())"
    }

    static let preview = UserSession(
        handle: "WiseWolfHolo",
        displayName: "WiseWolfHolo",
        email: "preview@hangerexpress.invalid",
        authMode: .developerPreview,
        accessLevel: .full,
        notes: "Uses local sample data while the live RSI integration is being built.",
        avatarURL: nil,
        credentials: nil,
        cookies: [],
        createdAt: .now
    )

    init(
        id: UUID = UUID(),
        handle: String,
        displayName: String,
        email: String,
        authMode: AuthMode,
        accessLevel: AccessLevel = .full,
        notes: String,
        avatarURL: URL? = nil,
        credentials: AccountCredentials?,
        cookies: [SessionCookie],
        createdAt: Date
    ) {
        self.id = id
        self.handle = handle
        self.displayName = displayName
        self.email = email
        self.authMode = authMode
        self.accessLevel = accessLevel
        self.notes = notes
        self.avatarURL = avatarURL
        self.credentials = credentials
        self.cookies = cookies
        self.createdAt = createdAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case handle
        case displayName
        case email
        case authMode
        case accessLevel
        case notes
        case avatarURL
        case credentials
        case cookies
        case createdAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        handle = try container.decode(String.self, forKey: .handle)
        displayName = try container.decodeIfPresent(String.self, forKey: .displayName) ?? handle
        email = try container.decodeIfPresent(String.self, forKey: .email) ?? ""
        authMode = try container.decodeIfPresent(AuthMode.self, forKey: .authMode) ?? .rsiNativeLogin
        accessLevel = try container.decodeIfPresent(AccessLevel.self, forKey: .accessLevel) ?? .full
        notes = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""
        avatarURL = try container.decodeIfPresent(URL.self, forKey: .avatarURL)
        credentials = try container.decodeIfPresent(AccountCredentials.self, forKey: .credentials)
        cookies = try container.decodeIfPresent([SessionCookie].self, forKey: .cookies) ?? []
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? .now
    }

    func clearingCookies(notes: String? = nil) -> UserSession {
        UserSession(
            id: id,
            handle: handle,
            displayName: displayName,
            email: email,
            authMode: authMode,
            accessLevel: accessLevel,
            notes: notes ?? self.notes,
            avatarURL: avatarURL,
            credentials: credentials,
            cookies: [],
            createdAt: createdAt
        )
    }

    func updatingCookies(_ cookies: [SessionCookie], notes: String? = nil) -> UserSession {
        UserSession(
            id: id,
            handle: handle,
            displayName: displayName,
            email: email,
            authMode: authMode,
            accessLevel: accessLevel,
            notes: notes ?? self.notes,
            avatarURL: avatarURL,
            credentials: credentials,
            cookies: cookies,
            createdAt: createdAt
        )
    }

    func updatingProfile(handle: String, displayName: String, avatarURL: URL?) -> UserSession {
        UserSession(
            id: id,
            handle: handle,
            displayName: displayName,
            email: email,
            authMode: authMode,
            accessLevel: accessLevel,
            notes: notes,
            avatarURL: avatarURL ?? self.avatarURL,
            credentials: credentials,
            cookies: cookies,
            createdAt: createdAt
        )
    }
}

nonisolated struct AccountCredentials: Hashable, Sendable, Codable {
    let loginIdentifier: String
    let password: String

    private enum CodingKeys: String, CodingKey {
        case loginIdentifier
        case password
    }

    init(loginIdentifier: String, password: String) {
        self.loginIdentifier = loginIdentifier
        self.password = password
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        loginIdentifier = try container.decode(String.self, forKey: .loginIdentifier)
        password = try container.decode(String.self, forKey: .password)
    }
}

nonisolated struct SessionCookie: Hashable, Sendable, Codable {
    let name: String
    let value: String
    let domain: String
    let path: String
    let expiresAt: Date?
    let isSecure: Bool
    let isHTTPOnly: Bool
    let version: Int

    init(_ cookie: HTTPCookie) {
        name = cookie.name
        value = cookie.value
        domain = cookie.domain
        path = cookie.path
        expiresAt = cookie.expiresDate
        isSecure = cookie.isSecure
        isHTTPOnly = cookie.isHTTPOnly
        version = cookie.version
    }

    var httpCookie: HTTPCookie? {
        var properties: [HTTPCookiePropertyKey: Any] = [
            .name: name,
            .value: value,
            .domain: domain,
            .path: path
        ]

        if let expiresAt {
            properties[.expires] = expiresAt
        }

        if isSecure {
            properties[.secure] = "TRUE"
        }

        if isHTTPOnly {
            properties[HTTPCookiePropertyKey("HttpOnly")] = "TRUE"
        }

        properties[.version] = version
        return HTTPCookie(properties: properties)
    }

    private enum CodingKeys: String, CodingKey {
        case name
        case value
        case domain
        case path
        case expiresAt
        case isSecure
        case isHTTPOnly
        case version
    }

    init(
        name: String,
        value: String,
        domain: String,
        path: String,
        expiresAt: Date?,
        isSecure: Bool,
        isHTTPOnly: Bool,
        version: Int
    ) {
        self.name = name
        self.value = value
        self.domain = domain
        self.path = path
        self.expiresAt = expiresAt
        self.isSecure = isSecure
        self.isHTTPOnly = isHTTPOnly
        self.version = version
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        name = try container.decode(String.self, forKey: .name)
        value = try container.decode(String.self, forKey: .value)
        domain = try container.decode(String.self, forKey: .domain)
        path = try container.decodeIfPresent(String.self, forKey: .path) ?? "/"
        expiresAt = try container.decodeIfPresent(Date.self, forKey: .expiresAt)
        isSecure = try container.decodeIfPresent(Bool.self, forKey: .isSecure) ?? true
        isHTTPOnly = try container.decodeIfPresent(Bool.self, forKey: .isHTTPOnly) ?? true
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 0
    }
}

nonisolated enum RSISessionCookieSet {
    static func merging(
        savedCookies: [SessionCookie],
        refreshedCookies: [SessionCookie],
        now: Date = .now
    ) -> [SessionCookie] {
        var cookiesByKey: [String: SessionCookie] = [:]

        for cookie in savedCookies where RSISecurityPolicy.accepts(cookie, now: now) {
            cookiesByKey[key(for: cookie)] = cookie
        }
        for cookie in refreshedCookies {
            guard RSISecurityPolicy.isTrustedCookieDomain(cookie.domain) else { continue }
            let storageKey = key(for: cookie)
            if cookie.value.isEmpty || (cookie.expiresAt.map { $0 <= now } ?? false) {
                cookiesByKey.removeValue(forKey: storageKey)
            } else if RSISecurityPolicy.accepts(cookie, now: now) {
                cookiesByKey[storageKey] = cookie
            }
        }

        return cookiesByKey.values.sorted { lhs, rhs in
            key(for: lhs) < key(for: rhs)
        }
    }

    private static func key(for cookie: SessionCookie) -> String {
        let domain = cookie.domain
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
            .lowercased()
        let path = cookie.path.isEmpty ? "/" : cookie.path
        return "\(domain)|\(path)|\(cookie.name.lowercased())"
    }
}

nonisolated enum RSIProfileHandleResolver {
    static func profileHandle(snapshotHandle: String?, session: UserSession?) -> String? {
        resolve(from: [snapshotHandle, session?.handle, session?.displayName])
    }

    static func resolve(from candidates: [String?]) -> String? {
        candidates.compactMap(normalizedHandle).first
    }

    static func normalizedHandle(_ candidate: String?) -> String? {
        guard let candidate else {
            return nil
        }

        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.contains("@"),
              trimmed.range(of: #"^[A-Za-z0-9][A-Za-z0-9._-]*$"#, options: .regularExpression) != nil,
              trimmed.caseInsensitiveCompare("RSI Account") != .orderedSame else {
            return nil
        }

        return trimmed
    }
}

nonisolated enum TrustedDeviceDuration: String, CaseIterable, Identifiable, Hashable, Sendable, Codable {
    case session
    case day
    case week
    case month
    case year

    var id: String {
        rawValue
    }

    var displayName: String {
        switch self {
        case .session:
            return AppLocalizer.string("This session")
        case .day:
            return AppLocalizer.string("1 day")
        case .week:
            return AppLocalizer.string("1 week")
        case .month:
            return AppLocalizer.string("1 month")
        case .year:
            return AppLocalizer.string("1 year")
        }
    }
}

nonisolated struct HangarSnapshot: Hashable, Sendable, Codable {
    let accountHandle: String
    let accountDisplayName: String?
    let lastSyncedAt: Date
    let avatarURL: URL?
    let primaryOrganization: AccountOrganization?
    let didRefreshPrimaryOrganization: Bool
    let storeCreditUSD: Decimal?
    let totalSpendUSD: Decimal?
    let packages: [HangarPackage]
    let fleet: [FleetShip]
    let buyback: [BuybackPledge]
    let hangarLogs: [HangarLogEntry]
    let referralStats: ReferralStats
    let gameAccess: RSIGameAccessSummary?
    let sections: SnapshotSectionStates

    init(
        accountHandle: String,
        accountDisplayName: String? = nil,
        lastSyncedAt: Date,
        avatarURL: URL? = nil,
        primaryOrganization: AccountOrganization? = nil,
        didRefreshPrimaryOrganization: Bool = false,
        storeCreditUSD: Decimal?,
        totalSpendUSD: Decimal? = nil,
        packages: [HangarPackage],
        fleet: [FleetShip],
        buyback: [BuybackPledge],
        hangarLogs: [HangarLogEntry] = [],
        referralStats: ReferralStats = .unavailable,
        gameAccess: RSIGameAccessSummary? = nil,
        sections: SnapshotSectionStates? = nil
    ) {
        self.accountHandle = accountHandle
        self.accountDisplayName = accountDisplayName
        self.lastSyncedAt = lastSyncedAt
        self.avatarURL = avatarURL
        self.primaryOrganization = primaryOrganization
        self.didRefreshPrimaryOrganization = didRefreshPrimaryOrganization
        self.storeCreditUSD = storeCreditUSD
        self.totalSpendUSD = totalSpendUSD
        self.packages = packages
        self.fleet = fleet
        self.buyback = buyback
        self.hangarLogs = hangarLogs
        self.referralStats = referralStats
        self.gameAccess = gameAccess
        self.sections = sections ?? SnapshotSectionStates(legacyDate: lastSyncedAt)
    }

    private enum CodingKeys: String, CodingKey {
        case accountHandle
        case accountDisplayName
        case lastSyncedAt
        case avatarURL
        case primaryOrganization
        case didRefreshPrimaryOrganization
        case storeCreditUSD
        case totalSpendUSD
        case packages
        case fleet
        case buyback
        case hangarLogs
        case referralStats
        case gameAccess
        case sections
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        accountHandle = try container.decode(String.self, forKey: .accountHandle)
        accountDisplayName = try container.decodeIfPresent(String.self, forKey: .accountDisplayName)
        lastSyncedAt = try container.decode(Date.self, forKey: .lastSyncedAt)
        avatarURL = try container.decodeIfPresent(URL.self, forKey: .avatarURL)
        primaryOrganization = try container.decodeIfPresent(AccountOrganization.self, forKey: .primaryOrganization)
        didRefreshPrimaryOrganization = try container.decodeIfPresent(Bool.self, forKey: .didRefreshPrimaryOrganization)
            ?? (primaryOrganization != nil)
        storeCreditUSD = try container.decodeIfPresent(Decimal.self, forKey: .storeCreditUSD)
        totalSpendUSD = try container.decodeIfPresent(Decimal.self, forKey: .totalSpendUSD)
        packages = try container.decodeIfPresent([HangarPackage].self, forKey: .packages) ?? []
        fleet = try container.decodeIfPresent([FleetShip].self, forKey: .fleet) ?? []
        buyback = try container.decodeIfPresent([BuybackPledge].self, forKey: .buyback) ?? []
        hangarLogs = try container.decodeIfPresent([HangarLogEntry].self, forKey: .hangarLogs) ?? []
        referralStats = try container.decodeIfPresent(ReferralStats.self, forKey: .referralStats) ?? .unavailable
        gameAccess = try container.decodeIfPresent(RSIGameAccessSummary.self, forKey: .gameAccess)
        sections = try container.decodeIfPresent(SnapshotSectionStates.self, forKey: .sections) ?? SnapshotSectionStates(legacyDate: lastSyncedAt)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(accountHandle, forKey: .accountHandle)
        try container.encodeIfPresent(accountDisplayName, forKey: .accountDisplayName)
        try container.encode(lastSyncedAt, forKey: .lastSyncedAt)
        try container.encodeIfPresent(avatarURL, forKey: .avatarURL)
        try container.encodeIfPresent(primaryOrganization, forKey: .primaryOrganization)
        try container.encode(didRefreshPrimaryOrganization, forKey: .didRefreshPrimaryOrganization)
        try container.encodeIfPresent(storeCreditUSD, forKey: .storeCreditUSD)
        try container.encodeIfPresent(totalSpendUSD, forKey: .totalSpendUSD)
        try container.encode(packages, forKey: .packages)
        try container.encode(fleet, forKey: .fleet)
        try container.encode(buyback, forKey: .buyback)
        try container.encode(hangarLogs, forKey: .hangarLogs)
        try container.encode(referralStats, forKey: .referralStats)
        try container.encodeIfPresent(gameAccess, forKey: .gameAccess)
        try container.encode(sections, forKey: .sections)
    }

    func updatingHangar(
        packages: [HangarPackage],
        fleet: [FleetShip],
        lastSyncedAt: Date = .now
    ) -> HangarSnapshot {
        HangarSnapshot(
            accountHandle: accountHandle,
            accountDisplayName: accountDisplayName,
            lastSyncedAt: lastSyncedAt,
            avatarURL: avatarURL,
            primaryOrganization: primaryOrganization,
            didRefreshPrimaryOrganization: didRefreshPrimaryOrganization,
            storeCreditUSD: storeCreditUSD,
            totalSpendUSD: totalSpendUSD,
            packages: packages,
            fleet: fleet,
            buyback: buyback,
            hangarLogs: hangarLogs,
            referralStats: referralStats,
            gameAccess: gameAccess,
            sections: sections.refreshing(.hangar, at: lastSyncedAt, changed: self.packages != packages || self.fleet != fleet)
        )
    }

    func removingPackages(
        withIDs packageIDs: Set<Int>,
        lastSyncedAt: Date
    ) -> HangarSnapshot {
        let remainingPackages = packages.filter { !packageIDs.contains($0.id) }
        let remainingFleet = fleet.filter { !packageIDs.contains($0.sourcePackageID) }

        var states = sections
        if remainingPackages != packages || remainingFleet != fleet { states.hangar.contentRevision &+= 1 }
        return updatingHangar(
            packages: remainingPackages,
            fleet: remainingFleet,
            lastSyncedAt: lastSyncedAt
        ).replacingSections(states)
    }

    func updatingBuyback(
        buyback: [BuybackPledge],
        lastSyncedAt: Date = .now
    ) -> HangarSnapshot {
        HangarSnapshot(
            accountHandle: accountHandle,
            accountDisplayName: accountDisplayName,
            lastSyncedAt: lastSyncedAt,
            avatarURL: avatarURL,
            primaryOrganization: primaryOrganization,
            didRefreshPrimaryOrganization: didRefreshPrimaryOrganization,
            storeCreditUSD: storeCreditUSD,
            totalSpendUSD: totalSpendUSD,
            packages: packages,
            fleet: fleet,
            buyback: buyback,
            hangarLogs: hangarLogs,
            referralStats: referralStats,
            gameAccess: gameAccess,
            sections: sections.refreshing(.buyback, at: lastSyncedAt, changed: self.buyback != buyback)
        )
    }

    func updatingHangarLogs(
        hangarLogs: [HangarLogEntry],
        lastSyncedAt: Date = .now
    ) -> HangarSnapshot {
        HangarSnapshot(
            accountHandle: accountHandle,
            accountDisplayName: accountDisplayName,
            lastSyncedAt: lastSyncedAt,
            avatarURL: avatarURL,
            primaryOrganization: primaryOrganization,
            didRefreshPrimaryOrganization: didRefreshPrimaryOrganization,
            storeCreditUSD: storeCreditUSD,
            totalSpendUSD: totalSpendUSD,
            packages: packages,
            fleet: fleet,
            buyback: buyback,
            hangarLogs: hangarLogs,
            referralStats: referralStats,
            gameAccess: gameAccess,
            sections: sections.refreshing(.hangarLog, at: lastSyncedAt, changed: self.hangarLogs != hangarLogs)
        )
    }

    func updatingAccount(
        accountHandle: String? = nil,
        accountDisplayName: String? = nil,
        avatarURL: URL?,
        primaryOrganization: AccountOrganization?,
        didRefreshPrimaryOrganization: Bool,
        storeCreditUSD: Decimal?,
        totalSpendUSD: Decimal?,
        referralStats: ReferralStats,
        gameAccess: RSIGameAccessSummary? = nil,
        lastSyncedAt: Date = .now
    ) -> HangarSnapshot {
        HangarSnapshot(
            accountHandle: accountHandle ?? self.accountHandle,
            accountDisplayName: accountDisplayName ?? self.accountDisplayName,
            lastSyncedAt: lastSyncedAt,
            avatarURL: avatarURL,
            primaryOrganization: primaryOrganization,
            didRefreshPrimaryOrganization: didRefreshPrimaryOrganization,
            storeCreditUSD: storeCreditUSD,
            totalSpendUSD: totalSpendUSD,
            packages: packages,
            fleet: fleet,
            buyback: buyback,
            hangarLogs: hangarLogs,
            referralStats: referralStats,
            gameAccess: gameAccess ?? self.gameAccess,
            sections: sections.refreshing(.account, at: lastSyncedAt,
                changed: (accountHandle != nil && accountHandle != self.accountHandle)
                    || (accountDisplayName != nil && accountDisplayName != self.accountDisplayName)
                    || self.avatarURL != avatarURL || self.primaryOrganization != primaryOrganization
                    || self.didRefreshPrimaryOrganization != didRefreshPrimaryOrganization
                    || self.storeCreditUSD != storeCreditUSD || self.totalSpendUSD != totalSpendUSD
                    || self.referralStats != referralStats || (gameAccess != nil && self.gameAccess != gameAccess))
        )
    }

    func replacingSections(_ sections: SnapshotSectionStates) -> HangarSnapshot {
        HangarSnapshot(accountHandle: accountHandle, accountDisplayName: accountDisplayName, lastSyncedAt: lastSyncedAt, avatarURL: avatarURL,
                      primaryOrganization: primaryOrganization, didRefreshPrimaryOrganization: didRefreshPrimaryOrganization,
                      storeCreditUSD: storeCreditUSD, totalSpendUSD: totalSpendUSD, packages: packages, fleet: fleet,
                      buyback: buyback, hangarLogs: hangarLogs, referralStats: referralStats, gameAccess: gameAccess, sections: sections)
    }

    func preservingUnavailableProfile(from previousSnapshot: HangarSnapshot) -> HangarSnapshot {
        let resolvedHandle = RSIProfileHandleResolver.normalizedHandle(accountHandle)
            ?? RSIProfileHandleResolver.normalizedHandle(previousSnapshot.accountHandle)
            ?? accountHandle

        guard !didRefreshPrimaryOrganization,
              previousSnapshot.didRefreshPrimaryOrganization else {
            return updatingAccount(
                accountHandle: resolvedHandle,
                accountDisplayName: accountDisplayName ?? previousSnapshot.accountDisplayName,
                avatarURL: avatarURL,
                primaryOrganization: primaryOrganization,
                didRefreshPrimaryOrganization: didRefreshPrimaryOrganization,
                storeCreditUSD: storeCreditUSD,
                totalSpendUSD: totalSpendUSD,
                referralStats: referralStats,
                gameAccess: gameAccess ?? previousSnapshot.gameAccess,
                lastSyncedAt: lastSyncedAt
            )
        }

        return updatingAccount(
            accountHandle: resolvedHandle,
            accountDisplayName: accountDisplayName ?? previousSnapshot.accountDisplayName,
            avatarURL: avatarURL,
            primaryOrganization: previousSnapshot.primaryOrganization,
            didRefreshPrimaryOrganization: true,
            storeCreditUSD: storeCreditUSD,
            totalSpendUSD: totalSpendUSD,
            referralStats: referralStats,
            gameAccess: gameAccess ?? previousSnapshot.gameAccess,
            lastSyncedAt: lastSyncedAt
        )
    }

    var metrics: HangarMetrics {
        HangarMetrics(
            packageCount: packages.count,
            shipCount: fleet.count,
            giftableCount: packages.filter(\.canGift).count,
            reclaimableCount: packages.filter(\.canReclaim).count,
            storeCreditUSD: storeCreditUSD,
            totalSpendUSD: totalSpendUSD,
            totalOriginalValue: packages.reduce(into: Decimal.zero) { partialResult, package in
                partialResult += package.originalValueUSD
            },
            totalCurrentValue: packages.reduce(into: Decimal.zero) { partialResult, package in
                partialResult += package.currentValueUSD
            }
        )
    }
}

nonisolated enum HangarLogAction: String, Hashable, Sendable, Codable, CaseIterable, Identifiable {
    case created = "CREATED"
    case reclaimed = "RECLAIMED"
    case consumed = "CONSUMED"
    case appliedUpgrade = "APPLIED_UPGRADE"
    case buyback = "BUYBACK"
    case gift = "GIFT"
    case giftClaimed = "GIFT_CLAIMED"
    case giftCancelled = "GIFT_CANCELLED"
    case nameChange = "NAME_CHANGE"
    case nameChangeReclaimed = "NAME_CHANGE_RECLAIMED"
    case giveaway = "GIVEAWAY"
    case unknown = "UNKNOWN"

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .created:
            return AppLocalizer.string("Created")
        case .reclaimed:
            return AppLocalizer.string("Melt")
        case .consumed:
            return AppLocalizer.string("Consumed")
        case .appliedUpgrade:
            return AppLocalizer.string("Upgrade Applied")
        case .buyback:
            return AppLocalizer.string("Buy Back")
        case .gift:
            return AppLocalizer.string("Gift")
        case .giftClaimed:
            return AppLocalizer.string("Gift Claimed")
        case .giftCancelled:
            return AppLocalizer.string("Gift Cancelled")
        case .nameChange:
            return AppLocalizer.string("Name Reservation")
        case .nameChangeReclaimed:
            return AppLocalizer.string("Name Released")
        case .giveaway:
            return AppLocalizer.string("Giveaway")
        case .unknown:
            return AppLocalizer.string("Other")
        }
    }
}

nonisolated struct HangarLogUpgradeContext: Hashable, Sendable, Codable {
    let sourceShipName: String?
    let targetShipName: String?
    let upgradeName: String?

    init(
        sourceShipName: String?,
        targetShipName: String?,
        upgradeName: String? = nil
    ) {
        self.sourceShipName = Self.trimmedNilIfEmpty(sourceShipName)
        self.targetShipName = Self.trimmedNilIfEmpty(targetShipName)
        self.upgradeName = Self.trimmedNilIfEmpty(upgradeName)
    }

    var hasDisplayableContext: Bool {
        sourceShipName != nil || targetShipName != nil || upgradeName != nil
    }

    var summaryText: String? {
        if let sourceShipName, let targetShipName {
            return AppLocalizer.format("%@ to %@", sourceShipName, targetShipName)
        }

        if let targetShipName {
            return AppLocalizer.format("Upgraded to %@", targetShipName)
        }

        if let sourceShipName {
            return AppLocalizer.format("Upgraded from %@", sourceShipName)
        }

        return upgradeName
    }

    func merging(with fallback: HangarLogUpgradeContext?) -> HangarLogUpgradeContext {
        HangarLogUpgradeContext(
            sourceShipName: sourceShipName ?? fallback?.sourceShipName,
            targetShipName: targetShipName ?? fallback?.targetShipName,
            upgradeName: upgradeName ?? fallback?.upgradeName
        )
    }

    static func inferred(from candidates: [String?]) -> HangarLogUpgradeContext? {
        var fallbackContext: HangarLogUpgradeContext?

        for candidate in candidates {
            guard let inferredContext = inferred(from: candidate) else {
                continue
            }

            if inferredContext.sourceShipName != nil || inferredContext.targetShipName != nil {
                return inferredContext
            }

            fallbackContext = fallbackContext ?? inferredContext
        }

        return fallbackContext
    }

    static func inferred(from candidate: String?) -> HangarLogUpgradeContext? {
        guard let rawCandidate = trimmedNilIfEmpty(candidate) else {
            return nil
        }

        let upgradeName = normalizedUpgradeName(from: rawCandidate)
        guard let path = upgradePath(from: upgradeName) else {
            return HangarLogUpgradeContext(
                sourceShipName: nil,
                targetShipName: nil,
                upgradeName: upgradeName
            )
        }

        return HangarLogUpgradeContext(
            sourceShipName: path.source,
            targetShipName: path.target,
            upgradeName: upgradeName
        )
    }

    private static func normalizedUpgradeName(from rawValue: String) -> String {
        var normalizedValue = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        normalizedValue = normalizedValue.replacingOccurrences(
            of: #"(?i)^\s*(?:ship\s+)?upgrade\s*[-:]\s*"#,
            with: "",
            options: .regularExpression
        )
        normalizedValue = normalizedValue.replacingOccurrences(
            of: #"(?i)\s+(?:ccu|upgrade)\s*$"#,
            with: "",
            options: .regularExpression
        )
        return normalizedValue.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func upgradePath(from rawValue: String) -> (source: String, target: String)? {
        guard let expression = try? NSRegularExpression(pattern: #"(?i)^(.+?)\s+\bto\b\s+(.+)$"#) else {
            return nil
        }

        let range = NSRange(rawValue.startIndex ..< rawValue.endIndex, in: rawValue)
        guard let match = expression.firstMatch(in: rawValue, options: [], range: range),
              match.numberOfRanges == 3,
              let sourceRange = Range(match.range(at: 1), in: rawValue),
              let targetRange = Range(match.range(at: 2), in: rawValue) else {
            return nil
        }

        let source = String(rawValue[sourceRange]).trimmingCharacters(in: .whitespacesAndNewlines)
        let target = String(rawValue[targetRange]).trimmingCharacters(in: .whitespacesAndNewlines)

        guard !source.isEmpty, !target.isEmpty else {
            return nil
        }

        return (source, target)
    }

    private static func trimmedNilIfEmpty(_ value: String?) -> String? {
        let trimmedValue = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmedValue.isEmpty ? nil : trimmedValue
    }
}

nonisolated struct HangarLogEntry: Hashable, Sendable, Codable, Identifiable {
    let id: String
    let occurredAt: Date
    let action: HangarLogAction
    let itemName: String
    let operatorName: String?
    let priceUSD: Decimal?
    let sourcePledgeID: String?
    let targetPledgeID: String?
    let orderCode: String?
    let reason: String?
    let rawText: String
    let upgradeContext: HangarLogUpgradeContext?

    init(
        id: String,
        occurredAt: Date,
        action: HangarLogAction,
        itemName: String,
        operatorName: String?,
        priceUSD: Decimal?,
        sourcePledgeID: String?,
        targetPledgeID: String?,
        orderCode: String?,
        reason: String?,
        rawText: String,
        upgradeContext: HangarLogUpgradeContext? = nil
    ) {
        self.id = id
        self.occurredAt = occurredAt
        self.action = action
        self.itemName = itemName
        self.operatorName = operatorName
        self.priceUSD = priceUSD
        self.sourcePledgeID = sourcePledgeID
        self.targetPledgeID = targetPledgeID
        self.orderCode = orderCode
        self.reason = reason
        self.rawText = rawText
        self.upgradeContext = upgradeContext?.hasDisplayableContext == true ? upgradeContext : nil
    }

    var actionTitle: String {
        action.title
    }

    var searchableText: String {
        let components: [String?] = [
            itemName,
            action.rawValue,
            action.title,
            operatorName,
            orderCode,
            sourcePledgeID,
            targetPledgeID,
            reason,
            upgradeContext?.sourceShipName,
            upgradeContext?.targetShipName,
            upgradeContext?.upgradeName,
            rawText,
            occurredAt.formatted(date: .abbreviated, time: .shortened)
        ]

        return components
        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
        .joined(separator: " ")
    }
}

nonisolated struct AccountOrganization: Hashable, Sendable, Codable {
    let name: String
    let rank: String?

    var summaryText: String {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedRank = rank?.trimmingCharacters(in: .whitespacesAndNewlines)

        return [trimmedName, trimmedRank]
            .compactMap { value in
                guard let value, !value.isEmpty else {
                    return nil
                }

                return value
            }
            .joined(separator: " | ")
    }
}

nonisolated struct ReferralStats: Hashable, Sendable, Codable {
    let currentLadderCount: Int?
    let legacyLadderCount: Int?
    let hasLegacyLadder: Bool
    let inviteCode: String?

    init(
        currentLadderCount: Int?,
        legacyLadderCount: Int?,
        hasLegacyLadder: Bool,
        inviteCode: String? = nil
    ) {
        self.currentLadderCount = currentLadderCount
        self.legacyLadderCount = legacyLadderCount
        self.hasLegacyLadder = hasLegacyLadder

        let normalizedInviteCode = inviteCode?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        self.inviteCode = normalizedInviteCode?.isEmpty == false ? normalizedInviteCode : nil
    }

    static let unavailable = ReferralStats(
        currentLadderCount: nil,
        legacyLadderCount: nil,
        hasLegacyLadder: false,
        inviteCode: nil
    )

    var currentSummary: String {
        AppLocalizer.format(
            "New %@",
            currentLadderCount.map(String.init) ?? AppLocalizer.string("Unavailable")
        )
    }

    var legacySummary: String {
        if hasLegacyLadder {
            return AppLocalizer.format(
                "Legacy %@",
                legacyLadderCount.map(String.init) ?? AppLocalizer.string("Unavailable")
            )
        }

        return AppLocalizer.string("Legacy N/A")
    }
}

nonisolated struct HangarMetrics: Hashable, Sendable, Codable {
    let packageCount: Int
    let shipCount: Int
    let giftableCount: Int
    let reclaimableCount: Int
    let storeCreditUSD: Decimal?
    let totalSpendUSD: Decimal?
    let totalOriginalValue: Decimal
    let totalCurrentValue: Decimal
}

private extension String {
    nonisolated var normalizedAccountKeyComponent: String? {
        let normalized = trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return normalized.isEmpty ? nil : normalized
    }
}

nonisolated struct HangarPackage: Identifiable, Hashable, Sendable, Codable {
    struct UpgradeMetadata: Hashable, Sendable, Codable {
        struct MatchItem: Hashable, Sendable, Codable {
            let id: Int?
            let name: String
        }

        let id: Int?
        let name: String?
        let upgradeType: String?
        let matchItems: [MatchItem]
        let targetItems: [MatchItem]
    }

    let id: Int
    let title: String
    let status: String
    let insurance: String
    let insuranceOptions: [String]?
    let acquiredAt: Date
    let originalValueUSD: Decimal
    let currentValueUSD: Decimal
    let canGift: Bool
    let canReclaim: Bool
    let canUpgrade: Bool
    let isUpgradedStatusFlag: Bool?
    let upgradeMetadata: UpgradeMetadata?
    let sourcePage: Int?
    let sourcePageIndex: Int?
    let packageThumbnailURL: URL?
    let contents: [PackageItem]

    init(
        id: Int,
        title: String,
        status: String,
        insurance: String,
        insuranceOptions: [String]? = nil,
        acquiredAt: Date,
        originalValueUSD: Decimal,
        currentValueUSD: Decimal,
        canGift: Bool,
        canReclaim: Bool,
        canUpgrade: Bool,
        isUpgradedStatusFlag: Bool? = nil,
        upgradeMetadata: UpgradeMetadata? = nil,
        sourcePage: Int? = nil,
        sourcePageIndex: Int? = nil,
        packageThumbnailURL: URL? = nil,
        contents: [PackageItem]
    ) {
        self.id = id
        self.title = title
        self.status = status
        self.insurance = insurance
        self.insuranceOptions = insuranceOptions
        self.acquiredAt = acquiredAt
        self.originalValueUSD = originalValueUSD
        self.currentValueUSD = currentValueUSD
        self.canGift = canGift
        self.canReclaim = canReclaim
        self.canUpgrade = canUpgrade
        self.isUpgradedStatusFlag = isUpgradedStatusFlag
        self.upgradeMetadata = upgradeMetadata
        self.sourcePage = sourcePage
        self.sourcePageIndex = sourcePageIndex
        self.packageThumbnailURL = packageThumbnailURL
        self.contents = contents
    }

    var thumbnailURL: URL? {
        packageThumbnailURL ?? contents.compactMap(\.imageURL).first
    }

    var hasInsuranceBearingContent: Bool {
        if contents.isEmpty {
            return primaryInsurance != nil
        }

        return contents.contains { item in
            item.isShipLike || item.category == .gamePackage || item.category == .upgrade
        } || isOwnedUpgradeItem || isUpgradeOnlyPledge
    }

    var hasLifetimeInsurance: Bool {
        hasInsuranceBearingContent
            && allInsuranceLevels.contains(where: { Self.containsLifetimeInsuranceToken($0) })
    }

    var hasUpgradeItems: Bool {
        contents.contains(where: { $0.category == .upgrade })
    }

    var isOriginalConceptShip: Bool {
        let lowercasedTitle = title.localizedLowercase
        let hasStandaloneShipTitle = lowercasedTitle.contains("standalone ship")
            || lowercasedTitle.contains("standalone vehicle")

        return hasStandaloneShipTitle
            && hasLifetimeInsurance
            && !hasUpgradeItems
            && !isOwnedUpgradeItem
            && !isUpgradedShipPledge
            && contents.contains(where: \.isShipLike)
    }

    var isOwnedUpgradeItem: Bool {
        upgradeMetadata != nil
    }

    var canApplyStoredUpgrade: Bool {
        // RSI can expose the Apply upgrade action without usable upgrade metadata.
        isOwnedUpgradeItem || (canUpgrade && isUpgradeOnlyPledge)
    }

    var isUpgradeOnlyPledge: Bool {
        let hasUpgradeLikeTitle =
            title.localizedCaseInsensitiveContains("upgrade")
            || title.localizedCaseInsensitiveContains("ccu")
            || title.contains(" to ")
        let hasUpgradeLikeContents = contents.contains(where: { $0.category == .upgrade })

        guard hasUpgradeLikeTitle || hasUpgradeLikeContents else {
            return false
        }

        return !contents.contains(where: { $0.isShipLike || $0.category == .gamePackage })
    }

    var displayedInsurance: String? {
        guard hasInsuranceBearingContent else {
            return nil
        }

        guard let trimmedInsurance = primaryInsurance else {
            return nil
        }

        guard !trimmedInsurance.isEmpty else {
            return nil
        }

        if isUpgradeOnlyPledge,
           Self.isUnknownInsuranceLabel(trimmedInsurance)
        {
            return nil
        }

        return Self.localizedInsuranceDisplayLabel(from: trimmedInsurance)
    }

    var detailInsuranceText: String? {
        guard hasInsuranceBearingContent else {
            return nil
        }

        let levels = allInsuranceLevels

        if !levels.isEmpty {
            if levels.count == 1,
               Self.isUnknownInsuranceLabel(levels[0])
            {
                return displayedInsurance
            }

            return levels
                .map(Self.localizedInsuranceDisplayLabel(from:))
                .joined(separator: ", ")
        }

        return displayedInsurance
    }

    var searchableInsuranceText: String {
        guard hasInsuranceBearingContent else {
            return ""
        }

        let rawInsuranceTokens = ([insurance] + (insuranceOptions ?? []))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if let detailInsuranceText {
            var tokens = [detailInsuranceText]
            for rawInsuranceToken in rawInsuranceTokens where !tokens.contains(where: {
                $0.localizedCaseInsensitiveCompare(rawInsuranceToken) == .orderedSame
            }) {
                tokens.append(rawInsuranceToken)
            }
            return tokens.joined(separator: " ")
        }

        return rawInsuranceTokens.joined(separator: " ")
    }

    var isMultiShipPackage: Bool {
        contents.filter(\.isShipLike).count > 1
    }

    var isUpgradedShipPledge: Bool {
        isUpgradedStatusFlag == true
    }

    var upgradedShipContent: PackageItem? {
        guard isUpgradedShipPledge else {
            return nil
        }

        let shipLikeContents = contents.filter(\.isShipLike)
        guard shipLikeContents.count == 1 else {
            return nil
        }

        return shipLikeContents[0]
    }

    var upgradedShipDisplayTitle: String? {
        guard let upgradedShipContent else {
            return nil
        }

        let trimmedTitle = upgradedShipContent.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedTitle.isEmpty ? nil : trimmedTitle
    }

    var upgradedShipThumbnailURL: URL? {
        upgradedShipContent?.imageURL
    }

    func debugDisplayTitle(showsUpgradedShipInHangar: Bool) -> String {
        if showsUpgradedShipInHangar,
           let upgradedShipDisplayTitle {
            return upgradedShipDisplayTitle
        }

        return title
    }

    func debugDisplayThumbnailURL(showsUpgradedShipInHangar: Bool) -> URL? {
        if showsUpgradedShipInHangar,
           let upgradedShipThumbnailURL {
            return upgradedShipThumbnailURL
        }

        return packageThumbnailURL
    }

    var containsSquadron42Content: Bool {
        let searchableFields = [title] + contents.flatMap { [$0.title, $0.detail] }
        let searchableText = searchableFields
            .joined(separator: " ")
            .localizedLowercase

        return searchableText.contains("squadron 42")
            || searchableText.contains("sq42")
    }

    var inventoryGroupingKey: InventoryGroupingKey {
        InventoryGroupingKey(
            title: title,
            status: status,
            displayedInsurance: displayedInsurance,
            originalValueUSD: originalValueUSD,
            currentValueUSD: currentValueUSD,
            canGift: canGift,
            canReclaim: canReclaim,
            contents: contents
                .map(\.inventoryGroupingKey)
                .sorted { lhs, rhs in
                    lhs.sortingSignature < rhs.sortingSignature
                }
        )
    }

    struct InventoryGroupingKey: Hashable, Sendable {
        let title: String
        let status: String
        let displayedInsurance: String?
        let originalValueUSD: Decimal
        let currentValueUSD: Decimal
        let canGift: Bool
        let canReclaim: Bool
        let contents: [PackageItem.InventoryGroupingKey]
    }

    private var allInsuranceLevels: [String] {
        let normalizedOptions = Self.normalizedInsuranceLevels(insuranceOptions ?? [])
        if !normalizedOptions.isEmpty {
            return normalizedOptions
        }

        guard let normalizedInsurance = Self.normalizedInsuranceLabel(from: insurance) else {
            return []
        }

        return [normalizedInsurance]
    }

    private var primaryInsurance: String? {
        allInsuranceLevels.first
    }

    nonisolated static func normalizedInsuranceLevels(_ rawValues: [String]) -> [String] {
        var seen = Set<String>()
        let normalizedValues = rawValues.compactMap(Self.normalizedInsuranceLabel(from:))

        let deduplicated = normalizedValues.filter { value in
            seen.insert(value.localizedLowercase).inserted
        }

        return deduplicated.sorted { lhs, rhs in
            let lhsRank = insuranceRanking(for: lhs)
            let rhsRank = insuranceRanking(for: rhs)

            if lhsRank.priority != rhsRank.priority {
                return lhsRank.priority > rhsRank.priority
            }

            if lhsRank.months != rhsRank.months {
                return lhsRank.months > rhsRank.months
            }

            return lhs.localizedCaseInsensitiveCompare(rhs) == .orderedAscending
        }
    }

    nonisolated static func normalizedInsuranceLabel(from rawValue: String) -> String? {
        let trimmedValue = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedValue.isEmpty else {
            return nil
        }

        let lowercased = trimmedValue.localizedLowercase

        if containsLifetimeInsuranceToken(lowercased) {
            return "LTI"
        }

        if let months = insuranceValueMatch(in: lowercased, pattern: #"(\d+)\s*(month|months|mo)\b"#) {
            return "\(months) months"
        }

        if let years = insuranceValueMatch(in: lowercased, pattern: #"(\d+)\s*(year|years|yr)\b"#) {
            return "\(years * 12) months"
        }

        if isUnknownInsuranceLabel(trimmedValue) {
            return "Unknown"
        }

        return trimmedValue
    }

    nonisolated static func isUnknownInsuranceLabel(_ value: String) -> Bool {
        let trimmedValue = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedValue.isEmpty else {
            return false
        }

        let lowercasedValue = trimmedValue.localizedLowercase
        let localizedUnknown = AppLocalizer.string("Unknown")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .localizedLowercase
        let localizedNotApplicable = AppLocalizer.string("Not Applicable")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .localizedLowercase

        return lowercasedValue == "unknown"
            || lowercasedValue == localizedUnknown
            || lowercasedValue == "not applicable"
            || lowercasedValue == localizedNotApplicable
    }

    nonisolated static func localizedInsuranceDisplayLabel(from rawValue: String) -> String {
        let normalizedValue = normalizedInsuranceLabel(from: rawValue) ?? rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowercased = normalizedValue.localizedLowercase

        if containsLifetimeInsuranceToken(lowercased) {
            return "LTI"
        }

        if isUnknownInsuranceLabel(normalizedValue) {
            return AppLocalizer.string("Not Applicable")
        }

        if let months = insuranceValueMatch(in: lowercased, pattern: #"(\d+)\s*months?\b"#) {
            return "\(months)M"
        }

        return normalizedValue
    }

    private nonisolated static func insuranceRanking(for value: String) -> (priority: Int, months: Int) {
        let normalizedValue = normalizedInsuranceLabel(from: value) ?? value
        let lowercased = normalizedValue.localizedLowercase

        if containsLifetimeInsuranceToken(lowercased) {
            return (priority: 2, months: .max)
        }

        if lowercased == "unknown" {
            return (priority: 0, months: -1)
        }

        if let months = insuranceValueMatch(in: lowercased, pattern: #"(\d+)\s*months?\b"#) {
            return (priority: 1, months: months)
        }

        return (priority: 1, months: 0)
    }

    private nonisolated static let insuranceExpressions: [String: NSRegularExpression] = {
        let patterns = [#"(\d+)\s*(month|months|mo)\b"#, #"(\d+)\s*(year|years|yr)\b"#, #"(\d+)\s*months?\b"#]
        return Dictionary(uniqueKeysWithValues: patterns.compactMap { pattern in
            (try? NSRegularExpression(pattern: pattern)).map { (pattern, $0) }
        })
    }()

    private nonisolated static func insuranceValueMatch(in text: String, pattern: String) -> Int? {
        guard let regex = insuranceExpressions[pattern] else { return nil }

        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              let captureRange = Range(match.range(at: 1), in: text) else {
            return nil
        }

        return Int(text[captureRange])
    }

    nonisolated static func containsLifetimeInsuranceToken(_ rawValue: String) -> Bool {
        let lowercased = rawValue
            .replacingOccurrences(of: "-", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .localizedLowercase
        guard !lowercased.isEmpty else {
            return false
        }

        return lowercased.range(of: #"\bl[\s.]?t[\s.]?i\b"#, options: .regularExpression) != nil
            || lowercased.range(of: #"\blifetime\b"#, options: .regularExpression) != nil
    }
}

nonisolated struct GroupedHangarPackage: Identifiable, Hashable, Sendable {
    let id: String
    let representative: HangarPackage
    let packages: [HangarPackage]

    init(representative: HangarPackage, packages: [HangarPackage]) {
        id = packages
            .map(\.id)
            .sorted()
            .map(String.init)
            .joined(separator: "-")
        self.representative = representative
        self.packages = packages
    }

    var quantity: Int {
        packages.count
    }

    var containsMultipleCopies: Bool {
        quantity > 1
    }

    var containsSquadron42Content: Bool {
        representative.containsSquadron42Content
    }
}

extension Sequence where Element == HangarPackage {
    nonisolated var groupedForInventoryDisplay: [GroupedHangarPackage] {
        let performanceInterval = PerformanceTrace.begin("GroupHangar")
        defer { PerformanceTrace.end("GroupHangar", performanceInterval) }

        var orderedKeys: [HangarPackage.InventoryGroupingKey] = []
        var groupedPackages: [HangarPackage.InventoryGroupingKey: [HangarPackage]] = [:]

        for package in self {
            let key = package.inventoryGroupingKey
            if groupedPackages[key] == nil {
                orderedKeys.append(key)
            }

            groupedPackages[key, default: []].append(package)
        }

        return orderedKeys.compactMap { key in
            guard let packages = groupedPackages[key], let representative = packages.first else {
                return nil
            }

            return GroupedHangarPackage(
                representative: representative,
                packages: packages
            )
        }
    }
}

nonisolated struct PackageItem: Identifiable, Hashable, Sendable, Codable {
    enum Category: String, Hashable, Sendable, Codable {
        case ship = "Ship"
        case vehicle = "Vehicle"
        case gamePackage = "Game Package"
        case flair = "Flair"
        case upgrade = "Upgrade"
        case perk = "Perk"
    }

    struct UpgradePricing: Hashable, Sendable, Codable {
        let sourceShipName: String
        let sourceShipMSRPUSD: Decimal?
        let sourceShipImageURL: URL?
        let targetShipName: String
        let targetShipMSRPUSD: Decimal?
        let targetShipImageURL: URL?
        let actualValueUSD: Decimal?
        let meltValueUSD: Decimal?
    }

    let id: String
    let title: String
    let detail: String
    let category: Category
    let imageURL: URL?
    let upgradePricing: UpgradePricing?

    var inventoryGroupingKey: InventoryGroupingKey {
        InventoryGroupingKey(
            title: title,
            detail: detail,
            category: category,
            upgradePricing: upgradePricing
        )
    }

    var isShipLike: Bool {
        switch category {
        case .ship, .vehicle:
            return true
        case .gamePackage, .flair, .upgrade, .perk:
            return false
        }
    }

    struct InventoryGroupingKey: Hashable, Sendable {
        let title: String
        let detail: String
        let category: Category
        let upgradePricing: UpgradePricing?

        var sortingSignature: String {
            let sourceShipName = upgradePricing?.sourceShipName ?? ""
            let sourceShipMSRPUSD = Self.decimalString(upgradePricing?.sourceShipMSRPUSD)
            let sourceShipImageURL = upgradePricing?.sourceShipImageURL?.absoluteString ?? ""
            let targetShipName = upgradePricing?.targetShipName ?? ""
            let targetShipMSRPUSD = Self.decimalString(upgradePricing?.targetShipMSRPUSD)
            let targetShipImageURL = upgradePricing?.targetShipImageURL?.absoluteString ?? ""
            let actualValueUSD = Self.decimalString(upgradePricing?.actualValueUSD)
            let meltValueUSD = Self.decimalString(upgradePricing?.meltValueUSD)

            return [
                title,
                detail,
                category.rawValue,
                sourceShipName,
                sourceShipMSRPUSD,
                sourceShipImageURL,
                targetShipName,
                targetShipMSRPUSD,
                targetShipImageURL,
                actualValueUSD,
                meltValueUSD
            ].joined(separator: "•")
        }

        private static func decimalString(_ value: Decimal?) -> String {
            guard let value else {
                return ""
            }

            return NSDecimalNumber(decimal: value).stringValue
        }
    }
}

nonisolated struct FleetShip: Identifiable, Hashable, Sendable, Codable {
    let id: Int
    let displayName: String
    let manufacturer: String
    let manufacturerLogoURL: URL?
    let role: String
    let roleCategories: [String]
    let msrpUSD: Decimal?
    let msrpLabel: String?
    let catalogWarning: String?
    let insurance: String
    let sourcePackageID: Int
    let sourcePackageName: String
    let meltValueUSD: Decimal
    let canGift: Bool
    let canReclaim: Bool
    let imageURL: URL?

    init(
        id: Int,
        displayName: String,
        manufacturer: String,
        manufacturerLogoURL: URL? = nil,
        role: String,
        roleCategories: [String] = [],
        msrpUSD: Decimal? = nil,
        msrpLabel: String? = nil,
        catalogWarning: String? = nil,
        insurance: String,
        sourcePackageID: Int,
        sourcePackageName: String,
        meltValueUSD: Decimal,
        canGift: Bool,
        canReclaim: Bool,
        imageURL: URL? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.manufacturer = manufacturer
        self.manufacturerLogoURL = manufacturerLogoURL
        self.role = role
        self.roleCategories = roleCategories
        self.msrpUSD = msrpUSD
        self.msrpLabel = msrpLabel
        self.catalogWarning = catalogWarning
        self.insurance = insurance
        self.sourcePackageID = sourcePackageID
        self.sourcePackageName = sourcePackageName
        self.meltValueUSD = meltValueUSD
        self.canGift = canGift
        self.canReclaim = canReclaim
        self.imageURL = imageURL
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case displayName
        case manufacturer
        case manufacturerLogoURL
        case role
        case roleCategories
        case msrpUSD
        case msrpLabel
        case catalogWarning
        case insurance
        case sourcePackageID
        case sourcePackageName
        case meltValueUSD
        case canGift
        case canReclaim
        case imageURL
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        id = try container.decode(Int.self, forKey: .id)
        displayName = try container.decode(String.self, forKey: .displayName)
        manufacturer = try container.decode(String.self, forKey: .manufacturer)
        manufacturerLogoURL = try container.decodeIfPresent(URL.self, forKey: .manufacturerLogoURL)
        role = try container.decode(String.self, forKey: .role)
        roleCategories = try container.decodeIfPresent([String].self, forKey: .roleCategories)
            ?? role
                .split(separator: "/")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        msrpUSD = try container.decodeIfPresent(Decimal.self, forKey: .msrpUSD)
        msrpLabel = try container.decodeIfPresent(String.self, forKey: .msrpLabel)
        catalogWarning = try container.decodeIfPresent(String.self, forKey: .catalogWarning)
        insurance = try container.decode(String.self, forKey: .insurance)
        sourcePackageID = try container.decode(Int.self, forKey: .sourcePackageID)
        sourcePackageName = try container.decode(String.self, forKey: .sourcePackageName)
        meltValueUSD = try container.decode(Decimal.self, forKey: .meltValueUSD)
        canGift = try container.decode(Bool.self, forKey: .canGift)
        canReclaim = try container.decode(Bool.self, forKey: .canReclaim)
        imageURL = try container.decodeIfPresent(URL.self, forKey: .imageURL)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(displayName, forKey: .displayName)
        try container.encode(manufacturer, forKey: .manufacturer)
        try container.encodeIfPresent(manufacturerLogoURL, forKey: .manufacturerLogoURL)
        try container.encode(role, forKey: .role)
        try container.encode(roleCategories, forKey: .roleCategories)
        try container.encodeIfPresent(msrpUSD, forKey: .msrpUSD)
        try container.encodeIfPresent(msrpLabel, forKey: .msrpLabel)
        try container.encodeIfPresent(catalogWarning, forKey: .catalogWarning)
        try container.encode(insurance, forKey: .insurance)
        try container.encode(sourcePackageID, forKey: .sourcePackageID)
        try container.encode(sourcePackageName, forKey: .sourcePackageName)
        try container.encode(meltValueUSD, forKey: .meltValueUSD)
        try container.encode(canGift, forKey: .canGift)
        try container.encode(canReclaim, forKey: .canReclaim)
        try container.encodeIfPresent(imageURL, forKey: .imageURL)
    }

    var searchHaystack: String {
        [
            displayName,
            manufacturer,
            role,
            roleCategories.joined(separator: " "),
            insurance,
            sourcePackageName
        ]
        .joined(separator: " ")
        .localizedLowercase
    }

    var groupingKey: GroupingKey {
        GroupingKey(
            displayName: displayName,
            manufacturer: manufacturer,
            role: role,
            insurance: insurance
        )
    }

    struct GroupingKey: Hashable, Sendable {
        let displayName: String
        let manufacturer: String
        let role: String
        let insurance: String
    }
}

nonisolated struct GroupedFleetShip: Identifiable, Hashable, Sendable {
    let id: String
    let representative: FleetShip
    let ships: [FleetShip]

    init(representative: FleetShip, ships: [FleetShip]) {
        self.representative = representative
        self.ships = ships
        id = ships.map(\.id).sorted().map(String.init).joined(separator: "-")
    }


    var quantity: Int {
        ships.count
    }

    var totalMeltValueUSD: Decimal {
        ships.reduce(into: Decimal.zero) { partialResult, ship in
            partialResult += ship.meltValueUSD
        }
    }

    var individualMeltValuesUSD: [Decimal] {
        Array(Set(ships.map(\.meltValueUSD))).sorted {
            NSDecimalNumber(decimal: $0).compare(NSDecimalNumber(decimal: $1)) == .orderedAscending
        }
    }

    var sourcePackageSummary: String {
        let distinctPackages = Array(Set(ships.map(\.sourcePackageName))).sorted()

        if distinctPackages.count == 1, let packageName = distinctPackages.first {
            return packageName
        }

        return "\(distinctPackages.count) packages"
    }
}

extension Sequence where Element == FleetShip {
    nonisolated var groupedForFleetDisplay: [GroupedFleetShip] {
        let performanceInterval = PerformanceTrace.begin("GroupFleet")
        defer { PerformanceTrace.end("GroupFleet", performanceInterval) }

        var orderedKeys: [FleetShip.GroupingKey] = []
        var groupedShips: [FleetShip.GroupingKey: [FleetShip]] = [:]

        for ship in self {
            let key = ship.groupingKey
            if groupedShips[key] == nil {
                orderedKeys.append(key)
            }

            groupedShips[key, default: []].append(ship)
        }

        return orderedKeys.compactMap { key in
            guard let ships = groupedShips[key], !ships.isEmpty else {
                return nil
            }

            let representative = ships.max { lhs, rhs in
                lhs.representativePriority < rhs.representativePriority
            } ?? ships[0]

            return GroupedFleetShip(representative: representative, ships: ships)
        }
    }
}

private extension FleetShip {
    nonisolated var representativePriority: Int {
        var score = 0

        let hasMSRPLabel = !(msrpLabel?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)

        if msrpUSD != nil || hasMSRPLabel {
            score += 8
        }

        if imageURL != nil {
            score += 4
        }

        if !roleCategories.isEmpty {
            score += 2
        }

        if manufacturer.localizedCaseInsensitiveCompare("Unknown") != .orderedSame {
            score += 1
        }

        return score
    }
}

nonisolated struct BuybackPledge: Identifiable, Hashable, Sendable, Codable {
    static let unknownAddedToBuybackDate = Date(timeIntervalSince1970: 0)

    let id: Int
    let title: String
    let recoveredValueUSD: Decimal
    let addedToBuybackAt: Date
    let notes: String
    let imageURL: URL?
    let upgradeContext: BuybackUpgradeContext?
    let sourceRawInfo: BuybackPledgeRawInfo?

    init(
        id: Int,
        title: String,
        recoveredValueUSD: Decimal,
        addedToBuybackAt: Date,
        notes: String,
        imageURL: URL? = nil,
        upgradeContext: BuybackUpgradeContext? = nil,
        sourceRawInfo: BuybackPledgeRawInfo? = nil
    ) {
        self.id = id
        self.title = title
        self.recoveredValueUSD = recoveredValueUSD
        self.addedToBuybackAt = addedToBuybackAt
        self.notes = notes
        self.imageURL = imageURL
        self.upgradeContext = upgradeContext
        self.sourceRawInfo = sourceRawInfo
    }

    var displayedNotes: String? {
        let trimmedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedNotes.isEmpty,
              trimmedNotes != Self.placeholderNotes else {
            return nil
        }

        return trimmedNotes
    }

    var searchHaystack: String {
        [title, displayedNotes ?? ""]
            .joined(separator: " ")
            .localizedLowercase
    }

    var groupingKey: GroupingKey {
        GroupingKey(
            title: title,
            displayedNotes: displayedNotes ?? ""
        )
    }

    var isSkin: Bool {
        let haystack = searchHaystack
        return haystack.contains("paint")
            || haystack.contains("skin")
            || haystack.contains("livery")
    }

    enum InventoryKind: Sendable { case upgrade, skin, gear, package, standalone }
    private nonisolated static let upgradeExpressions: [NSRegularExpression] = [#"\bupgrade\b"#, #"\bccu\b"#, #"\S+\s+to\s+\S+"#]
        .compactMap { try? NSRegularExpression(pattern: $0) }
    private static let gearKeywords = [
            "armor",
            "helmet",
            "undersuit",
            "backpack",
            "weapon",
            "rifle",
            "shotgun",
            "pistol",
            "sniper",
            "smg",
            "lmg",
            "knife",
            "grenade",
            "multitool",
            "multi-tool",
            "tractor beam",
            "tractor",
            "medgun",
            "equipment",
            "gear",
            "tool"
        ]

    var inventoryKind: InventoryKind {
        let haystack = searchHaystack
        let range = NSRange(haystack.startIndex..., in: haystack)
        if Self.upgradeExpressions.contains(where: { $0.firstMatch(in: haystack, range: range) != nil }) { return .upgrade }
        if ["paint", "skin", "livery"].contains(where: { haystack.contains($0) }) { return .skin }
        if Self.gearKeywords.contains(where: { haystack.contains($0) }) { return .gear }
        if ["game package", "starter package", "starter pack", "package", "bundle"].contains(where: { haystack.contains($0) }) { return .package }
        return .standalone
    }
    var isUpgrade: Bool { inventoryKind == .upgrade }
    var isGear: Bool { inventoryKind == .gear }
    var isPackage: Bool { inventoryKind == .package }
    var isStandaloneShip: Bool { inventoryKind == .standalone }

    var isShip: Bool {
        isStandaloneShip
    }

    private static let placeholderNotes = "Recovered from the RSI buy-back page."

    struct GroupingKey: Hashable, Sendable {
        let title: String
        let displayedNotes: String
    }
}

nonisolated struct BuybackPledgeRawInfo: Hashable, Sendable, Codable {
    let buttonHref: String?
    let buttonDataPledgeID: Int?
    let buttonFromShipID: Int?
    let buttonToShipID: Int?
    let buttonToSkuID: Int?
    let titleText: String
    let dateText: String
    let containsText: String
    let valueText: String
    let imageURL: String?
    let definitionLabels: [String]
    let definitionValues: [String]
    let articleText: String
}

nonisolated struct BuybackUpgradeContext: Hashable, Sendable, Codable {
    let fromShipID: Int
    let toShipID: Int
    let toSkuID: Int

    var isValid: Bool {
        fromShipID > 0 && toShipID > 0 && toSkuID > 0
    }
}

nonisolated struct GroupedBuybackPledge: Identifiable, Hashable, Sendable {
    let id: String
    let representative: BuybackPledge
    let pledges: [BuybackPledge]

    init(representative: BuybackPledge, pledges: [BuybackPledge]) {
        self.representative = representative
        self.pledges = pledges
        id = pledges.map(\.id).sorted().map(String.init).joined(separator: "-")
    }


    var quantity: Int {
        pledges.count
    }

    var latestAddedToBuybackAt: Date {
        pledges.map(\.addedToBuybackAt).max() ?? representative.addedToBuybackAt
    }

    var earliestAddedToBuybackAt: Date {
        pledges.map(\.addedToBuybackAt).min() ?? representative.addedToBuybackAt
    }
}

extension Sequence where Element == BuybackPledge {
    nonisolated var groupedForBuybackDisplay: [GroupedBuybackPledge] {
        let performanceInterval = PerformanceTrace.begin("GroupBuyback")
        defer { PerformanceTrace.end("GroupBuyback", performanceInterval) }

        var orderedKeys: [BuybackPledge.GroupingKey] = []
        var groupedPledges: [BuybackPledge.GroupingKey: [BuybackPledge]] = [:]

        for pledge in self {
            let key = pledge.groupingKey
            if groupedPledges[key] == nil {
                orderedKeys.append(key)
            }

            groupedPledges[key, default: []].append(pledge)
        }

        return orderedKeys.compactMap { key in
            guard let pledges = groupedPledges[key], let representative = pledges.first else {
                return nil
            }

            return GroupedBuybackPledge(
                representative: representative,
                pledges: pledges
            )
        }
    }
}
