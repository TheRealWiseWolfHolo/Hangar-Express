import CryptoKit
import Foundation
import Testing
import UIKit
import WebKit
@testable import Hanger_Express

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct Hanger_ExpressTests {
    let resources = TestResources()

    @Test func wbccuDealsAndReferralsRequireEarlyAccess() {
        let earlyAccessTools = Set(
            FleetTool.allCases.filter(\.requiresEarlyAccess)
        )

        #expect(
            earlyAccessTools == Set([FleetTool.wbccuDeals, FleetTool.referrals])
        )
    }

    @Test func sampleSnapshotRollsUpMetrics() async throws {
        let snapshot = PreviewHangarRepository.sampleSnapshot

        #expect(snapshot.metrics.packageCount == 4)
        #expect(snapshot.metrics.shipCount == 4)
        #expect(snapshot.metrics.giftableCount == 2)
        #expect(snapshot.metrics.reclaimableCount == 3)
        #expect(snapshot.metrics.storeCreditUSD == 145)
        #expect(snapshot.metrics.totalSpendUSD == 1215)
        #expect(snapshot.metrics.totalOriginalValue == 1070)
        #expect(snapshot.metrics.totalCurrentValue == 1295)
        #expect(snapshot.referralStats.currentLadderCount == 18)
        #expect(snapshot.referralStats.legacyLadderCount == 7)
        #expect(snapshot.referralStats.hasLegacyLadder)
    }

    @Test func accountOrganizationSummaryOmitsMissingRank() {
        let orgOnly = AccountOrganization(name: " Skewers Gentlemen's Club ", rank: nil)
        let blankRank = AccountOrganization(name: " Skewers Gentlemen's Club ", rank: "   ")
        let ranked = AccountOrganization(name: " Skewers Gentlemen's Club ", rank: " President ")

        #expect(orgOnly.summaryText == "Skewers Gentlemen's Club")
        #expect(blankRank.summaryText == "Skewers Gentlemen's Club")
        #expect(ranked.summaryText == "Skewers Gentlemen's Club | President")
    }

    @Test func hostedLimitedShipFeedDecodesRequiredFields() throws {
        let data = Data(
            #"""
            {
              "ships": [
                {
                  "id": "gladius-standalone",
                  "name": "Gladius",
                  "manufacturer": "Aegis Dynamics",
                  "priceUsd": 90,
                  "availabilitySlots": [
                    {
                      "startsAt": "2026-05-01T00:00:00Z",
                      "endsAt": "2026-12-31T23:59:59Z"
                    }
                  ],
                  "storeUrl": "https://example.com/gladius"
                }
              ]
            }
            """#.utf8
        )

        let ships = try HostedLimitedShipSaleClient.decodeSales(from: data)

        #expect(ships.count == 1)
        #expect(ships.first?.name == "Gladius")
        #expect(ships.first?.priceUSD == 90)
    }

    @Test func hostedLimitedShipFeedRejectsInvalidData() throws {
        let data = Data(
            #"""
            {
              "ships": [
                {
                  "id": "gladius-standalone",
                  "name": "Gladius",
                  "availabilitySlots": [],
                  "storeUrl": "https://example.com/gladius"
                }
              ]
            }
            """#.utf8
        )

        var didThrowInvalidFeedError = false
        do {
            _ = try HostedLimitedShipSaleClient.decodeSales(from: data)
        } catch let error as HostedShipCatalogError {
            didThrowInvalidFeedError = true
            #expect(error.errorDescription?.contains("missing priceUsd") == true)
        }

        #expect(didThrowInvalidFeedError)
    }

    @Test func hostedEventCalendarFeedDecodesTimedAndAllDayEvents() throws {
        let data = Data(
            #"""
            {
              "schemaVersion": 1,
              "generatedAt": "2026-07-26T12:00:00.000Z",
              "count": 2,
              "sources": [
                {
                  "id": "barCitizen",
                  "name": "Bar Citizens International",
                  "url": "https://www.barcitizen.org/eventlist",
                  "status": "fresh",
                  "usedPreviousData": false
                }
              ],
              "events": [
                {
                  "id": "barcitizen:pax-west-2026",
                  "title": "PAX West 2026 Bar Citizen",
                  "category": "barCitizen",
                  "eventType": "inPerson",
                  "organizer": "Bar Citizens International",
                  "verification": "communityPublished",
                  "status": "scheduled",
                  "schedule": {
                    "kind": "timed",
                    "startsAt": "2026-09-04T18:00:00-07:00",
                    "endsAt": "2026-09-04T21:00:00-07:00",
                    "timeZone": "-07:00",
                    "originalTimeZone": "-07:00"
                  },
                  "location": {
                    "isOnline": false,
                    "name": "Stoup Brewery",
                    "city": "Seattle",
                    "region": "WA",
                    "countryCode": "US",
                    "formattedAddress": "1158 Broadway, Seattle, WA 98122, USA"
                  },
                  "summary": "Community meetup.",
                  "links": [
                    {
                      "role": "source",
                      "label": "Event details and RSVP",
                      "url": "https://www.barcitizen.org/event-details/pax-west-2026"
                    }
                  ],
                  "lastVerifiedAt": "2026-07-26T12:00:00.000Z"
                },
                {
                  "id": "official:foundation-festival-2026",
                  "title": "Foundation Festival 2026",
                  "category": "official",
                  "eventType": "online",
                  "organizer": "Cloud Imperium Games",
                  "verification": "cigPublished",
                  "dateConfidence": "anticipated",
                  "status": "scheduled",
                  "schedule": {
                    "kind": "allDay",
                    "startDate": "2026-07-29",
                    "endDateExclusive": "2026-08-13",
                    "timeZone": "UTC"
                  },
                  "location": {
                    "isOnline": true,
                    "name": "Star Citizen"
                  },
                  "summary": "Official online event.",
                  "links": [
                    {
                      "role": "source",
                      "label": "Official announcement",
                      "url": "https://robertsspaceindustries.com/en/comm-link/example"
                    }
                  ],
                  "lastVerifiedAt": "2026-07-26T12:00:00.000Z"
                }
              ]
            }
            """#.utf8
        )

        let feed = try HostedEventCalendarClient.decodeFeed(from: data)

        #expect(feed.count == 2)
        #expect(feed.events.first?.location.city == "Seattle")
        #expect(feed.events.first?.schedule.isAllDay == false)
        #expect(feed.events.last?.schedule.isAllDay == true)
        #expect(feed.events.last?.isAnticipated == true)
        #expect(feed.events.last?.sourceURL?.host == "robertsspaceindustries.com")
    }

    @Test func hostedEventCalendarFeedRejectsCountMismatch() throws {
        let data = Data(
            #"""
            {
              "schemaVersion": 1,
              "generatedAt": "2026-07-26T12:00:00Z",
              "count": 1,
              "sources": [],
              "events": []
            }
            """#.utf8
        )

        #expect(throws: HostedEventCalendarError.self) {
            try HostedEventCalendarClient.decodeFeed(from: data)
        }
    }

    @Test func sessionCookieRoundTripsBackToHTTPCookie() async throws {
        let expiresAt = Date(timeIntervalSince1970: 1_800_000_000)
        let sourceCookie = try #require(
            HTTPCookie(
                properties: [
                    .name: "Rsi-Token",
                    .value: "cookie-value",
                    .domain: ".robertsspaceindustries.com",
                    .path: "/",
                    .expires: expiresAt,
                    .secure: "TRUE",
                    HTTPCookiePropertyKey("HttpOnly"): "TRUE"
                ]
            )
        )

        let storedCookie = SessionCookie(sourceCookie)
        let rebuiltCookie = try #require(storedCookie.httpCookie)

        #expect(rebuiltCookie.name == sourceCookie.name)
        #expect(rebuiltCookie.value == sourceCookie.value)
        #expect(rebuiltCookie.domain == sourceCookie.domain)
        #expect(rebuiltCookie.path == sourceCookie.path)
        #expect(rebuiltCookie.expiresDate == expiresAt)
        #expect(rebuiltCookie.isSecure)
        #expect(rebuiltCookie.isHTTPOnly)
    }

    @Test func refreshedRSICookiesReplaceSavedValuesAndDiscardExpiredCookies() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let savedToken = SessionCookie(
            name: "Rsi-Token",
            value: "saved-token",
            domain: ".robertsspaceindustries.com",
            path: "/",
            expiresAt: now.addingTimeInterval(3_600),
            isSecure: true,
            isHTTPOnly: true,
            version: 0
        )
        let refreshedToken = SessionCookie(
            name: "rsi-token",
            value: "refreshed-token",
            domain: "robertsspaceindustries.com",
            path: "/",
            expiresAt: now.addingTimeInterval(7_200),
            isSecure: true,
            isHTTPOnly: true,
            version: 0
        )
        let expiredDevice = SessionCookie(
            name: "_rsi_device",
            value: "expired-device",
            domain: ".robertsspaceindustries.com",
            path: "/",
            expiresAt: now.addingTimeInterval(-1),
            isSecure: true,
            isHTTPOnly: true,
            version: 0
        )

        let mergedCookies = RSISessionCookieSet.merging(
            savedCookies: [savedToken, expiredDevice],
            refreshedCookies: [refreshedToken],
            now: now
        )

        #expect(mergedCookies.count == 1)
        #expect(mergedCookies.first?.value == "refreshed-token")
    }

    @Test func profileHandleResolverRejectsLoginIdentifiersAndUsesCitizenHandle() {
        let resolvedHandle = RSIProfileHandleResolver.resolve(
            from: ["pilot@example.invalid", "  Example-Pilot  ", "Fallback"]
        )

        #expect(resolvedHandle == "Example-Pilot")
        #expect(RSIProfileHandleResolver.normalizedHandle("RSI Account") == nil)
        #expect(RSIProfileHandleResolver.normalizedHandle("not a handle") == nil)
    }

    @Test func profileHeaderUsesSavedCitizenHandleInsteadOfLoginEmail() {
        let session = UserSession(handle: "PublicPilot", displayName: "pilot@example.invalid", email: "pilot@example.invalid",
            authMode: .rsiNativeLogin, notes: "Fixture", credentials: nil, cookies: [], createdAt: .now)
        #expect(RSIProfileHandleResolver.profileHandle(snapshotHandle: "pilot@example.invalid", session: session) == "PublicPilot")
        #expect(RSIProfileHandleResolver.profileHandle(snapshotHandle: "RefreshedPilot", session: session) == "RefreshedPilot")
        let unresolved = session.updatingProfile(handle: "pilot@example.invalid", displayName: "pilot@example.invalid", avatarURL: nil)
        #expect(RSIProfileHandleResolver.profileHandle(snapshotHandle: nil, session: unresolved) == nil)
    }

    @Test func accountRefreshRepairsEmailDisplayNameEvenWhenHandleAlreadyMatches() async throws {
        let session = UserSession(handle: "PublicPilot", displayName: "pilot@example.invalid", email: "pilot@example.invalid",
            authMode: .rsiNativeLogin, notes: "Fixture", credentials: AccountCredentials(loginIdentifier: "pilot@example.invalid", password: "fixture"),
            cookies: [], createdAt: Date(timeIntervalSince1970: 1))
        let base = PreviewHangarRepository.sampleSnapshot
        let snapshot = base.updatingAccount(accountHandle: "PublicPilot", accountDisplayName: "Sample Pilot", avatarURL: base.avatarURL,
            primaryOrganization: base.primaryOrganization, didRefreshPrimaryOrganization: base.didRefreshPrimaryOrganization, storeCreditUSD: base.storeCreditUSD,
            totalSpendUSD: base.totalSpendUSD, referralStats: base.referralStats)
        let store = FakeSessionStore(storedSnapshot: .init(activeSession: session, savedSessions: [session]))
        let repository = FakeHangarRepository(snapshot: snapshot, hangarSnapshot: snapshot, buybackSnapshot: snapshot, accountSnapshot: snapshot)
        let model = AppModel(environment: makeTestAppEnvironment(sessionStore: store,
            snapshotStore: FakeSnapshotStore(snapshot: snapshot), hangarRepository: repository))
        model.session = session
        model.savedSessions = [session]
        model.loadState = .loaded(snapshot)
        let generation = model.accountContextGeneration
        await model.refresh(scope: .account)
        await model.waitForAccountOperationJobs()
        let updated = try #require(model.session)
        #expect(updated.displayName == "Sample Pilot")
        #expect(updated.handle == "PublicPilot")
        #expect(updated.id == session.id)
        #expect(updated.accountKey == session.accountKey)
        #expect(updated.credentials == session.credentials)
        #expect(updated.email == session.email)
        #expect(model.accountContextGeneration == generation)
        #expect(await store.loadSnapshot().activeSession?.displayName == "Sample Pilot")
    }

    @Test func unavailableProfileRefreshPreservesKnownOrganizationAndHandle() throws {
        let knownOrganization = AccountOrganization(name: "Skewers Gentlemen's Club", rank: "President")
        let previousSnapshot = PreviewHangarRepository.sampleSnapshot.updatingAccount(
            accountHandle: "Example-Pilot",
            accountDisplayName: "Sample Pilot",
            avatarURL: nil,
            primaryOrganization: knownOrganization,
            didRefreshPrimaryOrganization: true,
            storeCreditUSD: 100,
            totalSpendUSD: 200,
            referralStats: .unavailable
        )
        let failedRefresh = PreviewHangarRepository.sampleSnapshot.updatingAccount(
            accountHandle: "pilot@example.invalid",
            avatarURL: nil,
            primaryOrganization: nil,
            didRefreshPrimaryOrganization: false,
            storeCreditUSD: 125,
            totalSpendUSD: 225,
            referralStats: .unavailable
        )

        let mergedSnapshot = failedRefresh.preservingUnavailableProfile(from: previousSnapshot)

        #expect(mergedSnapshot.accountHandle == "Example-Pilot")
        #expect(mergedSnapshot.accountDisplayName == "Sample Pilot")
        #expect(mergedSnapshot.primaryOrganization == knownOrganization)
        #expect(mergedSnapshot.didRefreshPrimaryOrganization)
        #expect(mergedSnapshot.storeCreditUSD == 125)
        #expect(mergedSnapshot.totalSpendUSD == 225)
        let persisted = try JSONEncoder().encode(mergedSnapshot)
        #expect(try JSONDecoder().decode(HangarSnapshot.self, from: persisted).accountDisplayName == "Sample Pilot")
    }

    @Test func legacySessionsDecodeWithFullAccess() throws {
        let original = makeUserSession(
            handle: "legacy",
            email: "legacy@example.com",
            loginIdentifier: "legacy@example.com",
            password: "secret",
            createdAt: Date(timeIntervalSince1970: 100)
        )
        let encoded = try JSONEncoder().encode(original)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "accessLevel")

        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(UserSession.self, from: legacyData)

        #expect(decoded.accessLevel == .full)
        #expect(decoded.hasStoredCredentials)
    }

    @Test func readOnlySessionsPersistWithoutCredentials() throws {
        let session = UserSession(
            handle: "readonly",
            displayName: "Read Only",
            email: "readonly@example.com",
            authMode: .rsiNativeLogin,
            accessLevel: .readOnly,
            notes: "",
            credentials: nil,
            cookies: [makeSessionCookie(name: "Rsi-Token", value: "token")],
            createdAt: Date(timeIntervalSince1970: 101)
        )

        let decoded = try JSONDecoder().decode(UserSession.self, from: JSONEncoder().encode(session))
        #expect(decoded.isReadOnly)
        #expect(!decoded.hasStoredCredentials)
        #expect(decoded.credentials == nil)
        #expect(decoded.updatingCookies([]).isReadOnly)
    }

    @Test func launcherResponseDecodesSessionAndDeviceTokens() throws {
        let data = Data(#"{"success":1,"code":"OK","msg":"Success","data":{"session_id":"session-token","device_id":"device-token"}}"#.utf8)
        let response = try JSONDecoder().decode(RSILauncherSignInResponse.self, from: data)

        #expect(response.succeeded)
        #expect(response.data?.sessionID == "session-token")
        #expect(response.data?.deviceID == "device-token")
    }

    @Test func readOnlyAccountCannotStartPasswordConfirmedMelt() async throws {
        let session = makeUserSession(
            handle: "readonly-action",
            email: "readonly-action@example.com",
            loginIdentifier: "readonly-action@example.com",
            password: "not-stored",
            createdAt: Date(timeIntervalSince1970: 102),
            accessLevel: .readOnly
        )
        let snapshot = PreviewHangarRepository.sampleSnapshot
        let appModel = AppModel(
            environment: makeTestAppEnvironment(
                sessionStore: FakeSessionStore(
                    storedSnapshot: StoredSessionsSnapshot(activeSession: session, savedSessions: [session])
                ),
                snapshotStore: FakeSnapshotStore(snapshot: snapshot),
                hangarRepository: FakeHangarRepository(hangarSnapshot: snapshot)
            )
        )
        appModel.session = session
        appModel.savedSessions = [session]
        appModel.loadState = .loaded(snapshot)
        let reclaimable = try #require(snapshot.packages.first { $0.canReclaim })
        let group = try #require([reclaimable].groupedForInventoryDisplay.first)

        do {
            try await appModel.melt(packageGroup: group, quantity: 1)
            Issue.record("Read-only melt unexpectedly succeeded")
        } catch let error as HangarAccountActionError {
            #expect(error == .readOnlySession)
        }
    }

    @Test func subscriptionEntitlementsClampRefreshWorkersByPlan() async throws {
        #expect(ProSubscriptionConfiguration.productIDs == Set(["0001", "0002", "HangarExpLTI"]))
        #expect(ProSubscriptionConfiguration.productIDOrder == ["0001", "0002", "HangarExpLTI"])
        #expect(ProSubscriptionConfiguration.isProDefaultsKey == "subscription.pro.isActive")
        #expect(ProSubscriptionConfiguration.activeProductIDsDefaultsKey == "subscription.pro.activeProductIDs")
        #expect(ProSubscriptionConfiguration.isLifetimeProductID("HangarExpLTI"))
        #expect(ProSubscriptionConfiguration.isSubscriptionProductID("0001"))
        #expect(ProSubscriptionConfiguration.isSubscriptionProductID("0002"))
        #expect(!ProSubscriptionConfiguration.isSubscriptionProductID("HangarExpLTI"))
        #expect(ProSubscriptionConfiguration.allowsPurchasing("HangarExpLTI", withActiveProductIDs: []))
        #expect(!ProSubscriptionConfiguration.allowsPurchasing("HangarExpLTI", withActiveProductIDs: ["0001"]))
        #expect(!ProSubscriptionConfiguration.allowsPurchasing("HangarExpLTI", withActiveProductIDs: ["0002"]))
        #expect(!ProSubscriptionConfiguration.allowsPurchasing("0001", withActiveProductIDs: ["HangarExpLTI"]))
        #expect(!ProSubscriptionConfiguration.allowsPurchasing("0002", withActiveProductIDs: ["HangarExpLTI"]))
        #expect(ProSubscriptionConfiguration.allowsPurchasing("0002", withActiveProductIDs: ["0001"]))
        #expect(!ProSubscriptionConfiguration.allowsPurchasing("unknown", withActiveProductIDs: []))
        let lifetimeDetails = ProSubscriptionDetails(
            productID: "HangarExpLTI",
            displayName: "Early Access for Life",
            nextRenewalDate: nil,
            expirationDate: nil,
            willAutoRenew: nil
        )
        #expect(lifetimeDetails.isLifetime)
        #expect(SyncPreferences.constrainedWorkerCount(10, isPro: false) == 2)
        #expect(SyncPreferences.constrainedWorkerCount(0, isPro: false) == 1)
        #expect(SyncPreferences.constrainedWorkerCount(10, isPro: true) == 10)
        #expect(SyncPreferences.constrainedWorkerCount(11, isPro: true) == 10)
        #expect(SyncPreferences.resolvedWorkerCount(configuredCount: 0, isPro: false, wasCustomized: false) == 2)
        #expect(SyncPreferences.resolvedWorkerCount(configuredCount: 0, isPro: true, wasCustomized: false) == 5)
        #expect(SyncPreferences.resolvedWorkerCount(configuredCount: 0, isPro: true, wasCustomized: true) == 5)
        #expect(SyncPreferences.resolvedWorkerCount(configuredCount: 2, isPro: true, wasCustomized: false) == 5)
        #expect(SyncPreferences.resolvedWorkerCount(configuredCount: 2, isPro: true, wasCustomized: true) == 2)
        #expect(SyncPreferences.resolvedWorkerCount(configuredCount: 7, isPro: true, wasCustomized: false) == 7)
        #expect(SyncPreferences.resolvedWorkerCount(configuredCount: 7, isPro: false, wasCustomized: false) == 2)
        #expect(ProSubscriptionConfiguration.savedAccountLimit(isPro: false) == 1)
        #expect(ProSubscriptionConfiguration.savedAccountLimit(isPro: true) == 10)

        let suiteName = "SubscriptionStoreTests-\(UUID().uuidString)"
        let userDefaults = try #require(UserDefaults(suiteName: suiteName))
        defer {
            userDefaults.removePersistentDomain(forName: suiteName)
        }
        userDefaults.set(["HangarExpLTI"], forKey: ProSubscriptionConfiguration.activeProductIDsDefaultsKey)

        let subscriptionStore = SubscriptionStore(userDefaults: userDefaults, storeKitEnabled: false)
        #expect(subscriptionStore.hasLifetimePro)
        #expect(!subscriptionStore.hasActiveProSubscription)

        userDefaults.removeObject(forKey: ProSubscriptionConfiguration.activeProductIDsDefaultsKey)
        userDefaults.set(true, forKey: ProSubscriptionConfiguration.isProDefaultsKey)

        let migratedLegacyStore = SubscriptionStore(userDefaults: userDefaults, storeKitEnabled: false)
        #expect(migratedLegacyStore.isPro)
        #expect(migratedLegacyStore.purchasedProductIDs == Set([ProSubscriptionConfiguration.monthlyProductID]))
    }

    @Test func inventoryAutoRefreshIntervalsResolveAndEvaluate() {
        let now = Date(timeIntervalSince1970: 10_000)
        let recentRefresh = now.addingTimeInterval(-60 * 60)
        let staleRefresh = now.addingTimeInterval(-4 * 24 * 60 * 60)

        #expect(
            SyncPreferences.resolvedInventoryAutoRefreshInterval(from: nil)
                == SyncPreferences.defaultInventoryAutoRefreshInterval
        )
        #expect(
            SyncPreferences.resolvedInventoryAutoRefreshInterval(from: "not-a-real-interval")
                == SyncPreferences.defaultInventoryAutoRefreshInterval
        )
        #expect(
            SyncPreferences.resolvedInventoryAutoRefreshInterval(from: SyncPreferences.InventoryAutoRefreshInterval.never.rawValue)
                == .never
        )

        #expect(
            SyncPreferences.shouldAutoRefreshInventory(
                lastRefreshAt: recentRefresh,
                interval: .everyLaunch,
                now: now
            )
        )
        #expect(
            SyncPreferences.shouldAutoRefreshInventory(
                lastRefreshAt: staleRefresh,
                interval: .threeDays,
                now: now
            )
        )
        #expect(
            !SyncPreferences.shouldAutoRefreshInventory(
                lastRefreshAt: recentRefresh,
                interval: .threeDays,
                now: now
            )
        )
        #expect(
            !SyncPreferences.shouldAutoRefreshInventory(
                lastRefreshAt: staleRefresh,
                interval: .never,
                now: now
            )
        )
    }

    @Test func hangarLogFetchModesRespectSubscriptionLimits() async throws {
        #expect(HangarLogFetchMode.initial.entryLimit(isPro: false) == 5)
        #expect(HangarLogFetchMode.initial.entryLimit(isPro: true) == 5)
        #expect(HangarLogFetchMode.expanded.entryLimit(isPro: false) == 5)
        #expect(HangarLogFetchMode.expanded.entryLimit(isPro: true) == 500)
    }

    @Test func hangarLogUpgradeContextInfersShipPathFromCCUTitles() async throws {
        let context = try #require(
            HangarLogUpgradeContext.inferred(
                from: [
                    "Zeus MR upgrade",
                    "Upgrade - Cutlass Black to Zeus Mk II MR CCU"
                ]
            )
        )

        #expect(context.sourceShipName == "Cutlass Black")
        #expect(context.targetShipName == "Zeus Mk II MR")
        #expect(context.upgradeName == "Cutlass Black to Zeus Mk II MR")
        #expect(context.summaryText == "Cutlass Black to Zeus Mk II MR")
    }

    @Test func hangarLogEntryDecodesLegacyCacheWithoutUpgradeContext() async throws {
        let json = #"""
        {
          "id": "legacy-upgrade-1",
          "occurredAt": "2026-04-18T12:00:00Z",
          "action": "APPLIED_UPGRADE",
          "itemName": "Legacy Upgrade",
          "operatorName": "CIG",
          "priceUSD": 190,
          "sourcePledgeID": "1002",
          "targetPledgeID": "1003",
          "reason": "Cutlass Black to Zeus Mk II MR CCU",
          "rawText": "#1003 - Upgrade applied: #1002 Cutlass Black to Zeus Mk II MR CCU, new value: $190.00 USD"
        }
        """#

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let entry = try decoder.decode(HangarLogEntry.self, from: Data(json.utf8))

        #expect(entry.action == .appliedUpgrade)
        #expect(entry.upgradeContext == nil)
        #expect(entry.targetPledgeID == "1003")
    }

    @Test func ccuPlannerBuildsLowestNewPurchaseChainFromHangarAndBuyback() throws {
        let catalogShips = CCUUpgradeCatalogShip.makeShips(from: makeCCUTestCatalog())
        let snapshot = makeCCUTestSnapshot(
            storeCreditUSD: 50,
            packages: [
                makeCCUTestUpgradePackage(
                    id: 100,
                    title: "Aurora MR to 300i Standard Upgrade",
                    source: "Aurora MR",
                    target: "300i",
                    currentValueUSD: 30,
                    meltValueUSD: 35
                ),
                makeCCUTestUpgradePackage(
                    id: 101,
                    title: "300i to Cutlass Black Warbond Upgrade",
                    source: "300i",
                    target: "Cutlass Black",
                    currentValueUSD: 50,
                    meltValueUSD: 20
                )
            ],
            buyback: [
                BuybackPledge(
                    id: 200,
                    title: "Cutlass Black to Zeus Mk II MR CCU",
                    recoveredValueUSD: 70,
                    addedToBuybackAt: Date(timeIntervalSince1970: 1_800),
                    notes: "Recovered from buy back."
                )
            ]
        )

        let source = try #require(catalogShips.first { $0.name == "Aurora MR" })
        let destination = try #require(catalogShips.first { $0.name == "Zeus Mk II MR" })
        let route = try #require(
            CCUUpgradePlanner.bestRoute(
                from: source,
                to: destination,
                snapshot: snapshot,
                catalogShips: catalogShips
            )
        )

        #expect(route.steps.map(\.kind) == [
            .hangarStandardMeltAboveCurrent,
            .hangarWarbond,
            .buyback
        ])
        #expect(route.totalNewPurchaseCostUSD == 80)
        #expect(route.totalStoreCreditNeededUSD == 0)
        #expect(route.totalNewMoneyNeededUSD == 80)
        #expect(route.sourceShipValueUSD == 30)
        #expect(route.totalEffectiveCostUSD == 165)
        #expect(route.totalSavingsUSD == 25)
        #expect(!route.hasUnavailableStoreStep)

        let buybackStep = try #require(route.steps.first { $0.kind == .buyback })
        let buybackPayment = try #require(route.paymentRequirement(for: buybackStep))
        #expect(buybackPayment.purchaseCostUSD == 80)
        #expect(buybackPayment.storeCreditUSD == 0)
        #expect(buybackPayment.newMoneyUSD == 80)
    }

    @Test func ccuPlannerChoosesHighestSavingOwnedWarbondUpgrade() throws {
        let catalogShips = CCUUpgradeCatalogShip.makeShips(from: makeCCUTestCatalog())
        let snapshot = makeCCUTestSnapshot(
            packages: [
                makeCCUTestUpgradePackage(
                    id: 100,
                    title: "300i to Cutlass Black Warbond Upgrade",
                    source: "300i",
                    target: "Cutlass Black",
                    currentValueUSD: 50,
                    meltValueUSD: 30
                ),
                makeCCUTestUpgradePackage(
                    id: 101,
                    title: "300i to Cutlass Black Warbond Upgrade - Best",
                    source: "300i",
                    target: "Cutlass Black",
                    currentValueUSD: 50,
                    meltValueUSD: 20
                )
            ],
            buyback: []
        )

        let source = try #require(catalogShips.first { $0.name == "300i" })
        let destination = try #require(catalogShips.first { $0.name == "Cutlass Black" })
        let route = try #require(
            CCUUpgradePlanner.bestRoute(
                from: source,
                to: destination,
                snapshot: snapshot,
                catalogShips: catalogShips
            )
        )

        #expect(route.steps.count == 1)
        #expect(route.steps.first?.title == "300i to Cutlass Black Warbond Upgrade - Best")
        #expect(route.steps.first?.effectiveCostUSD == 20)
        #expect(route.totalSavingsUSD == 30)
    }

    @Test func ccuPlannerWarnsWhenOnlyUnavailableStoreCCUCompletesRoute() throws {
        let catalogShips = CCUUpgradeCatalogShip.makeShips(from: makeCCUTestCatalog())
        let snapshot = makeCCUTestSnapshot(packages: [], buyback: [])

        let source = try #require(catalogShips.first { $0.name == "Aurora MR" })
        let destination = try #require(catalogShips.first { $0.name == "Zeus Mk II MR" })
        let route = try #require(
            CCUUpgradePlanner.bestRoute(
                from: source,
                to: destination,
                snapshot: snapshot,
                catalogShips: catalogShips
            )
        )

        #expect(route.steps.count == 1)
        #expect(route.steps.first?.kind == .unavailableStore)
        #expect(route.hasUnavailableStoreStep)
        #expect(route.totalNewPurchaseCostUSD == 160)
    }

    @Test func ccuPlannerUsesStoreInsteadOfNoSavingBuybackWhenStoreAvailable() throws {
        let catalogShips = CCUUpgradeCatalogShip.makeShips(from: makeCCUTestCatalog())
        let snapshot = makeCCUTestSnapshot(
            storeCreditUSD: 10,
            packages: [],
            buyback: [
                BuybackPledge(
                    id: 201,
                    title: "300i to Cutlass Black CCU",
                    recoveredValueUSD: 50,
                    addedToBuybackAt: Date(timeIntervalSince1970: 1_900),
                    notes: "Recovered from buy back."
                )
            ]
        )

        let source = try #require(catalogShips.first { $0.name == "300i" })
        let destination = try #require(catalogShips.first { $0.name == "Cutlass Black" })
        let route = try #require(
            CCUUpgradePlanner.bestRoute(
                from: source,
                to: destination,
                snapshot: snapshot,
                catalogShips: catalogShips
            )
        )

        #expect(route.steps.map(\.kind) == [.store])
        #expect(route.totalNewPurchaseCostUSD == 50)
        #expect(route.totalStoreCreditNeededUSD == 10)
        #expect(route.totalNewMoneyNeededUSD == 40)

        let storeStep = try #require(route.steps.first)
        let storePayment = try #require(route.paymentRequirement(for: storeStep))
        #expect(storePayment.purchaseCostUSD == 50)
        #expect(storePayment.storeCreditUSD == 10)
        #expect(storePayment.newMoneyUSD == 40)
    }

    @Test func ccuPlannerValuesBuybackUpgradeAtShipPriceDifference() throws {
        let catalogShips = CCUUpgradeCatalogShip.makeShips(from: makeCCUTestCatalog())
        let snapshot = makeCCUTestSnapshot(
            packages: [],
            buyback: [
                BuybackPledge(
                    id: 202,
                    title: "300i to Zeus Mk II MR CCU",
                    recoveredValueUSD: 0,
                    addedToBuybackAt: Date(timeIntervalSince1970: 2_000),
                    notes: "Recovered from buy back."
                )
            ]
        )

        let source = try #require(catalogShips.first { $0.name == "300i" })
        let destination = try #require(catalogShips.first { $0.name == "Zeus Mk II MR" })
        let route = try #require(
            CCUUpgradePlanner.bestRoute(
                from: source,
                to: destination,
                snapshot: snapshot,
                catalogShips: catalogShips
            )
        )

        #expect(route.steps.map(\.kind) == [.buyback])
        let buybackStep = try #require(route.steps.first)
        #expect(buybackStep.currentValueUSD == 130)
        #expect(buybackStep.effectiveCostUSD == 130)
        #expect(buybackStep.newPurchaseCostUSD == 130)
        #expect(route.totalSavingsUSD == 0)

        let payment = try #require(route.paymentRequirement(for: buybackStep))
        #expect(payment.purchaseCostUSD == 130)
        #expect(payment.storeCreditUSD == 0)
        #expect(payment.newMoneyUSD == 130)
    }

    @Test func ccuPlannerUsesStoreWarbondCCUAsNewMoneyOnlyPurchase() throws {
        let catalog = makeCCUTestCatalog(
            storeUpgradeOffers: [
                RSIShipCatalog.StoreUpgradeOffer(
                    id: "rsi-upgrade-sku-9001",
                    skuID: 9001,
                    title: "Warbond Edition",
                    targetShipID: 3,
                    targetShipName: "Cutlass Black",
                    targetShipMSRPUSD: 110,
                    priceUSD: 95,
                    savingsUSD: 15,
                    available: true,
                    unlimitedStock: true,
                    availableStock: 0
                )
            ]
        )
        let catalogShips = CCUUpgradeCatalogShip.makeShips(from: catalog)
        let snapshot = makeCCUTestSnapshot(storeCreditUSD: 100, packages: [], buyback: [])

        let source = try #require(catalogShips.first { $0.name == "Aurora MR" })
        let destination = try #require(catalogShips.first { $0.name == "Cutlass Black" })
        let route = try #require(
            CCUUpgradePlanner.bestRoute(
                from: source,
                to: destination,
                snapshot: snapshot,
                catalogShips: catalogShips,
                storeUpgradeOffers: catalog.storeUpgradeOffers
            )
        )

        #expect(route.steps.map(\.kind) == [.storeWarbond])
        #expect(route.totalNewPurchaseCostUSD == 65)
        #expect(route.totalStoreCreditNeededUSD == 0)
        #expect(route.totalNewMoneyNeededUSD == 65)
        #expect(route.sourceShipValueUSD == 30)
        #expect(route.totalEffectiveCostUSD == 95)
        #expect(route.totalSavingsUSD == 15)

        let storeWarbondStep = try #require(route.steps.first)
        let payment = try #require(route.paymentRequirement(for: storeWarbondStep))
        #expect(payment.purchaseCostUSD == 65)
        #expect(payment.storeCreditUSD == 0)
        #expect(payment.newMoneyUSD == 65)
    }

    @Test func ccuPlannerSuppressesStandardStoreCCUWhenStoreWarbondExistsForSamePath() throws {
        let catalog = makeCCUTestCatalog(
            additionalShips: [
                makeCCUTestCatalogShip(
                    id: 5,
                    name: "Hercules Starlifter A2",
                    manufacturer: "Crusader",
                    msrpUSD: 750,
                    storeAvailable: true
                ),
                makeCCUTestCatalogShip(
                    id: 6,
                    name: "Polaris",
                    manufacturer: "RSI",
                    msrpUSD: 975,
                    storeAvailable: true
                )
            ],
            storeUpgradeOffers: [
                RSIShipCatalog.StoreUpgradeOffer(
                    id: "rsi-upgrade-sku-9901",
                    skuID: 9901,
                    title: "Warbond Edition",
                    targetShipID: 6,
                    targetShipName: "Polaris",
                    targetShipMSRPUSD: 975,
                    priceUSD: 950,
                    savingsUSD: 25,
                    available: true,
                    unlimitedStock: true,
                    availableStock: 0
                )
            ]
        )
        let catalogShips = CCUUpgradeCatalogShip.makeShips(from: catalog)
        let snapshot = makeCCUTestSnapshot(storeCreditUSD: 500, packages: [], buyback: [])

        let source = try #require(catalogShips.first { $0.name == "Hercules Starlifter A2" })
        let destination = try #require(catalogShips.first { $0.name == "Polaris" })
        let shipIndex = CCUUpgradeShipIndex(ships: catalogShips)
        let samePathStoreCandidates = CCUUpgradePlanner.allCandidates(
            snapshot: snapshot,
            shipIndex: shipIndex,
            storeUpgradeOffers: catalog.storeUpgradeOffers
        )
            .filter {
                $0.sourceShip.key == source.key
                    && $0.targetShip.key == destination.key
                    && ($0.kind == .storeWarbond || $0.kind == .store)
            }

        #expect(samePathStoreCandidates.map(\.kind) == [.storeWarbond])

        let route = try #require(
            CCUUpgradePlanner.bestRoute(
                from: source,
                to: destination,
                snapshot: snapshot,
                catalogShips: catalogShips,
                storeUpgradeOffers: catalog.storeUpgradeOffers
            )
        )

        #expect(route.steps.map(\.kind) == [.storeWarbond])
        #expect(route.totalNewPurchaseCostUSD == 200)
        #expect(route.totalStoreCreditNeededUSD == 0)
        #expect(route.totalNewMoneyNeededUSD == 200)
        #expect(route.totalSavingsUSD == 25)
    }

    @Test func ccuPlannerUsesOwnedSourceShipMeltValue() throws {
        let catalogShips = CCUUpgradeCatalogShip.makeShips(from: makeCCUTestCatalog())
        let snapshot = makeCCUTestSnapshot(
            fleet: [makeCCUTestFleetShip(id: 1, name: "300i", meltValueUSD: 45)],
            packages: [],
            buyback: []
        )
        let source = try #require(catalogShips.first { $0.name == "300i" })
        let destination = try #require(catalogShips.first { $0.name == "Cutlass Black" })

        let route = try #require(CCUUpgradePlanner.bestRoute(
            from: source,
            to: destination,
            snapshot: snapshot,
            catalogShips: catalogShips
        ))

        #expect(route.sourceShipValueUSD == 45)
        #expect(route.totalEffectiveCostUSD == 95)
        #expect(route.totalSavingsUSD == 15)
    }

    @Test func ccuPlannerRequiresSelectionForDifferentOwnedSourceValues() throws {
        let catalogShips = CCUUpgradeCatalogShip.makeShips(from: makeCCUTestCatalog())
        let snapshot = makeCCUTestSnapshot(
            fleet: [
                makeCCUTestFleetShip(id: 1, name: "300i", meltValueUSD: 40),
                makeCCUTestFleetShip(id: 2, name: "300i", meltValueUSD: 50)
            ],
            packages: [],
            buyback: []
        )
        let source = try #require(catalogShips.first { $0.name == "300i" })
        let destination = try #require(catalogShips.first { $0.name == "Cutlass Black" })

        #expect(CCUUpgradePlanner.bestRoute(
            from: source,
            to: destination,
            snapshot: snapshot,
            catalogShips: catalogShips
        ) == nil)

        let route = try #require(CCUUpgradePlanner.bestRoute(
            from: source,
            to: destination,
            snapshot: snapshot,
            catalogShips: catalogShips,
            selectedSourceMeltValueUSD: 50
        ))
        #expect(route.sourceShipValueUSD == 50)
        #expect(route.totalEffectiveCostUSD == 100)
    }

    @Test func ccuPlannerExcludesTheWholeShipPairAndRestoresIt() throws {
        let catalogShips = CCUUpgradeCatalogShip.makeShips(from: makeCCUTestCatalog())
        let snapshot = makeCCUTestSnapshot(
            packages: [
                makeCCUTestUpgradePackage(
                    id: 100,
                    title: "300i to Cutlass Black Best Upgrade",
                    source: "300i",
                    target: "Cutlass Black",
                    currentValueUSD: 50,
                    meltValueUSD: 20
                ),
                makeCCUTestUpgradePackage(
                    id: 101,
                    title: "300i to Cutlass Black Alternate Upgrade",
                    source: "300i",
                    target: "Cutlass Black",
                    currentValueUSD: 50,
                    meltValueUSD: 30
                )
            ],
            buyback: []
        )
        let source = try #require(catalogShips.first { $0.name == "300i" })
        let destination = try #require(catalogShips.first { $0.name == "Cutlass Black" })
        let originalRoute = try #require(CCUUpgradePlanner.bestRoute(
            from: source,
            to: destination,
            snapshot: snapshot,
            catalogShips: catalogShips
        ))
        let excludedPath = try #require(originalRoute.steps.first?.path)

        let recalculatedRoute = CCUUpgradePlanner.bestRoute(
            from: source, to: destination, snapshot: snapshot, catalogShips: catalogShips,
            excludedPaths: [excludedPath])
        #expect(recalculatedRoute == nil)
        #expect(CCUUpgradePlanner.bestRoute(from: source, to: destination, snapshot: snapshot,
            catalogShips: catalogShips) == originalRoute)
    }

    @Test func ccuPlannerExcludesTenCopiesAcrossPricesAndKindsWithoutExcludingOtherPairs() throws {
        let ships = CCUUpgradeCatalogShip.makeShips(from: makeCCUTestCatalog())
        let copies = (0..<10).map { index in
            makeCCUTestUpgradePackage(id: 100 + index, title: "300i to Cutlass Black Upgrade",
                source: "300i", target: "Cutlass Black", currentValueUSD: 50,
                meltValueUSD: [Decimal(10), 20, 50, 60][index % 4])
        }
        let other = makeCCUTestUpgradePackage(id: 999, title: "Cutlass Black to Zeus Mk II MR Upgrade",
            source: "Cutlass Black", target: "Zeus Mk II MR", currentValueUSD: 80, meltValueUSD: 1)
        let snapshot = makeCCUTestSnapshot(packages: copies + [other], buyback: [])
        let source = try #require(ships.first { $0.name == "Aurora MR" })
        let target = try #require(ships.first { $0.name == "Zeus Mk II MR" })
        let original = try #require(CCUUpgradePlanner.bestRoute(from: source, to: target, snapshot: snapshot, catalogShips: ships))
        let excluded = try #require(original.steps.first { $0.sourceShip.name == "300i" }).path
        let revised = try #require(CCUUpgradePlanner.bestRoute(from: source, to: target, snapshot: snapshot,
            catalogShips: ships, excludedPaths: [excluded]))
        #expect(!revised.steps.contains { $0.path == excluded })
        #expect(revised.steps.contains { $0.referenceID == "#999" })
        #expect(revised.totalEffectiveCostUSD == 111)
        #expect(CCUUpgradePlanner.bestRoute(from: source, to: target, snapshot: snapshot, catalogShips: ships) == original)
    }

    @Test func ccuPlannerExcludesDuplicateBuybacksAndSamePairStoreFallback() throws {
        let ships = CCUUpgradeCatalogShip.makeShips(from: makeCCUTestCatalog())
        let buybacks = (0..<10).map { index in
            BuybackPledge(id: 200 + index, title: "Cutlass Black to Zeus Mk II MR Upgrade",
                recoveredValueUSD: 80, addedToBuybackAt: .distantPast, notes: "Ship Upgrade")
        }
        let snapshot = makeCCUTestSnapshot(packages: [], buyback: buybacks)
        let source = try #require(ships.first { $0.name == "Cutlass Black" })
        let target = try #require(ships.first { $0.name == "Zeus Mk II MR" })
        let original = try #require(CCUUpgradePlanner.bestRoute(from: source, to: target, snapshot: snapshot, catalogShips: ships))
        let path = try #require(original.steps.first).path
        #expect(CCUUpgradePlanner.bestRoute(from: source, to: target, snapshot: snapshot, catalogShips: ships,
            excludedPaths: [path]) == nil)
    }

    @Test func ccuShipNamesRoutesTitlesAndSearchUseSelectedLanguageWithoutChangingIdentity() throws {
        let dictionary = try HangarItemTranslationDictionary(locale: "zh-Hans", version: 1, generatedAt: nil, entries: [
            .init(source: "300i", translation: "三百i", kind: "ship", aliases: []),
            .init(source: "Cutlass Black", translation: "弯刀黑", kind: "ship", aliases: [])])
        let cn = HangarItemTranslator(language: .simplifiedChinese, dictionary: dictionary)
        let ships = CCUUpgradeCatalogShip.makeShips(from: makeCCUTestCatalog())
        let source = try #require(ships.first { $0.name == "300i" })
        let target = try #require(ships.first { $0.name == "Cutlass Black" })
        let candidate = CCUUpgradeCandidate(id: "fixture", sourceShip: source, targetShip: target,
            title: "300i to Cutlass Black Upgrade", kind: .hangarWarbond, currentValueUSD: 50,
            effectiveCostUSD: 10, newPurchaseCostUSD: 0, referenceID: nil)
        #expect(source.displayName(using: cn) == "三百i")
        #expect(target.searchHaystack(using: cn).contains("弯刀黑"))
        #expect(target.searchHaystack(using: cn).contains("cutlass black"))
        #expect(candidate.routeValueText(using: cn) == "三百i -> 弯刀黑")
        #expect(candidate.displayTitle(using: cn).contains("弯刀黑"))
        #expect(candidate.routeValueText(using: .original) == "300i -> Cutlass Black")
        #expect(candidate.sourceShip.key == source.key && candidate.sourceShip.name == "300i")
        #expect(ships.first { $0.name == "Aurora MR" }?.displayName(using: cn) == "Aurora MR")
    }

    @Test func fileSnapshotStorePersistsSnapshotsByAccountKey() async throws {
        let tempDirectory = resources.temporaryDirectory()
        let store = FileSnapshotStore(directoryURL: tempDirectory)
        let session = makeUserSession(
            handle: "citizen-cache",
            email: "cache@example.com",
            loginIdentifier: "cache@example.com",
            password: "secret-cache",
            createdAt: Date(timeIntervalSince1970: 400)
        )
        let snapshot = PreviewHangarRepository.sampleSnapshot

        try await store.save(snapshot, for: session)
        let restoredSnapshot = try await store.load(for: session)

        #expect(restoredSnapshot == snapshot)

        try await store.delete(for: session)
        let deletedSnapshot = try await store.load(for: session)

        #expect(deletedSnapshot == nil)
    }

    @Test func trustedDeviceDurationIncludesYearOption() async throws {
        #expect(TrustedDeviceDuration.allCases.contains(.year))
        #expect(TrustedDeviceDuration.year.displayName == "1 year")
    }

    @Test func refreshProgressCalculatesFractionWhenTotalUnitsAreKnown() async throws {
        let progress = RefreshProgress(
            stage: .pledges,
            stepNumber: 2,
            stepCount: 4,
            detail: "Finished page 2 of 5. 100 pledges synced so far.",
            completedUnitCount: 2,
            totalUnitCount: 5
        )

        #expect(progress.stepLabel == "Step 2 of 4")
        #expect(progress.fractionCompleted == 0.4)
        #expect(!progress.isFinalStepComplete)
    }

    @Test func refreshProgressOnlyCompletesOnTheFinalFinishedStep() async throws {
        let completedProgress = RefreshProgress(
            stage: .account,
            stepNumber: 2,
            stepCount: 2,
            detail: "Account overview sync complete.",
            completedUnitCount: 1,
            totalUnitCount: 1
        )
        let earlierStep = RefreshProgress(
            stage: .account,
            stepNumber: 1,
            stepCount: 2,
            detail: "First account step complete.",
            completedUnitCount: 1,
            totalUnitCount: 1
        )

        #expect(completedProgress.isFinalStepComplete)
        #expect(!earlierStep.isFinalStepComplete)
    }

    @Test func storeCreditParserTreatsStructuredValuesAsMinorUnits() async throws {
        #expect(RSIStoreCreditParser.parseStructuredMinorUnits("1554700") == Decimal(string: "15547"))
        #expect(RSIStoreCreditParser.parseStructuredMinorUnits("1234") == Decimal(string: "12.34"))
    }

    @Test func storeCreditParserKeepsFormattedCurrencyTextAsDisplayedAmount() async throws {
        #expect(RSIStoreCreditParser.parseCurrencyText("$15,547.00 USD") == Decimal(string: "15547"))
    }

    @Test func authenticationDebugFormatterIncludesJavaScriptDetails() async throws {
        let error = NSError(
            domain: WKErrorDomain,
            code: WKError.Code.javaScriptExceptionOccurred.rawValue,
            userInfo: [
                NSLocalizedDescriptionKey: "A JavaScript exception occurred",
                "WKJavaScriptExceptionMessage": "Can't find variable: arguments",
                "WKJavaScriptExceptionLineNumber": 1,
                "WKJavaScriptExceptionColumnNumber": 18
            ]
        )

        let presentation = AuthenticationDebugFormatter.present(error)

        #expect(presentation.message == "JavaScript error: Can't find variable: arguments (line 1, column 18)")
        #expect(presentation.debugDetails?.contains("javaScriptExceptionOccurred") == true)
        #expect(presentation.debugDetails?.contains("Can't find variable: arguments") == true)
    }

    @Test func authenticationDebugFormatterOmitsRawRSIResponseBodyForUnexpectedResponses() async throws {
        let error = NSError(
            domain: "RSIAuthService",
            code: 200,
            userInfo: [
                NSLocalizedDescriptionKey: "RSI returned a response the app could not decode yet.",
                "RSIResponseBody": #"{"errors":[{"message":"SomethingNew","extensions":{"details":{"reason":"backend surprise"}}}]}"#
            ]
        )

        let presentation = AuthenticationDebugFormatter.present(error)

        #expect(presentation.message.contains("RSI returned a response the app could not decode yet."))
        #expect(!presentation.message.contains("SomethingNew"))
        #expect(presentation.debugDetails?.contains("backend surprise") != true)
    }

    @Test func verificationCodesNormalizeToUppercaseAlphanumericCharacters() async throws {
        let normalized = AuthenticationViewModel.normalizedVerificationCode(" ab-12cd_34 ")

        #expect(normalized == "AB12CD34")
    }

    @Test func hangarPackageRecognizesLifetimeInsuranceAndUpgrades() async throws {
        let package = HangarPackage(
            id: 1,
            title: "Exploration Bundle",
            status: "Attributed",
            insurance: "LTI",
            acquiredAt: .now,
            originalValueUSD: 250,
            currentValueUSD: 250,
            canGift: true,
            canReclaim: true,
            canUpgrade: true,
            contents: [
                PackageItem(
                    id: "ship-1",
                    title: "Cutlass Black",
                    detail: "Ship",
                    category: .ship,
                    imageURL: nil,
                    upgradePricing: nil
                ),
                PackageItem(
                    id: "upgrade-1",
                    title: "Upgrade - Cutlass Black to Zeus Mk II MR CCU",
                    detail: "Upgrade",
                    category: .upgrade,
                    imageURL: nil,
                    upgradePricing: nil
                )
            ]
        )

        #expect(package.hasLifetimeInsurance)
        #expect(package.hasUpgradeItems)
        #expect(!package.isMultiShipPackage)
    }

    @Test func genericUpgradeableShipDoesNotSurfaceOwnedUpgradeActionWithoutMetadata() async throws {
        let package = HangarPackage(
            id: 11,
            title: "Standalone Ship - Hornet Ghost",
            status: "Attributed",
            insurance: "LTI",
            acquiredAt: .now,
            originalValueUSD: 185,
            currentValueUSD: 185,
            canGift: true,
            canReclaim: true,
            canUpgrade: true,
            upgradeMetadata: nil,
            contents: [
                PackageItem(
                    id: "ship-11",
                    title: "F7C-S Hornet Ghost Mk II",
                    detail: "Standalone Ship",
                    category: .ship,
                    imageURL: nil,
                    upgradePricing: nil
                )
            ]
        )

        #expect(package.canUpgrade)
        #expect(!package.isOwnedUpgradeItem)
        #expect(!package.canApplyStoredUpgrade)
    }

    @Test func hornetLegacyPackageTitleDoesNotTriggerFalseUpgradedDetection() async throws {
        let package = HangarPackage(
            id: 81560414,
            title: "Standalone Ships - F7C-S Hornet Mk II - Ghost",
            status: "Attributed",
            insurance: "LTI",
            insuranceOptions: ["LTI"],
            acquiredAt: Date(timeIntervalSince1970: 1_737_244_800),
            originalValueUSD: 132,
            currentValueUSD: 185,
            canGift: true,
            canReclaim: true,
            canUpgrade: false,
            packageThumbnailURL: URL(string: "https://example.com/package.jpg"),
            contents: [
                PackageItem(
                    id: "81560414-0",
                    title: "F7C-S Hornet Ghost Mk II",
                    detail: "Anvil Aerospace (ANVL)",
                    category: .ship,
                    imageURL: URL(string: "https://example.com/ghost.jpg"),
                    upgradePricing: nil
                ),
                PackageItem(
                    id: "81560414-1",
                    title: "Lifetime Insurance",
                    detail: "Insurance",
                    category: .perk,
                    imageURL: nil,
                    upgradePricing: nil
                )
            ]
        )

        #expect(!package.isUpgradedShipPledge)
        #expect(package.upgradedShipDisplayTitle == nil)
    }

    @Test func standaloneLTIShipWithoutUpgradesIsOriginalConceptShip() async throws {
        let package = HangarPackage(
            id: 101,
            title: "Standalone Ships - Fortune with Silverado Paint",
            status: "Attributed",
            insurance: "LTI",
            insuranceOptions: ["LTI"],
            acquiredAt: .now,
            originalValueUSD: 275,
            currentValueUSD: 300,
            canGift: true,
            canReclaim: true,
            canUpgrade: false,
            contents: [
                PackageItem(
                    id: "ship-101",
                    title: "Fortune",
                    detail: "MISC",
                    category: .ship,
                    imageURL: nil,
                    upgradePricing: nil
                ),
                PackageItem(
                    id: "paint-101",
                    title: "Silverado Paint",
                    detail: "Paint",
                    category: .flair,
                    imageURL: nil,
                    upgradePricing: nil
                ),
                PackageItem(
                    id: "insurance-101",
                    title: "Lifetime Insurance",
                    detail: "Insurance",
                    category: .perk,
                    imageURL: nil,
                    upgradePricing: nil
                )
            ]
        )

        #expect(package.isOriginalConceptShip)
    }

    @Test func upgradedOrUpgradeContainingPledgesAreNotOriginalConceptShips() async throws {
        let upgradedPackage = HangarPackage(
            id: 102,
            title: "Standalone Ships - UTV plus Wilderness Camo Paint",
            status: "Attributed",
            insurance: "LTI",
            insuranceOptions: ["LTI"],
            acquiredAt: .now,
            originalValueUSD: 35,
            currentValueUSD: 40,
            canGift: true,
            canReclaim: true,
            canUpgrade: false,
            isUpgradedStatusFlag: true,
            contents: [
                PackageItem(
                    id: "ship-102",
                    title: "Mustang Gamma",
                    detail: "Consolidated Outland (CNOU)",
                    category: .ship,
                    imageURL: nil,
                    upgradePricing: nil
                )
            ]
        )
        let upgradePackage = HangarPackage(
            id: 103,
            title: "Standalone Ships - Aurora MR with Upgrade",
            status: "Attributed",
            insurance: "LTI",
            insuranceOptions: ["LTI"],
            acquiredAt: .now,
            originalValueUSD: 30,
            currentValueUSD: 45,
            canGift: true,
            canReclaim: true,
            canUpgrade: false,
            contents: [
                PackageItem(
                    id: "ship-103",
                    title: "Aurora MR",
                    detail: "Roberts Space Industries",
                    category: .ship,
                    imageURL: nil,
                    upgradePricing: nil
                ),
                PackageItem(
                    id: "upgrade-103",
                    title: "Aurora MR to 300i Upgrade",
                    detail: "Upgrade",
                    category: .upgrade,
                    imageURL: nil,
                    upgradePricing: nil
                )
            ]
        )

        #expect(!upgradedPackage.isOriginalConceptShip)
        #expect(!upgradePackage.isOriginalConceptShip)
    }

    @Test func missingUpgradedStatusFlagDoesNotMarkPledgeAsUpgraded() async throws {
        let package = HangarPackage(
            id: 101,
            title: "Standalone Ships - UTV plus Wilderness Camo Paint",
            status: "Attributed",
            insurance: "LTI",
            insuranceOptions: ["LTI"],
            acquiredAt: .now,
            originalValueUSD: 35,
            currentValueUSD: 40,
            canGift: true,
            canReclaim: true,
            canUpgrade: false,
            contents: [
                PackageItem(
                    id: "ship-101",
                    title: "Mustang Gamma",
                    detail: "Consolidated Outland (CNOU)",
                    category: .ship,
                    imageURL: nil,
                    upgradePricing: nil
                ),
                PackageItem(
                    id: "insurance-101",
                    title: "Lifetime Insurance",
                    detail: "Insurance",
                    category: .perk,
                    imageURL: nil,
                    upgradePricing: nil
                )
            ]
        )

        #expect(!package.isUpgradedShipPledge)
        #expect(package.upgradedShipDisplayTitle == nil)
    }

    @Test func explicitNonUpgradedStatusKeepsPledgeMarkedAsBase() async throws {
        let package = HangarPackage(
            id: 81560414,
            title: "Standalone Ships - F7C-S Hornet Mk II - Ghost",
            status: "Attributed",
            insurance: "LTI",
            insuranceOptions: ["LTI"],
            acquiredAt: Date(timeIntervalSince1970: 1_737_244_800),
            originalValueUSD: 132,
            currentValueUSD: 185,
            canGift: true,
            canReclaim: true,
            canUpgrade: false,
            isUpgradedStatusFlag: false,
            packageThumbnailURL: URL(string: "https://example.com/package.jpg"),
            contents: [
                PackageItem(
                    id: "81560414-0",
                    title: "F7C-S Hornet Ghost Mk II",
                    detail: "Anvil Aerospace (ANVL)",
                    category: .ship,
                    imageURL: URL(string: "https://example.com/ghost.jpg"),
                    upgradePricing: nil
                ),
                PackageItem(
                    id: "81560414-1",
                    title: "Lifetime Insurance",
                    detail: "Insurance",
                    category: .perk,
                    imageURL: nil,
                    upgradePricing: nil
                )
            ]
        )

        #expect(!package.isUpgradedShipPledge)
        #expect(package.upgradedShipDisplayTitle == nil)
    }

    @Test func explicitUpgradedStatusMarksPledgeAsUpgraded() async throws {
        let package = HangarPackage(
            id: 101,
            title: "Standalone Ships - UTV plus Wilderness Camo Paint",
            status: "Attributed",
            insurance: "LTI",
            insuranceOptions: ["LTI"],
            acquiredAt: .now,
            originalValueUSD: 35,
            currentValueUSD: 40,
            canGift: true,
            canReclaim: true,
            canUpgrade: false,
            isUpgradedStatusFlag: true,
            contents: [
                PackageItem(
                    id: "ship-101",
                    title: "Mustang Gamma",
                    detail: "Consolidated Outland (CNOU)",
                    category: .ship,
                    imageURL: nil,
                    upgradePricing: nil
                ),
                PackageItem(
                    id: "insurance-101",
                    title: "Lifetime Insurance",
                    detail: "Insurance",
                    category: .perk,
                    imageURL: nil,
                    upgradePricing: nil
                )
            ]
        )

        #expect(package.isUpgradedShipPledge)
        #expect(package.upgradedShipDisplayTitle == "Mustang Gamma")
    }

    @Test func ownedUpgradeItemSurfacesStoredUpgradeActionWhenMetadataExists() async throws {
        let package = HangarPackage(
            id: 12,
            title: "Upgrade - Gladius to Hawk Imperator Subscribers Edition",
            status: "Attributed",
            insurance: "Unknown",
            acquiredAt: .now,
            originalValueUSD: 10,
            currentValueUSD: 10,
            canGift: true,
            canReclaim: true,
            canUpgrade: false,
            upgradeMetadata: HangarPackage.UpgradeMetadata(
                id: 501,
                name: "Gladius to Hawk Imperator Subscribers Edition",
                upgradeType: "ship_upgrade",
                matchItems: [
                    .init(id: 201, name: "Gladius")
                ],
                targetItems: [
                    .init(id: 202, name: "Hawk Imperator Subscribers Edition")
                ]
            ),
            contents: [
                PackageItem(
                    id: "upgrade-12",
                    title: "Upgrade - Gladius to Hawk Imperator Subscribers Edition",
                    detail: "Ship upgrade",
                    category: .upgrade,
                    imageURL: nil,
                    upgradePricing: nil
                )
            ]
        )

        #expect(package.isOwnedUpgradeItem)
        #expect(package.canApplyStoredUpgrade)
    }

    @Test func upgradeOnlyPledgeHidesUnknownInsurance() async throws {
        let package = HangarPackage(
            id: 90,
            title: "Upgrade - Cutlass Black to Zeus Mk II MR CCU",
            status: "Attributed",
            insurance: "Unknown",
            acquiredAt: .now,
            originalValueUSD: 15,
            currentValueUSD: 30,
            canGift: false,
            canReclaim: true,
            canUpgrade: false,
            contents: [
                PackageItem(
                    id: "90-1",
                    title: "Upgrade - Cutlass Black to Zeus Mk II MR CCU",
                    detail: "Ship upgrade",
                    category: .upgrade,
                    imageURL: nil,
                    upgradePricing: nil
                )
            ]
        )

        #expect(package.isUpgradeOnlyPledge)
        #expect(package.displayedInsurance == nil)
    }

    @Test func upgradeOnlyPledgeShowsExplicitInsuranceWhenPresent() async throws {
        let package = HangarPackage(
            id: 91,
            title: "Upgrade - Hull C to Carrack CCU",
            status: "Attributed",
            insurance: "LTI",
            acquiredAt: .now,
            originalValueUSD: 50,
            currentValueUSD: 100,
            canGift: false,
            canReclaim: true,
            canUpgrade: false,
            contents: [
                PackageItem(
                    id: "91-1",
                    title: "Upgrade - Hull C to Carrack CCU",
                    detail: "Ship upgrade with Lifetime Insurance",
                    category: .upgrade,
                    imageURL: nil,
                    upgradePricing: nil
                )
            ]
        )

        #expect(package.isUpgradeOnlyPledge)
        #expect(package.displayedInsurance == "LTI")
    }

    @Test func lifetimeInsuranceDetectionDoesNotMatchUltiFlexSubstring() async throws {
        #expect(!HangarPackage.containsLifetimeInsuranceToken("UltiFlex Novian 'Xy'kara' Crossbow"))
        #expect(HangarPackage.containsLifetimeInsuranceToken("LTI"))
        #expect(HangarPackage.containsLifetimeInsuranceToken("Lifetime Insurance"))

        let normalizedLevels = HangarPackage.normalizedInsuranceLevels([
            "Syulen - Xy'kara Paint",
            "UltiFlex Novian 'Xy'kara' Crossbow",
            "Syang Fabrications Xy'kara Helmet"
        ])
        #expect(!normalizedLevels.contains("LTI"))

        let cachedGearPackage = HangarPackage(
            id: 108990477,
            title: "Gear - Xy'kara - Bundle",
            status: "Attributed",
            insurance: "LTI",
            insuranceOptions: ["LTI"],
            acquiredAt: .now,
            originalValueUSD: 20,
            currentValueUSD: 20,
            canGift: true,
            canReclaim: true,
            canUpgrade: false,
            contents: [
                PackageItem(
                    id: "108990477-0",
                    title: "Syulen - Xy'kara Paint",
                    detail: "Gatac Manufacture ( GAMA )",
                    category: .flair,
                    imageURL: nil,
                    upgradePricing: nil
                ),
                PackageItem(
                    id: "108990477-1",
                    title: "UltiFlex Novian 'Xy'kara' Crossbow",
                    detail: "Unknown",
                    category: .perk,
                    imageURL: nil,
                    upgradePricing: nil
                )
            ]
        )

        #expect(!cachedGearPackage.hasInsuranceBearingContent)
        #expect(!cachedGearPackage.hasLifetimeInsurance)
        #expect(cachedGearPackage.displayedInsurance == nil)
    }

    @Test func upgradeOnlyPledgePrefersHighestInsuranceButKeepsAllLevelsForDetails() async throws {
        let package = HangarPackage(
            id: 92,
            title: "Upgrade - Corsair to Polaris CCU",
            status: "Attributed",
            insurance: "LTI",
            insuranceOptions: ["6 months", "120 months", "LTI"],
            acquiredAt: .now,
            originalValueUSD: 75,
            currentValueUSD: 225,
            canGift: false,
            canReclaim: true,
            canUpgrade: false,
            contents: [
                PackageItem(
                    id: "92-1",
                    title: "Upgrade - Corsair to Polaris CCU",
                    detail: "Includes multiple insurance tiers",
                    category: .upgrade,
                    imageURL: nil,
                    upgradePricing: nil
                )
            ]
        )

        #expect(package.displayedInsurance == "LTI")
        #expect(package.detailInsuranceText == "LTI, 120M, 6M")
        #expect(package.searchableInsuranceText.contains("120 months"))
    }

    @Test func hangarPackageDecodesLegacySnapshotWithoutInsuranceOptions() async throws {
        let json = #"""
        {
          "id": 93,
          "title": "Legacy Package",
          "status": "Attributed",
          "insurance": "120 months",
          "acquiredAt": "2026-04-18T12:00:00Z",
          "originalValueUSD": 60,
          "currentValueUSD": 60,
          "canGift": false,
          "canReclaim": true,
          "canUpgrade": false,
          "contents": []
        }
        """#

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let package = try decoder.decode(HangarPackage.self, from: Data(json.utf8))

        #expect(package.insurance == "120 months")
        #expect(package.insuranceOptions == nil)
        #expect(package.displayedInsurance == "120M")
        #expect(package.detailInsuranceText == "120M")
    }

    @Test func hangarSnapshotDecodesLegacyCacheWithoutReferralStats() async throws {
        let json = #"""
        {
          "accountHandle": "LegacyCitizen",
          "lastSyncedAt": "2026-04-18T12:00:00Z",
          "storeCreditUSD": 145,
          "packages": [],
          "fleet": [],
          "buyback": []
        }
        """#

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let snapshot = try decoder.decode(HangarSnapshot.self, from: Data(json.utf8))

        #expect(snapshot.avatarURL == nil)
        #expect(snapshot.totalSpendUSD == nil)
        #expect(snapshot.referralStats.currentLadderCount == nil)
        #expect(snapshot.referralStats.legacyLadderCount == nil)
        #expect(snapshot.referralStats.hasLegacyLadder == false)
        #expect(snapshot.referralStats.inviteCode == nil)
    }

    @Test func hangarPackageRecognizesMultiShipPackages() async throws {
        let package = HangarPackage(
            id: 2,
            title: "Industrial Pair",
            status: "Attributed",
            insurance: "6 Months",
            acquiredAt: .now,
            originalValueUSD: 400,
            currentValueUSD: 400,
            canGift: false,
            canReclaim: true,
            canUpgrade: false,
            contents: [
                PackageItem(
                    id: "ship-1",
                    title: "Prospector",
                    detail: "Ship",
                    category: .ship,
                    imageURL: nil,
                    upgradePricing: nil
                ),
                PackageItem(
                    id: "vehicle-1",
                    title: "ROC",
                    detail: "Vehicle",
                    category: .vehicle,
                    imageURL: nil,
                    upgradePricing: nil
                )
            ]
        )

        #expect(package.isMultiShipPackage)
        #expect(!package.hasLifetimeInsurance)
        #expect(!package.hasUpgradeItems)
    }

    @Test func hangarPledgeSummaryParserPreservesTextOnlyHangarEntitlements() async throws {
        let titles = HangarPledgeSummaryParser.supplementalTitles(
            from: """
            Contains
            Aurora Mk I SE
            Lifetime Insurance
            Self-Land Hangar
            """,
            alsoContains: [
                "Standalone Ships - Aurora Mk I SE",
                "Aurora Mk I SE",
                "Lifetime Insurance"
            ],
            excluding: [
                "Standalone Ships - Aurora Mk I SE",
                "Aurora Mk I SE",
                "Lifetime Insurance"
            ]
        )

        #expect(titles == ["Self-Land Hangar"])
    }

    @Test func hangarPledgeSummaryParserExtractsResidualHangarFromCompressedSummary() async throws {
        let titles = HangarPledgeSummaryParser.supplementalTitles(
            from: "Contains Aurora Mk I SE Lifetime Insurance Self-Land Hangar",
            alsoContains: [],
            excluding: [
                "Standalone Ships - Aurora Mk I SE",
                "Aurora Mk I SE",
                "Lifetime Insurance"
            ]
        )

        #expect(titles == ["Self-Land Hangar"])
    }

    @Test func hangarPledgeSummaryParserSkipsCollapsedItemCountLabels() async throws {
        let titles = HangarPledgeSummaryParser.supplementalTitles(
            from: "Contains 315p Explorer 6 Month Insurance Self-Land Hangar and 2 items",
            alsoContains: [],
            excluding: [
                "315p Explorer",
                "6 Month Insurance"
            ]
        )

        #expect(titles == ["Self-Land Hangar"])
    }

    @Test func hangarPledgeSummaryParserSkipsPlainCollapsedCountLabels() async throws {
        let titles = HangarPledgeSummaryParser.supplementalTitles(
            from: "Contains Monde HighSec Helmet Monde HighSec Core 8 items",
            alsoContains: [
                "Monde HighSec Helmet",
                "Monde HighSec Core",
                "8 items",
                "4 ships",
                "6 ships",
                "and"
            ],
            excluding: [
                "Monde HighSec Helmet",
                "Monde HighSec Core"
            ]
        )

        #expect(titles.isEmpty)
        #expect(!HangarPledgeSummaryParser.shouldRenderContentTitle("8 items"))
        #expect(!HangarPledgeSummaryParser.shouldRenderContentTitle("4 ships"))
        #expect(!HangarPledgeSummaryParser.shouldRenderContentTitle("6 ships"))
        #expect(!HangarPledgeSummaryParser.shouldRenderContentTitle("and"))
    }

    @Test func hangarPledgeSummaryParserSkipsGenericUpgradeEntitlements() async throws {
        let titles = HangarPledgeSummaryParser.supplementalTitles(
            from: "Contains Upgrade - Terrapin To Railen Standard Upgrade",
            alsoContains: [
                "Upgrade - Terrapin To Railen",
                "Standard Upgrade"
            ],
            excluding: [
                "Upgrade - Terrapin To Railen"
            ]
        )

        #expect(titles.isEmpty)
        #expect(!HangarPledgeSummaryParser.shouldRenderContentTitle("and 2 items"))
        #expect(!HangarPledgeSummaryParser.shouldRenderContentTitle("Standard Upgrade"))
    }

    @Test func hangarPackagesGroupOnlyWhenVisibleAttributesMatchExactly() async throws {
        let originalContents = [
            PackageItem(
                id: "ship-1",
                title: "Prospector",
                detail: "Ship",
                category: .ship,
                imageURL: nil,
                upgradePricing: nil
            )
        ]
        let duplicatedContentsWithDifferentSyntheticIDs = [
            PackageItem(
                id: "ship-2",
                title: "Prospector",
                detail: "Ship",
                category: .ship,
                imageURL: nil,
                upgradePricing: nil
            )
        ]
        let acquiredAt = Date(timeIntervalSince1970: 1_700_000_000)

        let giftable = HangarPackage(
            id: 100,
            title: "Prospector",
            status: "Attributed",
            insurance: "LTI",
            acquiredAt: acquiredAt,
            originalValueUSD: 155,
            currentValueUSD: 155,
            canGift: true,
            canReclaim: true,
            canUpgrade: true,
            contents: originalContents
        )
        let identicalCopy = HangarPackage(
            id: 101,
            title: "Prospector",
            status: "Attributed",
            insurance: "LTI",
            acquiredAt: acquiredAt,
            originalValueUSD: 155,
            currentValueUSD: 155,
            canGift: true,
            canReclaim: true,
            canUpgrade: true,
            contents: duplicatedContentsWithDifferentSyntheticIDs
        )
        let lockedVariant = HangarPackage(
            id: 102,
            title: "Prospector",
            status: "Attributed",
            insurance: "LTI",
            acquiredAt: acquiredAt,
            originalValueUSD: 155,
            currentValueUSD: 155,
            canGift: false,
            canReclaim: true,
            canUpgrade: true,
            contents: originalContents
        )

        let grouped = [giftable, identicalCopy, lockedVariant].groupedForInventoryDisplay

        #expect(grouped.count == 2)
        #expect(grouped.first?.representative.id == 100)
        #expect(grouped.first?.quantity == 2)
        #expect(grouped.last?.representative.id == 102)
        #expect(grouped.last?.quantity == 1)
    }

    @Test func hangarUpgradePackagesGroupWhenOnlyHiddenUnknownInsuranceDiffers() async throws {
        let upgradeContents = [
            PackageItem(
                id: "upgrade-1",
                title: "Upgrade - Freelancer DUR to Hull B Standard Edition",
                detail: "Ship upgrade",
                category: .upgrade,
                imageURL: nil,
                upgradePricing: nil
            )
        ]

        let emptyInsurance = HangarPackage(
            id: 200,
            title: "Upgrade - Freelancer DUR to Hull B Standard Edition",
            status: "Attributed",
            insurance: "",
            acquiredAt: .now,
            originalValueUSD: 5,
            currentValueUSD: 5,
            canGift: true,
            canReclaim: true,
            canUpgrade: false,
            contents: upgradeContents
        )
        let unknownInsurance = HangarPackage(
            id: 201,
            title: "Upgrade - Freelancer DUR to Hull B Standard Edition",
            status: "Attributed",
            insurance: "Unknown",
            acquiredAt: .now,
            originalValueUSD: 5,
            currentValueUSD: 5,
            canGift: true,
            canReclaim: true,
            canUpgrade: false,
            contents: upgradeContents
        )

        let grouped = [emptyInsurance, unknownInsurance].groupedForInventoryDisplay

        #expect(grouped.count == 1)
        #expect(grouped.first?.quantity == 2)
    }

    @Test func hangarPackagesGroupWhenContentsMatchButAppearInDifferentOrder() async throws {
        let prospector = PackageItem(
            id: "ship-1",
            title: "Prospector",
            detail: "Ship",
            category: .ship,
            imageURL: nil,
            upgradePricing: nil
        )
        let roc = PackageItem(
            id: "vehicle-1",
            title: "ROC",
            detail: "Vehicle",
            category: .vehicle,
            imageURL: nil,
            upgradePricing: nil
        )

        let firstOrder = HangarPackage(
            id: 300,
            title: "Mining Starter Pair",
            status: "Attributed",
            insurance: "LTI",
            acquiredAt: .now,
            originalValueUSD: 200,
            currentValueUSD: 200,
            canGift: true,
            canReclaim: true,
            canUpgrade: false,
            contents: [prospector, roc]
        )
        let secondOrder = HangarPackage(
            id: 301,
            title: "Mining Starter Pair",
            status: "Attributed",
            insurance: "LTI",
            acquiredAt: .now,
            originalValueUSD: 200,
            currentValueUSD: 200,
            canGift: true,
            canReclaim: true,
            canUpgrade: false,
            contents: [roc, prospector]
        )

        let grouped = [firstOrder, secondOrder].groupedForInventoryDisplay

        #expect(grouped.count == 1)
        #expect(grouped.first?.quantity == 2)
    }

    @Test func hangarPackageThumbnailPrefersThePledgeCardThumbnail() async throws {
        let packageThumbnailURL = try #require(URL(string: "https://example.com/package-thumb.jpg"))
        let itemImageURL = try #require(URL(string: "https://example.com/item-detail.jpg"))

        let package = HangarPackage(
            id: 55,
            title: "Arden Backpack",
            status: "Attributed",
            insurance: "Unknown",
            acquiredAt: .now,
            originalValueUSD: 0,
            currentValueUSD: 0,
            canGift: false,
            canReclaim: false,
            canUpgrade: false,
            packageThumbnailURL: packageThumbnailURL,
            contents: [
                PackageItem(
                    id: "55-1",
                    title: "Arden-SL Backpack",
                    detail: "Flair item",
                    category: .flair,
                    imageURL: itemImageURL,
                    upgradePricing: nil
                )
            ]
        )

        #expect(package.thumbnailURL == packageThumbnailURL)
    }

    @Test func buybackPledgeClassifiesStandaloneShipGearPackageAndUpgradeFilters() async throws {
        let upgrade = BuybackPledge(
            id: 1,
            title: "Upgrade - Cutlass Black to Zeus Mk II MR",
            recoveredValueUSD: 15,
            addedToBuybackAt: .now,
            notes: "CCU"
        )
        let upgradeWithoutKeyword = BuybackPledge(
            id: 6,
            title: "Cutlass Black to Zeus Mk II MR",
            recoveredValueUSD: 15,
            addedToBuybackAt: .now,
            notes: ""
        )
        let skin = BuybackPledge(
            id: 2,
            title: "Foundation Festival Paint Pack",
            recoveredValueUSD: 9,
            addedToBuybackAt: .now,
            notes: "Skin collection"
        )
        let package = BuybackPledge(
            id: 3,
            title: "Aurora MR Starter Package",
            recoveredValueUSD: 45,
            addedToBuybackAt: .now,
            notes: "Game package"
        )
        let ship = BuybackPledge(
            id: 4,
            title: "Drake Cutlass Black",
            recoveredValueUSD: 110,
            addedToBuybackAt: .now,
            notes: "Standalone ship"
        )
        let gear = BuybackPledge(
            id: 5,
            title: "Arden-SL Backpack",
            recoveredValueUSD: 12,
            addedToBuybackAt: .now,
            notes: "FPS equipment"
        )
        let upgradedStandalone = BuybackPledge(
            id: 7,
            title: "Standalone Ships - UTV - upgraded",
            recoveredValueUSD: 0,
            addedToBuybackAt: .now,
            notes: "315p Explorer and 2 items"
        )

        #expect(upgrade.isUpgrade)
        #expect(!upgrade.isStandaloneShip)
        #expect(upgradeWithoutKeyword.isUpgrade)
        #expect(!upgradeWithoutKeyword.isStandaloneShip)
        #expect(skin.isSkin)
        #expect(!skin.isStandaloneShip)
        #expect(package.isPackage)
        #expect(!package.isStandaloneShip)
        #expect(ship.isStandaloneShip)
        #expect(!ship.isUpgrade)
        #expect(gear.isGear)
        #expect(!gear.isPackage)
        #expect(!gear.isStandaloneShip)
        #expect(!upgradedStandalone.isUpgrade)
        #expect(upgradedStandalone.isStandaloneShip)
    }

    @Test func buybackPledgesGroupByVisibleAttributesAndIgnorePlaceholderNotes() async throws {
        let firstDate = Date(timeIntervalSince1970: 1_700_000_000)
        let secondDate = Date(timeIntervalSince1970: 1_710_000_000)
        let placeholderNotes = "Recovered from the RSI buy-back page."

        let first = BuybackPledge(
            id: 10,
            title: "Drake Cutlass Black",
            recoveredValueUSD: 110,
            addedToBuybackAt: firstDate,
            notes: placeholderNotes
        )
        let second = BuybackPledge(
            id: 11,
            title: "Drake Cutlass Black",
            recoveredValueUSD: 110,
            addedToBuybackAt: secondDate,
            notes: ""
        )
        let variant = BuybackPledge(
            id: 12,
            title: "Drake Cutlass Black",
            recoveredValueUSD: 110,
            addedToBuybackAt: secondDate,
            notes: "Warbond buy-back"
        )

        let grouped = [first, second, variant].groupedForBuybackDisplay

        #expect(grouped.count == 2)
        #expect(grouped.first?.quantity == 2)
        #expect(grouped.first?.representative.displayedNotes == nil)
        #expect(grouped.first?.earliestAddedToBuybackAt == firstDate)
        #expect(grouped.first?.latestAddedToBuybackAt == secondDate)
    }

    @Test func signInAcceptsTwoFactorResponsesWithFlexibleGraphQLPayloads() async throws {
        let webSession = FakeAuthenticationWebSession(
            signInResponse: BrowserGraphQLResponse(
                statusCode: 200,
                body: """
                {
                  "data": {
                    "account_signin": false
                  },
                  "errors": [
                    {
                      "message": "MultiStepRequired",
                      "extensions": {
                        "category": "authorization",
                        "details": {
                          "delivery": "email",
                          "channels": ["email"],
                          "rememberDevice": {
                            "year": true
                          }
                        }
                      }
                    }
                  ]
                }
                """
            )
        )

        let service = RSIAuthService(
            recaptchaBroker: webSession,
            diagnostics: AuthenticationDiagnosticsStore(),
            usesLauncherAPI: false
        )
        let outcome = try await service.signIn(
            loginIdentifier: "pilot@example.com",
            password: "secret-password",
            rememberMe: true,
            forceBrowserLogin: false
        )

        switch outcome {
        case .requiresTwoFactor:
            break
        case .requiresCaptcha:
            Issue.record("Expected the auth flow to require a verification code, not a CAPTCHA.")
        case .authenticated:
            Issue.record("Expected the auth flow to require a verification code.")
        case let .requiresBrowserChallenge(message):
            Issue.record("Expected a two-factor response, but the service requested browser login instead: \(message)")
        }
    }

    @Test func signInAcceptsAuthenticatedCookieFallbackWhenTwoFactorIsNotRequired() async throws {
        let webSession = FakeAuthenticationWebSession(
            signInResponse: BrowserGraphQLResponse(
                statusCode: 200,
                body: """
                {
                  "data": {
                    "account_signin": false
                  },
                  "errors": []
                }
                """
            ),
            cookies: [
                makeSessionCookie(name: "Rsi-Token", value: "rsi-token"),
                makeSessionCookie(name: "_rsi_device", value: "device-token")
            ]
        )

        let service = RSIAuthService(
            recaptchaBroker: webSession,
            diagnostics: AuthenticationDiagnosticsStore(),
            usesLauncherAPI: false,
            accountFetcher: { cookies in
                #expect(cookies.map(\.name).sorted() == ["Rsi-Token", "_rsi_device"])
                return AuthenticatedAccount(
                    avatar: "/avatar.png",
                    displayname: "Pilot Example",
                    email: "pilot@example.com",
                    username: "PilotHandle"
                )
            }
        )

        let outcome = try await service.signIn(
            loginIdentifier: "pilot@example.com",
            password: "secret-password",
            rememberMe: true,
            forceBrowserLogin: false
        )

        switch outcome {
        case let .authenticated(session):
            #expect(session.displayName == "Pilot Example")
            #expect(session.handle == "PilotHandle")
            #expect(session.email == "pilot@example.com")
            #expect(session.cookies.count == 2)
        case .requiresTwoFactor:
            Issue.record("Expected browserless sign-in to authenticate immediately when RSI had already issued reusable session cookies.")
        case .requiresCaptcha:
            Issue.record("Expected browserless sign-in to authenticate immediately, not request a CAPTCHA.")
        case let .requiresBrowserChallenge(message):
            Issue.record("Expected browserless sign-in to authenticate immediately, but the service requested browser login instead: \(message)")
        }
    }

    @Test func signInAutomaticallyStartsBrowserChallengeWhenCaptchaIsRequired() async throws {
        let webSession = FakeAuthenticationWebSession(
            signInResponse: BrowserGraphQLResponse(
                statusCode: 200,
                body: """
                {
                  "data": {
                    "account_signin": null
                  },
                  "errors": [
                    {
                      "message": "CaptchaRequired",
                      "extensions": {
                        "category": "authorization",
                        "details": {
                          "captcha": "manual verification required"
                        }
                      }
                    }
                  ]
                }
                """
            )
        )

        let service = RSIAuthService(
            recaptchaBroker: webSession,
            diagnostics: AuthenticationDiagnosticsStore(),
            usesLauncherAPI: false,
            accountFetcher: { cookies in
                #expect(cookies.map(\.name).sorted() == ["Rsi-Token"])
                return AuthenticatedAccount(
                    avatar: "/avatar.png",
                    displayname: "Pilot Example",
                    email: "pilot@example.com",
                    username: "PilotHandle"
                )
            }
        )

        do {
            _ = try await service.signIn(
                loginIdentifier: "pilot@example.com",
                password: "secret-password",
                rememberMe: true,
                forceBrowserLogin: false
            )
            Issue.record("Expected a CAPTCHA response to start browser-assisted sign-in.")
        } catch let error as AuthenticationError {
            guard case let .requiresBrowserChallenge(message) = error else {
                Issue.record("Expected browser challenge fallback, got \(error).")
                return
            }

            #expect(message.contains("in-app browser"))
        } catch {
            Issue.record("Expected AuthenticationError, got \(error).")
        }

        let session = try await service.completeBrowserAuthentication(
            cookies: [
                makeSessionCookie(name: "Rsi-Token", value: "rsi-token")
            ],
            trustBrowserSession: true
        )

        #expect(session.displayName == "Pilot Example")
        #expect(session.credentials?.loginIdentifier == "pilot@example.com")
    }

    @Test func signInAutomaticallyStartsBrowserChallengeWhenHelperInitializationIsSlow() async throws {
        let webSession = FakeAuthenticationWebSession(
            signInResponse: BrowserGraphQLResponse(statusCode: 200, body: #"{"data":{"account_signin":null},"errors":[]}"#),
            cookies: [
                makeSessionCookie(name: "Rsi-Token", value: "rsi-token")
            ],
            resetError: AuthenticationError.unavailable("The RSI verification helper took more than 1.5 seconds to initialize.")
        )

        let service = RSIAuthService(
            recaptchaBroker: webSession,
            diagnostics: AuthenticationDiagnosticsStore(),
            usesLauncherAPI: false,
            accountFetcher: { cookies in
                #expect(cookies.map(\.name) == ["Rsi-Token"])
                return AuthenticatedAccount(
                    avatar: "/avatar.png",
                    displayname: "Pilot Example",
                    email: "pilot@example.com",
                    username: "PilotHandle"
                )
            }
        )

        do {
            _ = try await service.signIn(
                loginIdentifier: "pilot@example.com",
                password: "secret-password",
                rememberMe: true,
                forceBrowserLogin: false
            )
            Issue.record("Expected a slow helper initialization to start browser-assisted sign-in.")
        } catch let error as AuthenticationError {
            guard case let .requiresBrowserChallenge(message) = error else {
                Issue.record("Expected browser challenge fallback, got \(error).")
                return
            }

            #expect(message.contains("in-app browser"))
        } catch {
            Issue.record("Expected AuthenticationError, got \(error).")
        }

        let session = try await service.completeBrowserAuthentication(
            cookies: [
                makeSessionCookie(name: "Rsi-Token", value: "rsi-token")
            ],
            trustBrowserSession: true
        )

        #expect(session.displayName == "Pilot Example")
        #expect(session.credentials?.loginIdentifier == "pilot@example.com")
    }

    @Test func remoteIPRegionParserIdentifiesMainlandChina() {
        let countryCode = RemoteAuthenticationIPRegionChecker.countryCode(
            fromResponse: Data("""
            fl=123
            loc=cn
            tls=TLSv1.3
            """.utf8)
        )

        #expect(countryCode == "CN")
        #expect(AuthenticationIPRegionCheckResult(countryCode: countryCode, errorDescription: nil).isMainlandChina)
        #expect(!AuthenticationIPRegionCheckResult(countryCode: "HK", errorDescription: nil).isMainlandChina)
        #expect(!AuthenticationIPRegionCheckResult(countryCode: "TW", errorDescription: nil).isMainlandChina)
    }

    @Test func signInHumanizesInvalidCredentialsErrors() async throws {
        let webSession = FakeAuthenticationWebSession(
            signInResponse: BrowserGraphQLResponse(
                statusCode: 200,
                body: """
                {
                  "data": {
                    "account_signin": null
                  },
                  "errors": [
                    {
                      "message": "InvalidPasswordException",
                      "extensions": {
                        "category": "authorization",
                        "details": {
                          "password": "Invalid"
                        }
                      }
                    }
                  ]
                }
                """
            )
        )

        let service = RSIAuthService(
            recaptchaBroker: webSession,
            diagnostics: AuthenticationDiagnosticsStore(),
            usesLauncherAPI: false
        )

        do {
            _ = try await service.signIn(
                loginIdentifier: "pilot@example.com",
                password: "wrong-password",
                rememberMe: true,
                forceBrowserLogin: false
            )
            Issue.record("Expected invalid credentials to throw an authentication error.")
        } catch let error as AuthenticationError {
            guard case let .signInFailed(message) = error else {
                Issue.record("Expected a sign-in failure message, got \(error).")
                return
            }

            #expect(message == "Incorrect RSI email/Login ID or password. Check your credentials and try again.")
        } catch {
            Issue.record("Expected AuthenticationError, got \(error).")
        }
    }

    @Test func signInHumanizesTooManyAttemptsErrors() async throws {
        let webSession = FakeAuthenticationWebSession(
            signInResponse: BrowserGraphQLResponse(
                statusCode: 200,
                body: """
                {
                  "data": {
                    "account_signin": null
                  },
                  "errors": [
                    {
                      "message": "ErrValidationFailed",
                      "extensions": {
                        "category": "authorization",
                        "details": {
                          "form": "Error Code 1034 - Maximum number of failed login attempts exceeded"
                        }
                      }
                    }
                  ]
                }
                """
            )
        )

        let service = RSIAuthService(
            recaptchaBroker: webSession,
            diagnostics: AuthenticationDiagnosticsStore(),
            usesLauncherAPI: false
        )

        do {
            _ = try await service.signIn(
                loginIdentifier: "pilot@example.com",
                password: "wrong-password",
                rememberMe: true,
                forceBrowserLogin: false
            )
            Issue.record("Expected RSI lockout to throw an authentication error.")
        } catch let error as AuthenticationError {
            guard case let .signInFailed(message) = error else {
                Issue.record("Expected a sign-in failure message, got \(error).")
                return
            }

            #expect(message == "Too many login attempts. RSI temporarily locked this account. Wait about an hour before trying again.")
        } catch {
            Issue.record("Expected AuthenticationError, got \(error).")
        }
    }

    @Test func signInSurfacesUnknownRSIErrorsWithoutGenericFallback() async throws {
        let webSession = FakeAuthenticationWebSession(
            signInResponse: BrowserGraphQLResponse(
                statusCode: 200,
                body: """
                {
                  "data": {
                    "account_signin": null
                  },
                  "errors": [
                    {
                      "message": "SomethingBrandNew",
                      "code": "ZX-42",
                      "extensions": {
                        "category": "backend",
                        "details": {
                          "reason": "Unexpected upstream rejection"
                        }
                      }
                    }
                  ]
                }
                """
            )
        )

        let service = RSIAuthService(
            recaptchaBroker: webSession,
            diagnostics: AuthenticationDiagnosticsStore(),
            usesLauncherAPI: false
        )

        do {
            _ = try await service.signIn(
                loginIdentifier: "pilot@example.com",
                password: "secret-password",
                rememberMe: true,
                forceBrowserLogin: false
            )
            Issue.record("Expected the unknown RSI error to throw an authentication error.")
        } catch let error as AuthenticationError {
            guard case let .signInFailed(message) = error else {
                Issue.record("Expected a sign-in failure message, got \(error).")
                return
            }

            #expect(message.contains("SomethingBrandNew"))
            #expect(message.contains("ZX-42"))
            #expect(message.contains("Unexpected upstream rejection"))
        } catch {
            Issue.record("Expected AuthenticationError, got \(error).")
        }
    }

    @Test func submitTwoFactorHumanizesInvalidOrAlreadyUsedCodes() async throws {
        let webSession = FakeAuthenticationWebSession(
            signInResponse: BrowserGraphQLResponse(
                statusCode: 200,
                body: """
                {
                  "data": {
                    "account_signin": false
                  },
                  "errors": [
                    {
                      "message": "MultiStepRequired",
                      "extensions": {
                        "category": "authorization",
                        "details": {
                          "delivery": "email"
                        }
                      }
                    }
                  ]
                }
                """
            ),
            twoFactorResponse: BrowserGraphQLResponse(
                statusCode: 200,
                body: """
                {
                  "data": {
                    "account_multistep": null
                  },
                  "errors": [
                    {
                      "message": "ErrValidationFailed",
                      "extensions": {
                        "category": "authorization",
                        "details": {
                          "code": "invalid or already used"
                        }
                      }
                    }
                  ]
                }
                """
            )
        )

        let service = RSIAuthService(
            recaptchaBroker: webSession,
            diagnostics: AuthenticationDiagnosticsStore(),
            usesLauncherAPI: false
        )
        _ = try await service.signIn(
            loginIdentifier: "pilot@example.com",
            password: "secret-password",
            rememberMe: true,
            forceBrowserLogin: false
        )

        do {
            _ = try await service.submitTwoFactor(
                code: "123456",
                deviceName: "iPhone",
                trustDuration: .year
            )
            Issue.record("Expected the invalid verification code to throw an authentication error.")
        } catch let error as AuthenticationError {
            guard case let .signInFailed(message) = error else {
                Issue.record("Expected a sign-in failure message, got \(error).")
                return
            }

            #expect(message == "That verification code was not accepted. Use the newest RSI code and try again.")
        } catch {
            Issue.record("Expected AuthenticationError, got \(error).")
        }
    }

    @Test func upgradeTitleParserExtractsSourceAndTargetShips() async throws {
        let path = try #require(UpgradeTitleParser.parse("Upgrade - Cutlass Black to Zeus Mk II MR CCU"))

        #expect(path.sourceShipName == "Cutlass Black")
        #expect(path.targetShipName == "Zeus Mk II MR")
    }

    @Test func ccuShipHistoryKeepsFiveDistinctSelectionsPerAccount() {
        let first = CCUShipHistory(defaults: resources.defaults, account: "first")
        let second = CCUShipHistory(defaults: resources.defaults, account: "second")
        for ship in ["aurora", "cutlass", "zeus", "600itouring", "gladius", "600iexplorer", "zeus"] {
            first.record(ship)
        }
        let reopened = CCUShipHistory(defaults: resources.defaults, account: "first")
        #expect(reopened.keys == ["zeus", "600iexplorer", "gladius", "600itouring", "cutlass"])
        #expect(second.keys.isEmpty)
        second.record("aurora")
        reopened.clear()
        #expect(first.keys.isEmpty)
        #expect(second.keys == ["aurora"])
        CCUShipHistory.clearAll(in: resources.defaults)
        #expect(second.keys.isEmpty)
    }

    @Test func ccuCatalogShowsEach600iOnceAndResolvesModuleUpgrades() throws {
        let catalog = RSIShipCatalog(ships: [
            .init(id: 338, name: "600i Exploration Module", msrpUSD: 475,
                  displayDuplicateOf: "600i Explorer", hiddenInCatalog: true, imageURL: nil),
            .init(id: 141, name: "600i Explorer", msrpUSD: 475, aliases: ["600i Exploration Module"], imageURL: nil),
            .init(id: 140, name: "600i Touring", msrpUSD: 435, imageURL: nil),
            .init(id: 337, name: "600i Touring Module", msrpUSD: 435,
                  displayDuplicateOf: "600i Touring", imageURL: nil),
            .init(id: 999, name: "Hidden ship", msrpUSD: 435, hiddenInCatalog: true, imageURL: nil)
        ])
        let dictionary = try HangarItemTranslationDictionary(locale: "zh-Hans", version: 1, generatedAt: nil, entries: [
            .init(source: "600i Touring", translation: "600i 旅行版", kind: "ship", aliases: []),
            .init(source: "600i Explorer", translation: "600i 探索版", kind: "ship", aliases: [])
        ])
        let chinese = HangarItemTranslator(language: .simplifiedChinese, dictionary: dictionary)
        let ships = CCUUpgradeCatalogShip.makeShips(from: catalog)
        let results = ships.filter { $0.searchHaystack(using: chinese).contains("600i") }
        #expect(results.map { $0.displayName(using: chinese) } == ["600i 旅行版", "600i 探索版"])
        #expect(results.map(\.msrpUSD) == [435, 475])
        #expect(ships.map(\.numericID) == [140, 141])
        #expect(ships.filter { $0.searchHaystack(using: .original).contains("touring module") }.map(\.numericID) == [140])

        let index = CCUUpgradeShipIndex(ships: ships)
        #expect(index.matchShip(named: "600i Exploration Module")?.numericID == 141)
        #expect(index.matchShip(named: "600i Touring Module")?.numericID == 140)
        #expect(index.ship(forNumericID: 338)?.numericID == 141)
        #expect(index.ship(forNumericID: 337)?.numericID == 140)
    }

    @Test func ccuCatalogShipsExcludeNonUpgradeableShips() throws {
        let catalog = makeCCUTestCatalog(
            additionalShips: [
                makeCCUTestCatalogShip(
                    id: 5,
                    name: "Pioneer",
                    manufacturer: "Consolidated Outland",
                    msrpUSD: 850,
                    storeAvailable: true
                ),
                makeCCUTestCatalogShip(
                    id: 6,
                    name: "Idris-M",
                    manufacturer: "Aegis",
                    msrpUSD: 1000,
                    storeAvailable: true
                ),
                makeCCUTestCatalogShip(
                    id: 7,
                    name: "Idris-P",
                    manufacturer: "Aegis",
                    msrpUSD: 1900,
                    storeAvailable: true
                ),
                makeCCUTestCatalogShip(
                    id: 8,
                    name: "Aegis Idris-M Frigate",
                    manufacturer: "Aegis",
                    msrpUSD: 1000,
                    storeAvailable: true
                )
            ]
        )
        let names = Set(CCUUpgradeCatalogShip.makeShips(from: catalog).map(\.name))

        #expect(!names.contains("Pioneer"))
        #expect(!names.contains("Idris-M"))
        #expect(!names.contains("Aegis Idris-M Frigate"))
        #expect(!names.contains("Idris-P"))
    }

    @Test func shipCatalogMatchesHangarNamesWithManufacturerPrefixes() async throws {
        let catalog = RSIShipCatalog(
            ships: [
                .init(
                    id: 1,
                    name: "Zeus Mk II MR",
                    msrpUSD: 190,
                    imageURL: URL(string: "https://example.com/zeus.jpg")
                )
            ]
        )

        let match = catalog.matchShip(named: "RSI Zeus Mk II MR")

        #expect(match?.name == "Zeus Mk II MR")
        #expect(match?.msrpUSD == 190)
    }

    @Test func constellationMkIVNamesResolveToTheirOwnCatalogVariants() async throws {
        let variants: [(legacy: String, current: String, price: Decimal)] = [
            ("Constellation Andromeda", "Constellation Mk IV Andromeda", 240),
            ("Constellation Aquila", "Constellation Mk IV Aquila", 315),
            ("Constellation Phoenix", "Constellation Mk IV Phoenix", 350),
            ("Constellation Phoenix Emerald", "Constellation Mk IV Phoenix Emerald", 350),
            ("Constellation Taurus", "Constellation Mk IV Taurus", 200)
        ]
        let catalog = RSIShipCatalog(ships: variants.enumerated().map { index, variant in
            RSIShipCatalog.Ship(
                id: index + 1,
                name: variant.current,
                manufacturer: "Roberts Space Industries",
                msrpUSD: variant.price,
                type: "Exploration",
                focus: "Luxury Touring",
                imageURL: nil
            )
        })

        for variant in variants {
            #expect(catalog.matchShip(named: variant.legacy)?.name == variant.current)
            #expect(catalog.matchShip(named: "RSI \(variant.current)")?.name == variant.current)
            #expect(
                UpgradeTitleParser.normalizedShipKey(variant.legacy)
                    == UpgradeTitleParser.normalizedShipKey(variant.current)
            )
        }

        #expect(catalog.matchShip(named: "Constellation Mk V Centaurus") == nil)
        #expect(catalog.matchShip(named: "Constellation Mk IV Phoenix Emerald")?.msrpUSD == 350)

        let package = HangarPackage(
            id: 801,
            title: "Packs - Fortuna Legends Pack",
            status: "Attributed",
            insurance: "LTI",
            acquiredAt: .now,
            originalValueUSD: 350,
            currentValueUSD: 350,
            canGift: false,
            canReclaim: true,
            canUpgrade: false,
            contents: [PackageItem(
                id: "phoenix-emerald",
                title: "Constellation Mk IV Phoenix Emerald",
                detail: "Roberts Space Industries",
                category: .ship,
                imageURL: nil,
                upgradePricing: nil
            )]
        )
        let fleet = FleetProjector.project(packages: [package], shipCatalog: catalog)
        #expect(fleet.first?.msrpUSD == 350)
        #expect(fleet.first?.catalogWarning == nil)
    }

    @Test func shipCatalogAliasesNeverOverridePrimaryShipNames() async throws {
        let catalog = RSIShipCatalog(ships: [
            .init(id: 1, name: "Alpha", msrpUSD: 100, aliases: ["Bravo", "Old Alpha"], imageURL: nil),
            .init(id: 2, name: "Bravo", msrpUSD: 200, imageURL: nil)
        ])

        #expect(catalog.matchShip(named: "Old Alpha")?.id == 1)
        #expect(catalog.matchShip(named: "Bravo")?.id == 2)
    }

    @Test func shipCatalogMatchesLegacyFleetShipNamesToHostedCatalogEntries() async throws {
        let catalog = RSIShipCatalog(
            ships: [
                .init(
                    id: 1,
                    name: "Idris-M",
                    manufacturer: "Aegis Dynamics",
                    msrpUSD: 1000,
                    imageURL: URL(string: "https://example.com/idris-m.jpg")
                ),
                .init(
                    id: 2,
                    name: "Idris-P",
                    manufacturer: "Aegis Dynamics",
                    msrpUSD: 1900,
                    imageURL: URL(string: "https://example.com/idris-p.jpg")
                ),
                .init(
                    id: 3,
                    name: "F7A Hornet Mk I",
                    manufacturer: "Anvil Aerospace",
                    msrpUSD: 125,
                    imageURL: URL(string: "https://example.com/f7a.jpg")
                ),
                .init(
                    id: 4,
                    name: "F7C-M Super Hornet Heartseeker Mk I",
                    manufacturer: "Anvil Aerospace",
                    msrpUSD: 200,
                    imageURL: URL(string: "https://example.com/heartseeker.jpg")
                ),
                .init(
                    id: 5,
                    name: "Mustang Gamma",
                    manufacturer: "Consolidated Outland",
                    msrpUSD: 65,
                    aliases: ["Mustang Gamma Standard Edition"],
                    imageURL: URL(string: "https://example.com/mustang-gamma.jpg")
                ),
                .init(id: 6, name: "Ursa", msrpUSD: 50, aliases: ["Ursa Rover"], imageURL: nil),
                .init(id: 7, name: "315p", msrpUSD: 65, aliases: ["315p Explorer"], imageURL: nil)
            ]
        )

        #expect(catalog.matchShip(named: "Idris-M Frigate")?.name == "Idris-M")
        #expect(catalog.matchShip(named: "Idris-P Frigate")?.name == "Idris-P")
        #expect(catalog.matchShip(named: "Ursa Rover")?.name == "Ursa")
        #expect(catalog.matchShip(named: "315p Explorer")?.name == "315p")
        #expect(catalog.matchShip(named: "Mustang Gamma Standard Edition")?.name == "Mustang Gamma")
        #expect(catalog.matchShip(named: "F7A Hornet Mk1")?.name == "F7A Hornet Mk I")
        #expect(catalog.matchShip(named: "F7C-M Hornet Heartseeker Mk I")?.name == "F7C-M Super Hornet Heartseeker Mk I")
    }

    @Test func fleetProjectorUsesCanonicalManufacturerFallbackNames() async throws {
        let package = HangarPackage(
            id: 501,
            title: "Package - Legacy Test",
            status: "Attributed",
            insurance: "LTI",
            acquiredAt: .now,
            originalValueUSD: 100,
            currentValueUSD: 100,
            canGift: false,
            canReclaim: true,
            canUpgrade: false,
            contents: [
                PackageItem(
                    id: "ship-501",
                    title: "F7A Hornet Mk 1",
                    detail: "Anvil",
                    category: .ship,
                    imageURL: nil,
                    upgradePricing: nil
                )
            ]
        )

        let fleet = FleetProjector.project(packages: [package], shipCatalog: nil)

        #expect(fleet.count == 1)
        #expect(fleet.first?.manufacturer == "Anvil Aerospace")
    }

    @Test func fleetProjectorSkipsCollapsedShipCountPlaceholders() async throws {
        let package = HangarPackage(
            id: 502,
            title: "Packs - Aurora Mk I Series Pack",
            status: "Attributed",
            insurance: "LTI",
            acquiredAt: .now,
            originalValueUSD: 100,
            currentValueUSD: 100,
            canGift: false,
            canReclaim: true,
            canUpgrade: false,
            contents: [
                PackageItem(
                    id: "ship-count-502",
                    title: "6 ships",
                    detail: "RSI pledge entitlement",
                    category: .ship,
                    imageURL: nil,
                    upgradePricing: nil
                ),
                PackageItem(
                    id: "vehicle-count-502",
                    title: "4 vehicles",
                    detail: "RSI pledge entitlement",
                    category: .vehicle,
                    imageURL: nil,
                    upgradePricing: nil
                )
            ]
        )

        let fleet = FleetProjector.project(packages: [package], shipCatalog: nil)

        #expect(fleet.isEmpty)
    }

    @Test func hostedShipCatalogDecodesMSRPAndThumbnailData() async throws {
        let data = Data(
            """
            {
              "generatedAt": "2026-04-18T21:07:57.078Z",
              "ships": [
                {
                  "id": "42",
                  "title": "Polaris",
                  "name": "Polaris",
                  "manufacturer": "Roberts Space Industries",
                  "msrpUsd": 975,
                  "type": "combat",
                  "focus": "Capital",
                  "minCrew": 6,
                  "maxCrew": 14,
                  "thumbnailUrl": "https://mirror.example.com/polaris.webp",
                  "sourceThumbnailUrl": "https://robertsspaceindustries.com/media/polaris.webp"
                }
              ]
            }
            """.utf8
        )

        let catalog = try HostedShipCatalogClient.decodeCatalog(from: data)
        let match = try #require(catalog.matchShip(named: "RSI Polaris"))

        #expect(match.id == 42)
        #expect(match.name == "Polaris")
        #expect(match.manufacturer == "Roberts Space Industries")
        #expect(match.msrpUSD == 975)
        #expect(match.roleSummary == "Combat: Capital")
        #expect(match.minCrew == 6)
        #expect(match.maxCrew == 14)
        #expect(match.imageURL == URL(string: "https://mirror.example.com/polaris.webp"))
        #expect(
            catalog.mirroredAssetURL(
                for: URL(string: "https://robertsspaceindustries.com/media/polaris.webp")
            ) == URL(string: "https://mirror.example.com/polaris.webp")
        )
    }

    @Test func hostedShipCatalogDecodesStoreWarbondUpgradeOffers() async throws {
        let data = Data(
            """
            {
              "generatedAt": "2026-05-16T20:00:00.000Z",
              "ships": [
                {
                  "id": "1",
                  "name": "Aurora MR",
                  "manufacturer": "Roberts Space Industries",
                  "msrpUsd": 30,
                  "storeAvailable": true
                },
                {
                  "id": "3",
                  "name": "Cutlass Black",
                  "manufacturer": "Drake Interplanetary",
                  "msrpUsd": 110,
                  "storeAvailable": true
                }
              ],
              "storeUpgradeOffers": [
                {
                  "id": "rsi-upgrade-sku-9001",
                  "skuId": 9001,
                  "title": "Warbond Edition",
                  "targetShipId": "3",
                  "targetShipName": "Cutlass Black",
                  "targetShipMsrpUsd": 110,
                  "priceUsd": 95,
                  "savingsUsd": 15,
                  "available": true,
                  "unlimitedStock": true,
                  "availableStock": 0
                }
              ]
            }
            """.utf8
        )

        let catalog = try HostedShipCatalogClient.decodeCatalog(from: data)
        let offer = try #require(catalog.storeUpgradeOffers.first)

        #expect(offer.id == "rsi-upgrade-sku-9001")
        #expect(offer.skuID == 9001)
        #expect(offer.title == "Warbond Edition")
        #expect(offer.targetShipID == 3)
        #expect(offer.targetShipName == "Cutlass Black")
        #expect(offer.targetShipMSRPUSD == 110)
        #expect(offer.priceUSD == 95)
        #expect(offer.savingsUSD == 15)
        #expect(offer.available)
        #expect(catalog.generatedAt == Date(timeIntervalSince1970: 1_778_961_600))

        let deals = WBCCUDeal.makeDeals(from: catalog)
        #expect(deals.count == 1)
        #expect(deals.first?.targetShip?.id == 3)
        #expect(deals.first?.standardValueUSD == 110)
        #expect(deals.first?.targetShipID == 3)
        #expect(deals.first?.eligibleSourceShips.map(\.name) == ["Aurora MR"])
        #expect(deals.first?.canAddToCart == true)

        let checkoutItem = WBCCUCheckoutItem(
            offerID: offer.id,
            sourceShipID: 1,
            sourceShipName: "Aurora MR",
            sourceShipMSRPUSD: 30,
            targetShipID: 3,
            targetShipName: "Cutlass Black",
            targetSkuID: 9001,
            targetWarbondValueUSD: 95
        )
        #expect(checkoutItem.isValid)
        #expect(checkoutItem.purchaseCostUSD == 65)
    }

    @Test func hostedShipCatalogStoreForceRefreshBypassesCachedCatalog() async throws {
        let testID = UUID().uuidString
        let feedURL = try #require(URL(string: "https://translation.example.com/\(testID)/ships.json"))
        let stalePayload = Data(
            """
            {
              "ships": [
                {
                  "id": "1",
                  "name": "Stale Ship",
                  "msrpUsd": 100
                }
              ]
            }
            """.utf8
        )
        let freshPayload = Data(
            """
            {
              "ships": [
                {
                  "id": "2",
                  "name": "Fresh Ship",
                  "msrpUsd": 110
                }
              ]
            }
            """.utf8
        )
        let store = HostedShipCatalogStore()

        resources.responses.register(.response(statusCode: 200, data: stalePayload), for: feedURL)
        let staleSession = resources.translationSession()
        let staleCatalog = try await store.catalog(
            using: HostedShipCatalogClient(urls: [feedURL], urlSession: staleSession)
        )
        #expect(staleCatalog.matchShip(named: "Stale Ship") != nil)

        resources.responses.register(.response(statusCode: 200, data: freshPayload), for: feedURL)
        let freshSession = resources.translationSession()
        let cachedCatalog = try await store.catalog(
            using: HostedShipCatalogClient(urls: [feedURL], urlSession: freshSession)
        )
        #expect(cachedCatalog.matchShip(named: "Stale Ship") != nil)
        #expect(cachedCatalog.matchShip(named: "Fresh Ship") == nil)

        let refreshedCatalog = try await store.catalog(
            using: HostedShipCatalogClient(urls: [feedURL], urlSession: freshSession),
            forceRefresh: true
        )
        #expect(refreshedCatalog.matchShip(named: "Stale Ship") == nil)
        #expect(refreshedCatalog.matchShip(named: "Fresh Ship") != nil)
    }

    @Test func hostedShipCatalogSplitsMultiRoleShipsIntoDistinctCategories() async throws {
        let data = Data(
            """
            {
              "generatedAt": "2026-04-18T21:07:57.078Z",
              "ships": [
                {
                  "id": "135",
                  "title": "135c",
                  "name": "135c",
                  "manufacturer": "Origin Jumpworks",
                  "msrpUsd": 65,
                  "type": "multi",
                  "focus": "Starter / Light Freight",
                  "thumbnailUrl": "https://example.com/135c.webp"
                }
              ]
            }
            """.utf8
        )

        let catalog = try HostedShipCatalogClient.decodeCatalog(from: data)
        let match = try #require(catalog.matchShip(named: "Origin 135c"))

        #expect(match.roleSummary == "Multi: Starter | Light Freight")
        #expect(match.roleCategories == ["Multi", "Starter", "Light Freight"])
        #expect(match.msrpUSD == 65)
    }

    @Test func hostedShipCatalogPrefersWhiteManufacturerLogoVariantWhenAvailable() async throws {
        let data = Data(
            """
            {
              "generatedAt": "2026-04-23T22:40:00.000Z",
              "manufacturers": [
                {
                  "slug": "aegis-dynamics",
                  "name": "Aegis Dynamics",
                  "aliases": ["Aegis"],
                  "logos": {
                    "default": {
                      "path": "media/manufacturers/aegis-dynamics/black.png",
                      "primaryUrl": "https://cdn.example.com/aegis-black.png"
                    },
                    "onDarkBackground": {
                      "path": "media/manufacturers/aegis-dynamics/white.png",
                      "primaryUrl": "https://cdn.example.com/aegis-white.png"
                    },
                    "variants": {
                      "white": {
                        "path": "media/manufacturers/aegis-dynamics/white.png",
                        "primaryUrl": "https://cdn.example.com/aegis-white.png"
                      }
                    }
                  }
                }
              ],
              "ships": [
                {
                  "id": "501",
                  "name": "Gladius",
                  "manufacturer": "Aegis Dynamics",
                  "manufacturerSlug": "aegis-dynamics",
                  "thumbnailUrl": "https://mirror.example.com/gladius.webp"
                }
              ]
            }
            """.utf8
        )

        let catalog = try HostedShipCatalogClient.decodeCatalog(from: data)
        let match = try #require(catalog.matchShip(named: "Gladius"))

        #expect(match.manufacturerLogoURL == URL(string: "https://cdn.example.com/aegis-white.png"))
    }

    @Test func hostedShipCatalogUsesSVGManufacturerLogoWhenNoRasterVariantExists() async throws {
        let data = Data(
            """
            {
              "generatedAt": "2026-04-24T00:30:00.000Z",
              "manufacturers": [
                {
                  "slug": "greycat-industrial",
                  "name": "Greycat Industrial",
                  "aliases": ["Greycat Industrial"],
                  "logos": {
                    "onDarkBackground": {
                      "path": "media/manufacturers/greycat-industrial/black-white.svg",
                      "primaryUrl": "https://cdn.example.com/greycat-white.svg"
                    }
                  }
                }
              ],
              "ships": [
                {
                  "id": "901",
                  "name": "MDC",
                  "manufacturer": "Greycat Industrial",
                  "manufacturerSlug": "greycat-industrial",
                  "thumbnailUrl": "https://mirror.example.com/mdc.webp"
                }
              ]
            }
            """.utf8
        )

        let catalog = try HostedShipCatalogClient.decodeCatalog(from: data)
        let match = try #require(catalog.matchShip(named: "MDC"))

        #expect(match.manufacturerLogoURL == URL(string: "https://cdn.example.com/greycat-white.svg"))
    }

    @Test func hostedShipFeedEndpointsUseConfiguredRemoteServers() async throws {
        let configuration = RemoteServiceConfiguration(
            primaryBaseURL: URL(string: "https://primary.example.com")!,
            fallbackBaseURL: URL(string: "https://fallback.example.com")!,
            translationBaseURL: URL(string: "https://translation.example.com")!,
            ipRegionURL: URL(string: "https://region.example.com")!
        )
        #expect(
            HostedShipFeedEndpoints.catalogURLs(configuration: configuration) == [
                URL(string: "https://primary.example.com/ships.json")!,
                URL(string: "https://fallback.example.com/ships.json")!
            ]
        )
        #expect(
            HostedShipFeedEndpoints.detailCatalogURLs(configuration: configuration) == [
                URL(string: "https://primary.example.com/ship-details.json")!,
                URL(string: "https://fallback.example.com/ship-details.json")!
            ]
        )
        #expect(
            HostedShipFeedEndpoints.itemTranslationURLs(
                for: .simplifiedChinese,
                configuration: configuration
            ) == [
                URL(string: "https://translation.example.com/item-translations/zh-Hans.json")!,
                URL(string: "https://primary.example.com/item-translations/zh-Hans.json")!,
                URL(string: "https://fallback.example.com/item-translations/zh-Hans.json")!
            ]
        )
        #expect(
            HostedShipFeedEndpoints.itemTranslationURLs(
                for: .original,
                configuration: configuration
            ).isEmpty
        )
    }

    @Test func hostedHangarItemTranslationFeedDecodesStrictDictionary() throws {
        let dictionary = try HostedHangarItemTranslationClient.decodeDictionary(
            from: makeHangarItemTranslationPayload(),
            expectedLocale: "zh-Hans"
        )

        #expect(dictionary.translation(for: "F8C Lightning") == "F8C 闪电")
        #expect(dictionary.translation(for: "Anvil F8C Lightning") == "F8C 闪电")
        #expect(dictionary.translation(for: "  f8c   lightning  ") == "F8C 闪电")
        #expect(dictionary.translation(for: "Gladius") == nil)
    }

    @Test func hostedHangarItemTranslationFeedVerifiesRemoteResponseMetadata() throws {
        let data = makeHangarItemTranslationPayload()
        let dictionary = try HostedHangarItemTranslationClient.decodeDictionary(
            from: data,
            expectedLocale: "zh-Hans"
        )
        let checksum = SHA256.hash(data: data)
            .map { String(format: "%02x", $0) }
            .joined()
        let url = try #require(
            URL(string: "https://translation.example.com/zh-Hans.json")
        )
        let validResponse = try #require(
            HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: [
                    "etag": "\"release-v1\"",
                    "x-content-sha256": checksum,
                    "x-dictionary-version": "1",
                    "x-dictionary-entry-count": "3"
                ]
            )
        )

        try HostedHangarItemTranslationClient.verifyResponseMetadata(
            data: data,
            response: validResponse,
            dictionary: dictionary,
            requiresMetadata: true
        )

        let invalidResponse = try #require(
            HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: [
                    "etag": "\"release-v1\"",
                    "x-content-sha256": String(repeating: "0", count: 64),
                    "x-dictionary-version": "1",
                    "x-dictionary-entry-count": "3"
                ]
            )
        )
        var rejectedInvalidMetadata = false
        do {
            try HostedHangarItemTranslationClient.verifyResponseMetadata(
                data: data,
                response: invalidResponse,
                dictionary: dictionary,
                requiresMetadata: true
            )
        } catch {
            rejectedInvalidMetadata = true
        }
        #expect(rejectedInvalidMetadata)
    }

    @Test func remoteTranslationClassifierIncludesStructuredCatalogAndBuybackFields() throws {
        #expect(RemoteHangarItemTranslationRollout.isEnabled)

        let sourceSnapshot = PreviewHangarRepository.sampleSnapshot
        let snapshot = HangarSnapshot(
            accountHandle: "private-account-handle",
            lastSyncedAt: sourceSnapshot.lastSyncedAt,
            storeCreditUSD: sourceSnapshot.storeCreditUSD,
            totalSpendUSD: sourceSnapshot.totalSpendUSD,
            packages: sourceSnapshot.packages,
            fleet: sourceSnapshot.fleet,
            buyback: [
                BuybackPledge(
                    id: 999_001,
                    title: "Buyback Catalog Title",
                    recoveredValueUSD: 10,
                    addedToBuybackAt: .now,
                    notes: "Buyback contents summary"
                )
            ],
            hangarLogs: [
                HangarLogEntry(
                    id: "private-log",
                    occurredAt: .now,
                    action: .gift,
                    itemName: "Private Log Item",
                    operatorName: "private@example.com",
                    priceUSD: nil,
                    sourcePledgeID: "private-source-id",
                    targetPledgeID: nil,
                    orderCode: "PRIVATE-ORDER",
                    reason: "Private hangar log reason",
                    rawText: "Private raw hangar log text"
                )
            ]
        )

        let candidates = RemoteHangarItemTranslationSuggestionClassifier.candidates(
            from: snapshot
        )
        let sources = Set(candidates.map(\.source))

        #expect(sources.contains(try #require(snapshot.packages.first?.title)))
        #expect(sources.contains(try #require(snapshot.fleet.first?.displayName)))
        #expect(sources.contains("Buyback Catalog Title"))
        #expect(sources.contains("Buyback contents summary"))
        #expect(!sources.contains(snapshot.accountHandle))
        #expect(!sources.contains("Private Log Item"))
        #expect(!sources.contains("private@example.com"))
        #expect(!sources.contains("private-source-id"))
        #expect(!sources.contains("PRIVATE-ORDER"))
        #expect(!sources.contains("Private hangar log reason"))
        #expect(!sources.contains("Private raw hangar log text"))
    }

    @Test func remoteTranslationClassifierAssignsBuybackCatalogKinds() throws {
        let buyback = [
            BuybackPledge(
                id: 1,
                title: "Cutlass Black to Zeus Mk II MR Upgrade",
                recoveredValueUSD: 15,
                addedToBuybackAt: .now,
                notes: "Contains one ship upgrade"
            ),
            BuybackPledge(
                id: 2,
                title: "Foundation Festival Paint Pack",
                recoveredValueUSD: 9,
                addedToBuybackAt: .now,
                notes: "Skin collection"
            ),
            BuybackPledge(
                id: 3,
                title: "Aurora MR Starter Package",
                recoveredValueUSD: 45,
                addedToBuybackAt: .now,
                notes: "Game package"
            ),
            BuybackPledge(
                id: 4,
                title: "Arden-SL Backpack",
                recoveredValueUSD: 12,
                addedToBuybackAt: .now,
                notes: "FPS equipment"
            ),
            BuybackPledge(
                id: 5,
                title: "Drake Cutlass Black",
                recoveredValueUSD: 110,
                addedToBuybackAt: .now,
                notes: "Standalone ship"
            ),
        ]
        let snapshot = HangarSnapshot(
            accountHandle: "buyback-translation-test",
            lastSyncedAt: .now,
            storeCreditUSD: nil,
            packages: [],
            fleet: [],
            buyback: buyback
        )

        let candidates = RemoteHangarItemTranslationSuggestionClassifier.candidates(
            from: snapshot
        )
        let kindsBySource = Dictionary(
            uniqueKeysWithValues: candidates.map { ($0.source, $0.kind) }
        )

        #expect(kindsBySource["Cutlass Black to Zeus Mk II MR Upgrade"] == .upgrade)
        #expect(kindsBySource["Foundation Festival Paint Pack"] == .paint)
        #expect(kindsBySource["Aurora MR Starter Package"] == .package)
        #expect(kindsBySource["Arden-SL Backpack"] == .item)
        #expect(kindsBySource["Drake Cutlass Black"] == .ship)
        #expect(kindsBySource["Contains one ship upgrade"] == .item)
    }

    @Test func remoteTranslationClassifierExcludesCurrentDictionaryHits() throws {
        let snapshot = PreviewHangarRepository.sampleSnapshot
        let packageTitle = try #require(snapshot.packages.first?.title)
        let dictionary = try HangarItemTranslationDictionary(
            locale: "zh-Hans",
            version: 4,
            generatedAt: nil,
            entries: [
                HangarItemTranslationDictionary.Entry(
                    source: packageTitle,
                    translation: "已翻译组合包",
                    kind: "package",
                    aliases: []
                )
            ],
            expectedLocale: "zh-Hans"
        )

        let candidates = RemoteHangarItemTranslationSuggestionClassifier.candidates(
            from: snapshot,
            excluding: dictionary
        )

        #expect(!candidates.map(\.source).contains(packageTitle))
    }

    @Test func chineseTranslationsUseSingleQuotesAcrossHostedAndLocalResults() throws {
        let dictionary = try HangarItemTranslationDictionary(
            locale: "zh-Hans",
            version: 62,
            generatedAt: nil,
            entries: [
                HangarItemTranslationDictionary.Entry(
                    source: "A03 \"HighSec\" Sniper Rifle",
                    translation: "A03 “高安” 狙击步枪",
                    kind: "item",
                    aliases: []
                )
            ]
        )
        let translator = HangarItemTranslator(
            language: .simplifiedChinese,
            dictionary: dictionary
        )

        #expect(dictionary.translation(for: "A03 \"HighSec\" Sniper Rifle") == "A03 '高安' 狙击步枪")
        #expect(
            translator.normalizedMachineTranslationSpacing(
                "贝林 ‘金匠’ 和“纪元”",
                source: "Behring Goldsmith and Epoque"
            ) == "贝林 '金匠' 和'纪元'"
        )
    }

    @Test func remoteTranslationMissModeHonorsRolloutAndDefaultsLocal() {
        #expect(
            HangarItemTranslationMissMode.resolved(
                from: HangarItemTranslationMissMode.cloudReview.rawValue
            ) == .cloudReview
        )
        #expect(
            HangarItemTranslationMissMode.resolved(
                from: HangarItemTranslationMissMode.cloudReview.rawValue,
                rolloutEnabled: false
            ) == .onDevice
        )
        #expect(
            HangarItemTranslationMissMode.resolved(
                from: "future-mode",
                rolloutEnabled: true
            ) == .onDevice
        )
    }

    @Test func shareAndHangarTextRespectSelectedTranslationMode() async throws {
        let tempDirectory = resources.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        try FileManager.default.createDirectory(
            at: tempDirectory,
            withIntermediateDirectories: true
        )

        let source = "Constellation Mk IV - Disco Paint"
        let cachedTranslation = "星际 Mk IV - 迪斯科 涂装"
        let cachePayload = """
        {
          "version": 1,
          "entries": [
            {
              "source": "\(source)",
              "targetLocale": "zh-Hans",
              "dictionaryVersion": 1,
              "translation": "\(cachedTranslation)"
            }
          ]
        }
        """
        try Data(cachePayload.utf8).write(
            to: tempDirectory.appendingPathComponent("translations.json")
        )

        let dictionary = try HangarItemTranslationDictionary(
            locale: "zh-Hans",
            version: 1,
            generatedAt: nil,
            entries: [
                .init(source: "Anvil", translation: "铁砧", kind: "manufacturer", aliases: [])
            ]
        )
        let translator = HangarItemTranslator(language: .simplifiedChinese, dictionary: dictionary)
        let service = OnDeviceHangarItemTranslationService(directoryURL: tempDirectory)
        await service.prepareCache()

        #expect(
            HangarItemDisplayText.text(
                for: source,
                using: translator,
                missMode: .onDevice,
                translationService: service
            ) == cachedTranslation
        )
        #expect(
            HangarItemDisplayText.text(
                for: source,
                using: translator,
                missMode: .cloudReview,
                translationService: service
            ) == source
        )

        let approvedDictionary = try HangarItemTranslationDictionary(
            locale: "zh-Hans",
            version: 1,
            generatedAt: nil,
            entries: [
                .init(source: source, translation: "已审核涂装", kind: "paint", aliases: [])
            ]
        )
        let approvedTranslator = HangarItemTranslator(
            language: .simplifiedChinese,
            dictionary: approvedDictionary
        )
        #expect(
            HangarItemDisplayText.text(
                for: source,
                using: approvedTranslator,
                missMode: .cloudReview,
                translationService: service
            ) == "已审核涂装"
        )
    }

    @Test func translationMethodPromptPolicyCoversSelectionsAndUpgrades() {
        #expect(
            !HangarItemTranslationMethodPromptPolicy.shouldPrompt(
                for: .original
            )
        )
        #expect(
            HangarItemTranslationMethodPromptPolicy.shouldPrompt(
                for: .simplifiedChinese
            )
        )
        #expect(
            !HangarItemTranslationMethodPromptPolicy.shouldPrompt(
                for: .simplifiedChinese,
                rolloutEnabled: false
            )
        )
        #expect(
            HangarItemTranslationMethodPromptPolicy.shouldPromptAfterUpgrade(
                hasPersistedSelection: false
            )
        )
        #expect(
            !HangarItemTranslationMethodPromptPolicy.shouldPromptAfterUpgrade(
                hasPersistedSelection: true
            )
        )
        #expect(
            !HangarItemTranslationMethodPromptPolicy.shouldPromptAfterUpgrade(
                hasPersistedSelection: false,
                rolloutEnabled: false
            )
        )
    }

    @Test func translationDictionaryBackgroundRefreshSkipsEnglish() {
        #expect(
            !HangarItemTranslationBackgroundRefreshPolicy.shouldRefresh(
                for: .original
            )
        )
        #expect(
            HangarItemTranslationBackgroundRefreshPolicy.shouldRefresh(
                for: .simplifiedChinese
            )
        )
    }

    @Test func pledgeSummaryDecodesEntitiesBeforeSplittingAndExcluding() {
        let titles = HangarPledgeSummaryParser.supplementalTitles(
            from: "2 ships and Aegis Eclipse#Pilot&#039;s Helmet;R&amp;D Paint|Hangar",
            alsoContains: ["Pilot&#X27;s Helmet", "R&amp;D Paint"],
            excluding: ["Aegis Eclipse", "Pilot's Helmet"]
        )
        #expect(titles == ["R&D Paint", "Hangar"])
    }

    @Test func damagedSummaryDoesNotCreateStrayTranslationKeys() {
        let fragment = "CC's Conversions Lost Plague 'Biohazard Blue&#0..."
        let full = "CC's Conversions Lost Plague 'Biohazard Blue' Helmet"
        let titles = HangarPledgeSummaryParser.supplementalTitles(
            from: fragment + "#Ir&hellip;#Lifetime Insurance",
            alsoContains: [full],
            excluding: []
        )
        #expect(!titles.contains("0..."))
        #expect(titles.contains("Ir…"))
        let sources = titles.compactMap { RemoteHangarItemTranslationCandidate(source: $0, kind: .item)?.source }
        #expect(sources == [full, "Lifetime Insurance"])
    }

    @Test func remoteTranslationRejectsFragmentsAndFallbacksAcrossCatalogKinds() {
        for source in [
            "0...", "Ir…", "CC's Conversions Lost Plague 'Biohazard Blue&",
            "Helmet&#039", "Paint&#8230;", "Paint&hellip;", "2 ships and", "3 vehicles and 1 item",
            "and 2 items", "1 ship", "  RSI  pledge Entitlement ", "Untitled Buy Back",
            "Unknown", "Untitled Item", "Untitled Pledge", "Extracted from the RSI pledge summary"
        ] {
            for kind in [RemoteHangarItemTranslationKind.item, .ship, .package, .role, .upgrade] {
                #expect(RemoteHangarItemTranslationCandidate(source: source, kind: kind) == nil)
            }
        }
        for source in ["M60", "UEC", "GCD-Army", "2 Ships Pack", "Research & Development", "Unknown Ship"] {
            #expect(RemoteHangarItemTranslationCandidate(source: source, kind: .item)?.source == source)
        }
    }

    @Test func remoteTranslationDecodesBeforePrivacyChecksAndDictionaryLookup() throws {
        #expect(RemoteHangarItemTranslationCandidate(source: "private&#64;example.com", kind: .item) == nil)
        #expect(RemoteHangarItemTranslationCandidate(source: "10% Coupon&#58; SECRET", kind: .item)?.source == "10% Coupon")
        let snapshot = HangarSnapshot(
            accountHandle: "test", lastSyncedAt: .now, storeCreditUSD: 0, totalSpendUSD: 0,
            packages: [], fleet: [], buyback: [
                BuybackPledge(id: 1, title: "Pilot&#39;s Helmet", recoveredValueUSD: 10,
                              addedToBuybackAt: .now, notes: "2 ships and")
            ], hangarLogs: []
        )
        let dictionary = try HangarItemTranslationDictionary(
            locale: "zh-Hans", version: 1, generatedAt: nil,
            entries: [.init(source: "Pilot's Helmet", translation: "飞行员头盔", kind: "item", aliases: [])]
        )
        let classifier = RemoteHangarItemTranslationSuggestionClassifier.self
        #expect(classifier.candidates(from: snapshot).map(\.source) == ["Pilot's Helmet"])
        #expect(classifier.candidates(from: snapshot, excluding: dictionary).isEmpty)
    }

    @Test func remoteTranslationCandidatesRejectPrivateContentShapes() {
        #expect(
            RemoteHangarItemTranslationCandidate(
                source: "friend@example.com",
                kind: .item
            ) == nil
        )
        #expect(
            RemoteHangarItemTranslationCandidate(
                source: "https://example.com/private",
                kind: .item
            ) == nil
        )
        #expect(
            RemoteHangarItemTranslationCandidate(
                source: "First line\nSecond line",
                kind: .item
            ) == nil
        )
    }

    @Test func remoteTranslationCandidatesRemoveCouponCodesBeforeSubmission() throws {
        let candidate = try #require(
            RemoteHangarItemTranslationCandidate(
                source: "6 Months Imperator Reward - 20% Coupon: SRGKCLLUFL",
                kind: .package
            )
        )
        let safeCandidate = try #require(
            RemoteHangarItemTranslationCandidate(
                source: "6 Months Imperator Reward - 20% Coupon",
                kind: .package
            )
        )
        let spacedCandidate = try #require(
            RemoteHangarItemTranslationCandidate(
                source: "Reward - 10 % coupon ： PRIVATE-CODE",
                kind: .package
            )
        )

        #expect(candidate.source == "6 Months Imperator Reward - 20% Coupon")
        #expect(candidate.clientID == safeCandidate.clientID)
        #expect(spacedCandidate.source == "Reward - 10 % coupon")
        #expect(
            RemoteHangarItemTranslationCandidate(
                source: "Upgrade: Terrapin to Corsair",
                kind: .upgrade
            )?.source == "Upgrade: Terrapin to Corsair"
        )
    }

    @Test func remoteTranslationRequestNeverContainsCouponCode() throws {
        let privateCode = "SRGKCLLUFL"
        let candidate = try #require(
            RemoteHangarItemTranslationCandidate(
                source: "6 Months Imperator Reward - 20% Coupon: \(privateCode)",
                kind: .package
            )
        )
        let client = RemoteHangarItemTranslationClient(
            baseURL: URL(string: "https://cloud-translation.example.com")!
        )
        let request = try client.resolveRequest(
            for: [candidate],
            dictionaryVersion: 9
        )
        let data = try request.testBodyData()
        let body = try #require(String(data: data, encoding: .utf8))
        #expect(!body.contains(privateCode))

        let payload = try #require(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        let items = try #require(payload["items"] as? [[String: Any]])
        let item = try #require(items.first)
        #expect(item["source"] as? String == "6 Months Imperator Reward - 20% Coupon")
    }

    @Test func remoteTranslationClientBatchesDeduplicatesAndDiscardsPendingText() async throws {
        let observationBox = CloudTranslationRequestObservationBox()
        let progressBox = CloudTranslationUploadProgressBox()
        let session = resources.session { request in
            let data = try request.testBodyData()
            let payload = try #require(
                JSONSerialization.jsonObject(with: data) as? [String: Any]
            )
            let items = try #require(payload["items"] as? [[String: Any]])
            observationBox.append(
                CloudTranslationRequestObservation(
                    itemCount: items.count,
                    dictionaryVersion: payload["dictionaryVersion"] as? Int,
                    contentType: request.value(forHTTPHeaderField: "content-type"),
                    allowsConstrainedNetworkAccess: request.allowsConstrainedNetworkAccess,
                    allowsExpensiveNetworkAccess: request.allowsExpensiveNetworkAccess
                )
            )
            let translations = try items.map { item -> [String: Any] in
                [
                    "clientID": try #require(item["clientID"] as? String),
                    "source": try #require(item["source"] as? String),
                    "status": "pending",
                    "translation": "This unreviewed text must be discarded"
                ]
            }
            return (
                HTTPURLResponse(
                    url: try #require(request.url),
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: ["content-type": "application/json"]
                )!,
                try JSONSerialization.data(withJSONObject: ["translations": translations])
            )
        }
        let client = RemoteHangarItemTranslationClient(
            baseURL: URL(string: "https://cloud-translation.example.com")!,
            urlSession: session
        )
        let uniqueCandidates = try (0 ..< 30).map {
            try #require(
                RemoteHangarItemTranslationCandidate(
                    source: "Catalog Item \($0)",
                    kind: .item
                )
            )
        }

        let results = try await client.submit(
            uniqueCandidates + [uniqueCandidates[0]],
            dictionaryVersion: 9,
            batchHandler: { _, progress in
                progressBox.append(progress)
            }
        )

        #expect(results.count == 30)
        #expect(results.allSatisfy { $0.status == .pending })
        #expect(observationBox.values == [
            CloudTranslationRequestObservation(
                itemCount: 30,
                dictionaryVersion: 9,
                contentType: "application/json",
                allowsConstrainedNetworkAccess: false,
                allowsExpensiveNetworkAccess: false
            )
        ])
        #expect(progressBox.values == [
            RemoteHangarItemTranslationUploadProgress(completedCount: 30, totalCount: 30),
        ])
    }

    @Test func remoteTranslationRequestReportsPremiumStatusWithoutAccountIdentifiers() throws {
        let client = RemoteHangarItemTranslationClient(
            baseURL: URL(string: "https://cloud-translation.example.com")!
        )
        let candidate = try #require(
            RemoteHangarItemTranslationCandidate(
                source: "Constellation Mk IV - Disco Paint",
                kind: .paint
            )
        )
        let request = try client.resolveRequest(
            for: [candidate],
            dictionaryVersion: 12,
            isPremiumSubscriber: true
        )
        let body = try #require(request.httpBody)
        let payload = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])

        #expect(payload["isPremiumSubscriber"] as? Bool == true)
        #expect(payload["dictionaryVersion"] as? Int == 12)
        #expect(payload["accountID"] == nil)
        #expect(payload["userID"] == nil)
    }

    @Test func remoteTranslationSubmissionStoreRequiresOptInAndPersistsTerminalState() async throws {
        let snapshot = PreviewHangarRepository.sampleSnapshot
        let allCandidates = RemoteHangarItemTranslationSuggestionClassifier.candidates(
            from: snapshot
        )
        let candidatesBySource = Dictionary(
            grouping: allCandidates,
            by: { HangarItemTranslationDictionary.normalizedLookupKey($0.source) }
        )
        let submittedCandidate = try #require(
            candidatesBySource.values.first(where: { $0.count == 1 })?.first
        )
        let submittedLookupKey = HangarItemTranslationDictionary.normalizedLookupKey(
            submittedCandidate.source
        )
        let dictionary = try HangarItemTranslationDictionary(
            locale: "zh-Hans",
            version: 12,
            generatedAt: nil,
            entries: candidatesBySource.compactMap { lookupKey, candidates in
                guard lookupKey != submittedLookupKey,
                      let candidate = candidates.first else {
                    return nil
                }
                return HangarItemTranslationDictionary.Entry(
                    source: candidate.source,
                    translation: "已审核",
                    kind: candidate.kind.rawValue,
                    aliases: []
                )
            },
            expectedLocale: "zh-Hans"
        )
        let tempDirectory = resources.temporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: tempDirectory)
        }
        let observationBox = CloudTranslationRequestObservationBox()
        let session = resources.session { request in
            observationBox.append(
                CloudTranslationRequestObservation(
                    itemCount: 1,
                    dictionaryVersion: 12,
                    contentType: request.value(forHTTPHeaderField: "content-type"),
                    allowsConstrainedNetworkAccess: request.allowsConstrainedNetworkAccess,
                    allowsExpensiveNetworkAccess: request.allowsExpensiveNetworkAccess
                )
            )
            return (
                HTTPURLResponse(
                    url: try #require(request.url),
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: ["content-type": "application/json"]
                )!,
                try JSONSerialization.data(
                    withJSONObject: [
                        "translations": [[
                            "clientID": submittedCandidate.clientID,
                            "source": submittedCandidate.source,
                            "status": "pending"
                        ]]
                    ]
                )
            )
        }
        let client = RemoteHangarItemTranslationClient(
            baseURL: URL(string: "https://cloud-translation.example.com")!,
            urlSession: session
        )
        let disabledStore = RemoteHangarItemTranslationSubmissionStore(
            directoryURL: tempDirectory
        )

        #expect(
            await disabledStore.submitSuggestions(
                for: snapshot,
                excluding: dictionary,
                mode: .cloudReview,
                client: client,
                rolloutEnabled: false
            ) == .disabled
        )
        #expect(observationBox.values.isEmpty)
        #expect(
            await disabledStore.submitSuggestions(
                for: snapshot,
                excluding: dictionary,
                mode: .onDevice,
                client: client,
                rolloutEnabled: true
            ) == .disabled
        )
        #expect(observationBox.values.isEmpty)

        let enabledStore = RemoteHangarItemTranslationSubmissionStore(
            directoryURL: tempDirectory
        )
        #expect(
            await enabledStore.submitSuggestions(
                for: snapshot,
                excluding: dictionary,
                mode: .cloudReview,
                client: client,
                rolloutEnabled: true
            ) == .submitted(1)
        )
        #expect(
            observationBox.values == [
                CloudTranslationRequestObservation(
                    itemCount: 1,
                    dictionaryVersion: 12,
                    contentType: "application/json",
                    allowsConstrainedNetworkAccess: false,
                    allowsExpensiveNetworkAccess: false
                )
            ]
        )

        let reloadedStore = RemoteHangarItemTranslationSubmissionStore(
            directoryURL: tempDirectory
        )
        #expect(
            await reloadedStore.submitSuggestions(
                for: snapshot,
                excluding: dictionary,
                mode: .cloudReview,
                client: client,
                rolloutEnabled: true
            ) == .alreadySubmitted
        )
        #expect(observationBox.values.count == 1)
        #expect(
            await reloadedStore.submitSuggestions(
                for: snapshot,
                excluding: dictionary,
                mode: .cloudReview,
                isPremiumSubscriber: true,
                client: client,
                rolloutEnabled: true
            ) == .submitted(1)
        )
        #expect(observationBox.values.count == 2)
        #expect(
            await reloadedStore.submitSuggestions(
                for: snapshot,
                excluding: dictionary,
                mode: .cloudReview,
                isPremiumSubscriber: true,
                client: client,
                rolloutEnabled: true
            ) == .alreadySubmitted
        )
        let persistedState = try String(
            contentsOf: tempDirectory.appendingPathComponent(
                "submission-state.json"
            ),
            encoding: .utf8
        )
        #expect(!persistedState.contains(submittedCandidate.source))
    }

    @Test func remoteTranslationSubmissionStateUsesBoundedVersionedRetries() throws {
        let candidate = try #require(
            RemoteHangarItemTranslationCandidate(
                source: "Retryable Catalog Item",
                kind: .item
            )
        )
        let unavailable = RemoteHangarItemTranslationResult(
            candidate: candidate,
            status: .unavailable,
            reason: nil
        )
        let pending = RemoteHangarItemTranslationResult(
            candidate: candidate,
            status: .pending,
            reason: nil
        )
        let start = try #require(
            ISO8601DateFormatter().date(from: "2026-07-26T20:00:00Z")
        )
        var state = RemoteHangarItemTranslationSubmissionState()

        #expect(state.shouldSubmit(candidate, dictionaryVersion: 3, now: start))
        state.record(unavailable, dictionaryVersion: 3, now: start)
        #expect(!state.shouldSubmit(
            candidate,
            dictionaryVersion: 3,
            now: start.addingTimeInterval(3_599)
        ))
        #expect(state.shouldSubmit(
            candidate,
            dictionaryVersion: 3,
            now: start.addingTimeInterval(3_600)
        ))

        let secondFailure = start.addingTimeInterval(3_600)
        state.record(unavailable, dictionaryVersion: 3, now: secondFailure)
        #expect(!state.shouldSubmit(
            candidate,
            dictionaryVersion: 3,
            now: secondFailure.addingTimeInterval(6 * 60 * 60 - 1)
        ))
        #expect(state.shouldSubmit(
            candidate,
            dictionaryVersion: 3,
            now: secondFailure.addingTimeInterval(6 * 60 * 60)
        ))

        state.record(pending, dictionaryVersion: 3, now: secondFailure)
        #expect(!state.shouldSubmit(
            candidate,
            dictionaryVersion: 3,
            now: secondFailure.addingTimeInterval(7 * 24 * 60 * 60)
        ))
        #expect(state.shouldSubmit(
            candidate,
            dictionaryVersion: 4,
            now: secondFailure
        ))

        let roundTrip = try JSONDecoder().decode(
            RemoteHangarItemTranslationSubmissionState.self,
            from: JSONEncoder().encode(state)
        )
        #expect(roundTrip == state)
    }

    @Test func priorTranslationSubmissionCanReportPremiumAfterUpgrade() throws {
        let candidate = try #require(
            RemoteHangarItemTranslationCandidate(source: "New Paint", kind: .paint)
        )
        let pending = RemoteHangarItemTranslationResult(
            candidate: candidate,
            status: .pending,
            reason: nil
        )
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        var state = RemoteHangarItemTranslationSubmissionState()

        state.record(pending, dictionaryVersion: 12, now: now)
        #expect(!state.shouldSubmit(candidate, dictionaryVersion: 12, now: now))
        #expect(state.shouldSubmit(
            candidate,
            dictionaryVersion: 12,
            now: now,
            isPremiumSubscriber: true
        ))

        state.record(
            pending,
            dictionaryVersion: 12,
            now: now,
            isPremiumSubscriber: true
        )
        #expect(!state.shouldSubmit(
            candidate,
            dictionaryVersion: 12,
            now: now,
            isPremiumSubscriber: true
        ))
    }

    @Test func hostedHangarItemTranslationFeedRejectsDuplicateKeys() throws {
        let data = Data(
            #"""
            {
              "locale": "zh-Hans",
              "version": 1,
              "count": 2,
              "entries": [
                {
                  "source": "F8C Lightning",
                  "translation": "F8C 闪电",
                  "kind": "ship",
                  "aliases": []
                },
                {
                  "source": "Other",
                  "translation": "其他",
                  "kind": "ship",
                  "aliases": ["f8c lightning"]
                }
              ]
            }
            """#.utf8
        )

        var didThrowInvalidFeedError = false
        do {
            _ = try HostedHangarItemTranslationClient.decodeDictionary(
                from: data,
                expectedLocale: "zh-Hans"
            )
        } catch let error as HostedShipCatalogError {
            didThrowInvalidFeedError = true
            #expect(error.errorDescription?.contains("Duplicate translation key") == true)
        }

        #expect(didThrowInvalidFeedError)
    }

    @Test func hostedHangarItemTranslationClientFallsBackAcrossURLs() async throws {
        let testID = UUID().uuidString
        let primaryURL = try #require(URL(string: "https://translation.example.com/\(testID)/primary.json"))
        let fallbackURL = try #require(URL(string: "https://translation.example.com/\(testID)/fallback.json"))
        resources.responses.register(.response(statusCode: 503, data: Data()), for: primaryURL)
        resources.responses.register(.response(statusCode: 200, data: makeHangarItemTranslationPayload()), for: fallbackURL)
        let session = resources.translationSession()

        let fetchedDictionary = try await HostedHangarItemTranslationClient(
            language: .simplifiedChinese,
            urls: [primaryURL, fallbackURL],
            urlSession: session
        ).fetchDictionary()

        #expect(fetchedDictionary.dictionary.translation(for: "Anvil F8C Lightning") == "F8C 闪电")
    }

    @Test func hostedHangarItemTranslationClientReportsMissingConfiguration() async {
        do {
            _ = try await HostedHangarItemTranslationClient(
                language: .simplifiedChinese,
                urls: []
            ).fetchDictionary()
            Issue.record("Expected an empty hosted-feed configuration to fail.")
        } catch {
            #expect(
                error.localizedDescription ==
                    "Hosted item translation feed is invalid. No hosted item translation feed URLs are configured in this build."
            )
            #expect(!error.localizedDescription.contains("HTTP -1"))
        }
    }

    @Test func hostedHangarItemTranslationStoreFallsBackToDiskCache() async throws {
        let tempDirectory = resources.temporaryDirectory()
        let testID = UUID().uuidString
        let feedURL = try #require(URL(string: "https://translation.example.com/\(testID)/zh-Hans.json"))
        let offlineURL = try #require(URL(string: "https://translation.example.com/\(testID)/offline-zh-Hans.json"))
        resources.responses.register(.response(statusCode: 200, data: makeHangarItemTranslationPayload()), for: feedURL)
        resources.responses.register(.error(URLError(.notConnectedToInternet)), for: offlineURL)
        let onlineSession = resources.translationSession()
        let firstStore = HostedHangarItemTranslationStore(directoryURL: tempDirectory)
        let fetchedDictionary = await firstStore.dictionary(
            for: .simplifiedChinese,
            using: HostedHangarItemTranslationClient(
                language: .simplifiedChinese,
                urls: [feedURL],
                urlSession: onlineSession
            )
        )

        #expect(fetchedDictionary?.translation(for: "F8C Lightning") == "F8C 闪电")

        let offlineSession = resources.translationSession()
        let secondStore = HostedHangarItemTranslationStore(directoryURL: tempDirectory)
        let cachedDictionary = await secondStore.dictionary(
            for: .simplifiedChinese,
            using: HostedHangarItemTranslationClient(
                language: .simplifiedChinese,
                urls: [offlineURL],
                urlSession: offlineSession
            )
        )

        #expect(cachedDictionary?.translation(for: "Anvil F8C Lightning") == "F8C 闪电")
        await secondStore.clear()
    }

    @Test func hostedHangarItemTranslationStoreRefreshReplacesMemoryCache() async throws {
        let tempDirectory = resources.temporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: tempDirectory)
        }
        let testID = UUID().uuidString
        let versionOneURL = try #require(
            URL(string: "https://translation.example.com/\(testID)/v1.json")
        )
        let versionTwoURL = try #require(
            URL(string: "https://translation.example.com/\(testID)/v2.json")
        )
        resources.responses.register(
            .response(
                statusCode: 200,
                data: makeHangarItemTranslationPayload(version: 1)
            ),
            for: versionOneURL
        )
        resources.responses.register(
            .response(
                statusCode: 200,
                data: makeHangarItemTranslationPayload(version: 2)
            ),
            for: versionTwoURL
        )
        let session = resources.translationSession()
        let store = HostedHangarItemTranslationStore(directoryURL: tempDirectory)

        let initialDictionary = await store.dictionary(
            for: .simplifiedChinese,
            using: HostedHangarItemTranslationClient(
                language: .simplifiedChinese,
                urls: [versionOneURL],
                urlSession: session
            )
        )
        let refreshedDictionary = try await store.refreshDictionary(
            for: .simplifiedChinese,
            using: HostedHangarItemTranslationClient(
                language: .simplifiedChinese,
                urls: [versionTwoURL],
                urlSession: session
            )
        )
        let cachedDictionary = await store.dictionary(
            for: .simplifiedChinese,
            using: HostedHangarItemTranslationClient(
                language: .simplifiedChinese,
                urls: [versionOneURL],
                urlSession: session
            )
        )

        #expect(initialDictionary?.version == 1)
        #expect(refreshedDictionary.version == 2)
        #expect(cachedDictionary?.version == 2)
    }

    @Test func hostedHangarItemTranslationStoreAcceptsVerifiedVersionRollback() async throws {
        let tempDirectory = resources.temporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: tempDirectory)
        }
        let testID = UUID().uuidString
        let versionTwoURL = try #require(
            URL(string: "https://translation.example.com/\(testID)/v2.json")
        )
        let versionOneURL = try #require(
            URL(string: "https://translation.example.com/\(testID)/v1.json")
        )
        resources.responses.register(
            .response(
                statusCode: 200,
                data: makeHangarItemTranslationPayload(version: 2)
            ),
            for: versionTwoURL
        )
        resources.responses.register(
            .response(
                statusCode: 200,
                data: makeHangarItemTranslationPayload(version: 1)
            ),
            for: versionOneURL
        )
        let session = resources.translationSession()
        let versionTwo = await HostedHangarItemTranslationStore(
            directoryURL: tempDirectory
        ).dictionary(
            for: .simplifiedChinese,
            using: HostedHangarItemTranslationClient(
                language: .simplifiedChinese,
                urls: [versionTwoURL],
                urlSession: session
            )
        )
        let rolledBackVersion = await HostedHangarItemTranslationStore(
            directoryURL: tempDirectory
        ).dictionary(
            for: .simplifiedChinese,
            using: HostedHangarItemTranslationClient(
                language: .simplifiedChinese,
                urls: [versionOneURL],
                urlSession: session
            )
        )

        #expect(versionTwo?.version == 2)
        #expect(rolledBackVersion?.version == 1)
    }

    @Test func hangarItemTranslatorUsesExactDictionaryAndBilingualSearchText() throws {
        let dictionary = try HostedHangarItemTranslationClient.decodeDictionary(
            from: makeHangarItemTranslationPayload(),
            expectedLocale: "zh-Hans"
        )
        let translator = HangarItemTranslator(language: .simplifiedChinese, dictionary: dictionary)
        let originalTranslator = HangarItemTranslator(language: .original, dictionary: dictionary)

        #expect(translator.translated("F8C Lightning") == "F8C 闪电")
        #expect(translator.translated("Anvil F8C Lightning") == "F8C 闪电")
        #expect(translator.translated("Unknown Ship") == "Unknown Ship")
        #expect(originalTranslator.translated("F8C Lightning") == "F8C Lightning")
        #expect(translator.replacingProtectedTerms(in: "Standalone Ships - F8C Lightning Paint") == "独立舰船 - F8C 闪电 Paint")

        let searchableText = translator.searchableText(for: "F8C Lightning")
        #expect(searchableText.localizedLowercase.contains("f8c lightning"))
        #expect(searchableText.contains("F8C 闪电"))

        let keywordSearchableText = translator.searchableText(for: "Standalone Ships - F8C Lightning Paint")
        #expect(keywordSearchableText.localizedLowercase.contains("standalone ships"))
        #expect(keywordSearchableText.contains("独立舰船"))
    }

    @Test func hangarItemTranslatorBuildsPhaseTwoDisplaySearchText() throws {
        let dictionary = try HostedHangarItemTranslationClient.decodeDictionary(
            from: makeHangarItemTranslationPayload(),
            expectedLocale: "zh-Hans"
        )
        let translator = HangarItemTranslator(language: .simplifiedChinese, dictionary: dictionary)
        let ship = FleetShip(
            id: 101,
            displayName: "F8C Lightning",
            manufacturer: "Anvil Aerospace",
            role: "Heavy Fighter",
            insurance: "LTI",
            sourcePackageID: 202,
            sourcePackageName: "Package - Praetorian Pack",
            meltValueUSD: 300,
            canGift: false,
            canReclaim: true
        )
        let shipGroup = GroupedFleetShip(representative: ship, ships: [ship])
        let buybackPledge = BuybackPledge(
            id: 303,
            title: "F8C Lightning",
            recoveredValueUSD: 300,
            addedToBuybackAt: Date(timeIntervalSince1970: 1_800_000_000),
            notes: "Recovered from buy back."
        )
        let logEntry = HangarLogEntry(
            id: "log-1",
            occurredAt: Date(timeIntervalSince1970: 1_800_000_000),
            action: .created,
            itemName: "F8C Lightning",
            operatorName: nil,
            priceUSD: 300,
            sourcePledgeID: nil,
            targetPledgeID: "202",
            orderCode: "ABC123",
            reason: "Package - Praetorian Pack",
            rawText: "F8C Lightning created for pledge 202."
        )

        #expect(translator.fleetSourcePackageSummary(for: shipGroup) == "组合包 - 执政官包")
        #expect(translator.fleetSearchableText(for: ship).contains("f8c lightning"))
        #expect(translator.fleetSearchableText(for: ship).contains("f8c 闪电"))
        #expect(translator.buybackSearchableText(for: buybackPledge).contains("f8c 闪电"))
        #expect(translator.hangarLogSearchableText(for: logEntry).contains("f8c 闪电"))
        #expect(translator.hangarLogSearchableText(for: logEntry).contains("组合包 - 执政官包"))
    }

    @Test func hangarItemTranslatorMasksDictionaryTermsForMachineTranslation() throws {
        let dictionary = try HostedHangarItemTranslationClient.decodeDictionary(
            from: makeHangarItemTranslationPayload(),
            expectedLocale: "zh-Hans"
        )
        let translator = HangarItemTranslator(language: .simplifiedChinese, dictionary: dictionary)

        let maskedText = translator.maskedForMachineTranslation(
            "The Anvil F8C Lightning is included in Package - Praetorian Pack."
        )

        #expect(maskedText.maskedText.contains("HXTERM0000HX"))
        #expect(maskedText.maskedText.contains("HXTERM0001HX"))
        #expect(!maskedText.maskedText.contains("Anvil F8C Lightning"))
        #expect(!maskedText.maskedText.contains("Package - Praetorian Pack"))
        #expect(
            maskedText.restoringTerms(in: "已翻译 HXTERM0000HX，来自 HXTERM0001HX。")
                == "已翻译 F8C 闪电，来自 组合包 - 执政官包。"
        )

        let adjacentTermText = MaskedHangarItemText(
            maskedText: "",
            replacements: [
                MaskedHangarItemText.Replacement(token: "HXTERM0000HX", translation: "升级"),
                MaskedHangarItemText.Replacement(token: "HXTERM0001HX", translation: "防卫者"),
                MaskedHangarItemText.Replacement(token: "HXTERM0002HX", translation: "瑞伦"),
                MaskedHangarItemText.Replacement(token: "HXTERM0003HX", translation: "标准版")
            ]
        )
        #expect(
            adjacentTermText.restoringTerms(in: "HXTERM0000HX - HXTERM0001HX到HXTERM0002HXHXTERM0003HX")
                == "升级 - 防卫者 到 瑞伦 标准版"
        )

        let splitEditionText = MaskedHangarItemText(
            maskedText: "",
            replacements: [
                MaskedHangarItemText.Replacement(token: "HXTERM0000HX", translation: "战争债券"),
                MaskedHangarItemText.Replacement(token: "HXTERM0001HX", translation: "版"),
                MaskedHangarItemText.Replacement(token: "HXTERM0002HX", translation: "标准"),
                MaskedHangarItemText.Replacement(token: "HXTERM0003HX", translation: "版")
            ]
        )
        #expect(
            splitEditionText.restoringTerms(in: "HXTERM0000HXHXTERM0001HX / HXTERM0002HXHXTERM0003HX")
                == "战争债券版 / 标准版"
        )

        let spacingDictionary = try HangarItemTranslationDictionary(
            locale: "zh-Hans",
            version: 1,
            generatedAt: nil,
            entries: [
                HangarItemTranslationDictionary.Entry(
                    source: "Upgrade",
                    translation: "升级",
                    kind: "keyword",
                    aliases: []
                ),
                HangarItemTranslationDictionary.Entry(
                    source: "Defender",
                    translation: "防卫者",
                    kind: "ship",
                    aliases: []
                ),
                HangarItemTranslationDictionary.Entry(
                    source: "Railen",
                    translation: "瑞伦",
                    kind: "ship",
                    aliases: []
                ),
                HangarItemTranslationDictionary.Entry(
                    source: "Edition",
                    translation: "版",
                    kind: "keyword",
                    aliases: []
                )
            ]
        )
        let spacingTranslator = HangarItemTranslator(
            language: .simplifiedChinese,
            dictionary: spacingDictionary
        )
        #expect(
            spacingTranslator.normalizedMachineTranslationSpacing(
                "升级 - 防卫者到瑞伦标准版",
                source: "Upgrade - Defender to Railen Standard Edition"
            ) == "升级 - 防卫者 到 瑞伦 标准版"
        )
    }

    @Test func onDeviceTranslationPreloadPersistsCompletedLocaleWhenNoMachineWorkIsNeeded() async throws {
        let tempDirectory = resources.temporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: tempDirectory)
        }
        let dictionary = try HostedHangarItemTranslationClient.decodeDictionary(
            from: makeHangarItemTranslationPayload(),
            expectedLocale: "zh-Hans"
        )
        let translator = HangarItemTranslator(language: .simplifiedChinese, dictionary: dictionary)
        let service = OnDeviceHangarItemTranslationService(directoryURL: tempDirectory)
        var progressUpdates: [OnDeviceHangarItemTranslationPreloadProgress] = []

        #expect(!service.hasAvailableCache(for: .simplifiedChinese))

        await service.preloadTranslations(
            for: ["F8C Lightning", "Anvil F8C Lightning", "Standalone Ships"],
            using: translator,
            progressHandler: { progress in
                progressUpdates.append(progress)
            }
        )

        #expect(service.hasAvailableCache(for: .simplifiedChinese))
        #expect(progressUpdates.last?.phase == .finished)
        #expect(progressUpdates.last?.completedUnitCount == 0)
        #expect(progressUpdates.last?.totalUnitCount == 0)

        let reloadedService = OnDeviceHangarItemTranslationService(directoryURL: tempDirectory)
        await reloadedService.prepareCache()
        #expect(reloadedService.hasAvailableCache(for: .simplifiedChinese))
    }

    @Test func onDeviceTranslationCacheWriterCoalescesIntermediateSnapshots() async throws {
        let tempDirectory = resources.temporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: tempDirectory)
        }
        let recorder = TranslationCacheCoalescingRecorder()
        let writer = OnDeviceTranslationCachePersistenceWriter(
            directoryURL: tempDirectory,
            cacheURL: tempDirectory.appendingPathComponent("translations.json"),
            writeOperation: { snapshot, _, _ in
                await recorder.record(snapshot)
            }
        )

        await writer.schedule(
            makeTranslationCachePersistenceSnapshot(revision: 1)
        )
        await recorder.waitUntilFirstWriteStarts()

        for revision in 2 ... 20 {
            await writer.schedule(
                makeTranslationCachePersistenceSnapshot(revision: revision)
            )
        }
        await recorder.releaseFirstWrite()
        await writer.flush(makeTranslationCachePersistenceSnapshot(revision: 20))

        let writtenRevisions = await recorder.writtenRevisions()
        #expect(writtenRevisions == [1, 20])
    }

    @Test func onDeviceTranslationCacheClearCannotBeUndoneByAnOlderWrite() async throws {
        let tempDirectory = resources.temporaryDirectory()
        let cacheURL = tempDirectory.appendingPathComponent("translations.json")
        defer {
            try? FileManager.default.removeItem(at: tempDirectory)
        }
        let recorder = TranslationCacheWriteRecorder(delayNanoseconds: 80_000_000)
        let writer = OnDeviceTranslationCachePersistenceWriter(
            directoryURL: tempDirectory,
            cacheURL: cacheURL,
            writeOperation: { snapshot, directoryURL, cacheURL in
                await recorder.record(snapshot)
                try? FileManager.default.createDirectory(
                    at: directoryURL,
                    withIntermediateDirectories: true
                )
                try? Data("revision-\(snapshot.revision)".utf8).write(
                    to: cacheURL,
                    options: [.atomic]
                )
            }
        )

        await writer.schedule(makeTranslationCachePersistenceSnapshot(revision: 1))
        try await Task.sleep(nanoseconds: 10_000_000)
        await writer.clear(throughEpoch: 1)
        #expect(!FileManager.default.fileExists(atPath: cacheURL.path))

        await writer.flush(
            makeTranslationCachePersistenceSnapshot(epoch: 1, revision: 1)
        )
        #expect(FileManager.default.fileExists(atPath: cacheURL.path))
        #expect(try String(contentsOf: cacheURL, encoding: .utf8) == "revision-1")
    }

    @Test func onDeviceTranslationSearchTextIncludesEnglishAndCachedItemLanguageText() async throws {
        let tempDirectory = resources.temporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: tempDirectory)
        }
        try FileManager.default.createDirectory(
            at: tempDirectory,
            withIntermediateDirectories: true
        )
        let source = "Upgrade - Defender to Railen Standard Edition"
        let cachePayload = """
        {
          "version": 1,
          "preprocessedLocales": ["zh-Hans"],
          "entries": [
            {
              "source": "\(source)",
              "targetLocale": "zh-Hans",
              "dictionaryVersion": 1,
              "translation": "升级 - 防卫者到瑞伦标准版"
            }
          ]
        }
        """
        try Data(cachePayload.utf8).write(
            to: tempDirectory.appendingPathComponent("translations.json")
        )
        let dictionary = try HangarItemTranslationDictionary(
            locale: "zh-Hans",
            version: 1,
            generatedAt: nil,
            entries: [
                HangarItemTranslationDictionary.Entry(
                    source: "Upgrade",
                    translation: "升级",
                    kind: "keyword",
                    aliases: []
                ),
                HangarItemTranslationDictionary.Entry(
                    source: "Defender",
                    translation: "防卫者",
                    kind: "ship",
                    aliases: []
                ),
                HangarItemTranslationDictionary.Entry(
                    source: "Railen",
                    translation: "瑞伦",
                    kind: "ship",
                    aliases: []
                )
            ]
        )
        let translator = HangarItemTranslator(language: .simplifiedChinese, dictionary: dictionary)
        let service = OnDeviceHangarItemTranslationService(directoryURL: tempDirectory)
        await service.prepareCache()
        let haystack = service.searchableText(for: source, using: translator).localizedLowercase

        #expect(haystack.contains("upgrade - defender to railen standard edition"))
        #expect(haystack.contains("升级 - 防卫者 到 瑞伦 标准版"))
    }

    @Test func appLanguageDrivesUnifiedItemLanguage() throws {
        let suiteName = "HangarItemLanguageTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer {
            defaults.removePersistentDomain(forName: suiteName)
        }

        defaults.set(AppLanguage.english.rawValue, forKey: AppLanguage.storageKey)
        defaults.set(HangarItemLanguage.simplifiedChinese.rawValue, forKey: HangarItemLanguage.storageKey)

        #expect(
            HangarItemLanguage.resolved(
                forAppLanguageRawValue: try #require(
                    defaults.string(forKey: AppLanguage.storageKey)
                ),
                preferredLanguages: ["zh-Hans"]
            ) == .original
        )
        #expect(
            HangarItemLanguage.resolved(
                forAppLanguageRawValue: AppLanguage.simplifiedChinese.rawValue,
                preferredLanguages: ["en-US"]
            ) == .simplifiedChinese
        )
        #expect(
            HangarItemLanguage.resolved(
                forAppLanguageRawValue: AppLanguage.system.rawValue,
                preferredLanguages: ["zh-Hant-HK"]
            ) == .simplifiedChinese
        )
        #expect(
            HangarItemLanguage.resolved(
                forAppLanguageRawValue: AppLanguage.system.rawValue,
                preferredLanguages: ["en-US"]
            ) == .original
        )
    }

    @Test func hostedShipDetailCatalogDecodesCurrentHostedPayloadShape() async throws {
        let data = Data(
            """
            {
              "generatedAt": "2026-04-23T18:47:05.397Z",
              "sourcePageUrl": "https://starcitizen.tools/List_of_pledge_vehicles",
              "shipCount": 244,
              "ships": [
                {
                  "name": "100i",
                  "pageUrl": "https://starcitizen.tools/100i",
                  "manufacturer": "Origin Jumpworks",
                  "career": "Multi-role",
                  "role": "Starter / Touring",
                  "size": "Small",
                  "inGameStatus": "Flight ready",
                  "pledgeAvailability": "Always available",
                  "minCrew": 1,
                  "maxCrew": 1,
                  "description": "A compact starter ship.",
                  "technicalSpecs": [
                    { "label": "Length", "value": "19 m" }
                  ],
                  "technicalSections": [
                    {
                      "title": "Turret",
                      "items": [
                        { "label": "CF-337 Panther Repeater", "value": "2x · S3 · 1,500 ❤️ · A" }
                      ]
                    }
                  ],
                  "specificationSections": [
                    {
                      "tab": "Weapons & Utility",
                      "title": "Turret",
                      "items": [
                        {
                          "name": "CF-337 Panther Repeater",
                          "count": 2,
                          "size": "S3",
                          "subtitle": "1,500 ❤️ · A",
                          "level": 2
                        }
                      ],
                      "summaryBySize": [
                        { "size": "S3", "count": 2, "entryCount": 1 }
                      ]
                    }
                  ],
                  "componentEntries": [],
                  "weaponsUtilityEntries": [
                    {
                      "tab": "Weapons & Utility",
                      "section": "Turret",
                      "name": "CF-337 Panther Repeater",
                      "count": 2,
                      "size": "S3"
                    }
                  ],
                  "componentSummary": {
                    "totalEntries": 0,
                    "totalCount": 0,
                    "bySection": [],
                    "bySize": []
                  },
                  "weaponsUtilitySummary": {
                    "totalEntries": 1,
                    "totalCount": 2,
                    "bySection": [
                      {
                        "tab": "Weapons & Utility",
                        "section": "Turret",
                        "size": "S3",
                        "count": 2,
                        "entryCount": 1
                      }
                    ],
                    "bySize": [
                      {
                        "size": "S3",
                        "count": 2,
                        "entryCount": 1
                      }
                    ]
                  },
                  "unavailableReason": null
                }
              ]
            }
            """.utf8
        )

        let catalog = try HostedShipDetailCatalogClient.decodeCatalog(from: data)
        let match = try #require(catalog.matchShip(named: "Origin 100i"))

        #expect(match.name == "100i")
        #expect(match.manufacturer == "Origin Jumpworks")
        #expect(match.roleSummary == "Multi Role: Starter | Touring")
        #expect(match.size == "Small")
        #expect(match.minCrew == 1)
        #expect(match.maxCrew == 1)
        #expect(match.pageURL == URL(string: "https://starcitizen.tools/100i"))
        #expect(match.technicalSpecs == [.init(label: "Length", value: "19 m")])
        #expect(
            match.technicalSections == [
                .init(
                    title: "Turret",
                    items: [
                        .init(label: "CF-337 Panther Repeater", value: "2x · S3 · 1,500 ❤️ · A")
                    ]
                )
            ]
        )
    }

    @Test func hostedShipDetailCatalogDecodesMatrixLoadoutShape() async throws {
        let data = Data(
            """
            {
              "generatedAt": "2026-04-24T18:47:05.397Z",
              "sourcePageUrl": "https://starcitizen.tools/List_of_pledge_vehicles",
              "detailSourceUrl": "https://robertsspaceindustries.com/en/ship-matrix",
              "shipCount": 1,
              "ships": [
                {
                  "name": "Gladius",
                  "pageUrl": "https://starcitizen.tools/Gladius",
                  "manufacturer": "Aegis Dynamics",
                  "manufacturerSlug": "aegis-dynamics",
                  "career": "Combat",
                  "role": "Light Fighter",
                  "size": "Small",
                  "inGameStatus": "Flight ready",
                  "pledgeAvailability": "Always available",
                  "minCrew": 1,
                  "maxCrew": 1,
                  "description": "A dedicated light fighter built for combat patrols.",
                  "technicalSpecs": [
                    { "label": "Length", "value": "20 m" }
                  ],
                  "technicalSections": [
                    {
                      "title": "Hull",
                      "items": [
                        { "label": "Total health points", "value": "8,500 HP" }
                      ]
                    },
                    {
                      "title": "Weapons",
                      "items": [
                        { "label": "CF-337 Panther Repeater", "value": "2x · S3 · 1,024 HP · A" }
                      ]
                    }
                  ],
                  "specificationSections": [
                    {
                      "tab": "Weapons & Utility",
                      "title": "Weapons",
                      "items": [
                        {
                          "name": "CF-337 Panther Repeater",
                          "internalName": null,
                          "countLabel": "2x",
                          "count": 2,
                          "size": "S3",
                          "sizeNumber": 3,
                          "subtitle": "1,024 HP · A",
                          "level": null,
                          "pageUrl": null
                        }
                      ],
                      "summaryBySize": [
                        { "size": "S3", "sizeNumber": 3, "count": 2, "entryCount": 1 }
                      ]
                    },
                    {
                      "tab": "Avionics & Systems",
                      "title": "Shields",
                      "items": [
                        {
                          "name": "Sentry Shield Generator",
                          "countLabel": "1x",
                          "count": 1,
                          "size": "S1",
                          "sizeNumber": 1,
                          "subtitle": "1,500 HP"
                        }
                      ],
                      "summaryBySize": [
                        { "size": "S1", "sizeNumber": 1, "count": 1, "entryCount": 1 }
                      ]
                    }
                  ],
                  "componentEntries": [
                    {
                      "tab": "Avionics & Systems",
                      "section": "Shields",
                      "name": "Sentry Shield Generator",
                      "countLabel": "1x",
                      "count": 1,
                      "size": "S1",
                      "sizeNumber": 1,
                      "subtitle": "1,500 HP"
                    }
                  ],
                  "weaponsUtilityEntries": [
                    {
                      "tab": "Weapons & Utility",
                      "section": "Weapons",
                      "name": "CF-337 Panther Repeater",
                      "countLabel": "2x",
                      "count": 2,
                      "size": "S3",
                      "sizeNumber": 3,
                      "subtitle": "1,024 HP · A"
                    }
                  ],
                  "componentSummary": {
                    "totalEntries": 1,
                    "totalCount": 1,
                    "bySection": [
                      {
                        "tab": "Avionics & Systems",
                        "section": "Shields",
                        "size": "S1",
                        "sizeNumber": 1,
                        "count": 1,
                        "entryCount": 1
                      }
                    ],
                    "bySize": [
                      { "size": "S1", "sizeNumber": 1, "count": 1, "entryCount": 1 }
                    ]
                  },
                  "weaponsUtilitySummary": {
                    "totalEntries": 1,
                    "totalCount": 2,
                    "bySection": [
                      {
                        "tab": "Weapons & Utility",
                        "section": "Weapons",
                        "size": "S3",
                        "sizeNumber": 3,
                        "count": 2,
                        "entryCount": 1
                      }
                    ],
                    "bySize": [
                      { "size": "S3", "sizeNumber": 3, "count": 2, "entryCount": 1 }
                    ]
                  },
                  "unavailableReason": null
                }
              ]
            }
            """.utf8
        )

        let catalog = try HostedShipDetailCatalogClient.decodeCatalog(from: data)
        let match = try #require(catalog.matchShip(named: "Aegis Gladius"))

        #expect(match.usesRSIShipMatrix)
        #expect(match.pageURL == URL(string: "https://starcitizen.tools/Gladius"))
        #expect(match.hasSpecificationData)
        #expect(match.weaponsUtilitySections.map(\.title) == ["Weapons"])
        #expect(match.componentSections.map(\.title) == ["Shields"])
        #expect(match.weaponsUtilityEntries.first?.name == "CF-337 Panther Repeater")
        #expect(match.weaponsUtilityEntries.first?.item.quantityLabel == "2x")
        #expect(match.weaponsUtilitySummary.totalCount == 2)
        #expect(match.componentSummary.totalCount == 1)
        #expect(match.technicalSectionsForDisplay.map(\.title) == ["Hull"])
    }

    @Test func hostedShipDetailCatalogKeepsMetadataForUnavailableLegacyEntries() async throws {
        let data = Data(
            """
            {
              "generatedAt": "2026-04-24T18:47:05.397Z",
              "sourcePageUrl": "https://starcitizen.tools/List_of_pledge_vehicles",
              "shipCount": 1,
              "ships": [
                {
                  "name": "A.T.L.S.",
                  "pageUrl": "https://starcitizen.tools/A.T.L.S.",
                  "manufacturer": "Argo Astronautics",
                  "manufacturerSlug": "argo-astronautics",
                  "career": "Ground",
                  "role": "Utility",
                  "size": "Vehicle",
                  "inGameStatus": "Flight ready",
                  "pledgeAvailability": "Always available",
                  "minCrew": 1,
                  "maxCrew": 1,
                  "description": null,
                  "technicalSpecs": [
                    { "label": "Maximum Crew", "value": "1" }
                  ],
                  "technicalSections": [],
                  "specificationSections": [],
                  "componentEntries": [],
                  "weaponsUtilityEntries": [],
                  "componentSummary": {
                    "totalEntries": 0,
                    "totalCount": 0,
                    "bySection": [],
                    "bySize": []
                  },
                  "weaponsUtilitySummary": {
                    "totalEntries": 0,
                    "totalCount": 0,
                    "bySection": [],
                    "bySize": []
                  },
                  "unavailableReason": "Legacy collector failed to load this vehicle"
                }
              ]
            }
            """.utf8
        )

        let catalog = try HostedShipDetailCatalogClient.decodeCatalog(from: data)
        let match = try #require(catalog.matchShip(named: "A.T.L.S."))

        #expect(match.isUnavailable)
        #expect(!match.usesRSIShipMatrix)
        #expect(!match.hasSpecificationData)
        #expect(match.size == "Vehicle")
        #expect(match.maxCrew == 1)
        #expect(match.technicalSpecs == [.init(label: "Maximum Crew", value: "1")])
    }

    @Test func hostedShipDetailCatalogUsesSVGManufacturerLogoWhenPreferredVariantIsSVG() async throws {
        let data = Data(
            """
            {
              "generatedAt": "2026-04-23T22:40:00.000Z",
              "manufacturers": [
                {
                  "slug": "origin-jumpworks",
                  "name": "Origin Jumpworks",
                  "aliases": ["Origin"],
                  "logos": {
                    "default": {
                      "path": "media/manufacturers/origin-jumpworks/color.png",
                      "primaryUrl": "https://cdn.example.com/origin-color.png"
                    },
                    "onDarkBackground": {
                      "path": "media/manufacturers/origin-jumpworks/white.svg",
                      "primaryUrl": "https://cdn.example.com/origin-white.svg"
                    }
                  }
                }
              ],
              "ships": [
                {
                  "name": "100i",
                  "pageUrl": "https://starcitizen.tools/100i",
                  "manufacturer": "Origin Jumpworks",
                  "manufacturerSlug": "origin-jumpworks",
                  "career": "Multi-role",
                  "role": "Starter / Touring",
                  "size": "Small",
                  "inGameStatus": "Flight ready",
                  "pledgeAvailability": "Always available",
                  "minCrew": 1,
                  "maxCrew": 1,
                  "description": "A compact starter ship.",
                  "technicalSpecs": [],
                  "technicalSections": [],
                  "unavailableReason": null
                }
              ]
            }
            """.utf8
        )

        let catalog = try HostedShipDetailCatalogClient.decodeCatalog(from: data)
        let match = try #require(catalog.matchShip(named: "100i"))

        #expect(match.manufacturerLogoURL == URL(string: "https://cdn.example.com/origin-white.svg"))
    }

    @Test func hostedShipDetailCatalogRequestsIgnoreLocalURLCacheData() async throws {
        let url = try #require(URL(string: "https://example.com/ship-details.json"))
        let payload = makeHostedShipDetailPayload(
            description: "Fresh feed payload.",
            technicalValue: "1x · S1 · 600 HP · Military (C)"
        )
        let session = resources.session { request in
            #expect(request.url == url)
            #expect(request.cachePolicy == .reloadIgnoringLocalCacheData)

            return (
                try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)),
                payload
            )
        }

        let client = HostedShipDetailCatalogClient(urls: [url], urlSession: session)
        let catalog = try await client.fetchCatalog()

        #expect(catalog.matchShip(named: "100i")?.description == "Fresh feed payload.")
    }

    @Test func clearLocalCacheClearsInjectedCatalogAndResponseCaches() async throws {
        let detailStore = HostedShipDetailCatalogStore()
        let responseCache = URLCache(memoryCapacity: 1_000_000, diskCapacity: 0)
        let feedURL = try #require(URL(string: "https://example.com/ship-details.json"))
        let stalePayload = makeHostedShipDetailPayload(
            description: "Stale cached description.",
            technicalValue: "1x · S1 · 600 HP · Military (C)"
        )
        let freshPayload = makeHostedShipDetailPayload(
            description: "Fresh description after clearing cache.",
            technicalValue: "1x · S1 · 600 HP · Military (C)"
        )

        let staleSession = resources.session { request in
            (
                try #require(HTTPURLResponse(url: request.url ?? feedURL, statusCode: 200, httpVersion: nil, headerFields: nil)),
                stalePayload
            )
        }
        let staleCatalog = try await detailStore.catalog(
            using: HostedShipDetailCatalogClient(urls: [feedURL], urlSession: staleSession)
        )
        #expect(staleCatalog.matchShip(named: "100i")?.description == "Stale cached description.")

        let cachedRequest = URLRequest(url: try #require(URL(string: "https://example.com/cached.json")))
        let cachedResponse = try #require(
            HTTPURLResponse(url: cachedRequest.url!, statusCode: 200, httpVersion: nil, headerFields: nil)
        )
        responseCache.storeCachedResponse(
            CachedURLResponse(response: cachedResponse, data: Data("{}".utf8)),
            for: cachedRequest
        )
        #expect(responseCache.cachedResponse(for: cachedRequest) != nil)

        let imageCache = FakeRemoteImageCache()
        let appModel = AppModel(
            environment: makeTestAppEnvironment(
                sessionStore: FakeSessionStore(storedSnapshot: .empty),
                snapshotStore: FakeSnapshotStore(snapshot: nil),
                hangarRepository: FakeHangarRepository(),
                imageCache: imageCache,
                responseCache: responseCache,
                shipDetailCatalogStore: detailStore
            )
        )

        await appModel.clearLocalCache()

        #expect(responseCache.cachedResponse(for: cachedRequest) == nil)
        #expect(await imageCache.clearCallCount() == 1)

        let freshSession = resources.session { request in
            (
                try #require(HTTPURLResponse(url: request.url ?? feedURL, statusCode: 200, httpVersion: nil, headerFields: nil)),
                freshPayload
            )
        }
        let refreshedCatalog = try await detailStore.catalog(
            using: HostedShipDetailCatalogClient(urls: [feedURL], urlSession: freshSession)
        )
        #expect(
            refreshedCatalog.matchShip(named: "100i")?.description == "Fresh description after clearing cache."
        )

    }

    @Test func fleetRoleFormatterUsesTypeAndPipeSeparatedFocusSummary() async throws {
        #expect(FleetRoleFormatter.summary(type: "combat", focus: "Medium Fighter") == "Combat: Medium Fighter")
        #expect(FleetRoleFormatter.summary(type: "multi", focus: "Starter / Light Fighter") == "Multi: Starter | Light Fighter")
        #expect(FleetRoleFormatter.summary(type: nil, focus: "Light Freight / Starter") == "Light Freight | Starter")
    }

    @Test func fleetRoleTranslationSplitsColonSeparatedPhrases() {
        #expect(
            HangarTranslationPhraseParser.colonSeparatedPhrases(
                in: "Combat: Heavy Tank"
            ) == ["Combat", "Heavy Tank"]
        )
        #expect(
            HangarTranslationPhraseParser.colonSeparatedPhrases(
                in: " Combat : Heavy Tank: Assault "
            ) == ["Combat", "Heavy Tank: Assault"]
        )
        #expect(HangarTranslationPhraseParser.colonSeparatedPhrases(in: "Combat") == nil)
        #expect(HangarTranslationPhraseParser.colonSeparatedPhrases(in: ": Heavy Tank") == nil)
        #expect(HangarTranslationPhraseParser.colonSeparatedPhrases(in: "Combat: ") == nil)
    }

    @Test func fleetPresentationFormatterNormalizesLegacySlashRoleStringsAndShortManufacturers() async throws {
        #expect(
            FleetPresentationFormatter.roleSummary(
                role: "Ground / Racing",
                categories: ["Ground", "Racing"]
            ) == "Ground: Racing"
        )
        #expect(
            FleetPresentationFormatter.roleSummary(
                role: "Transport / Passenger",
                categories: []
            ) == "Transport: Passenger"
        )
        #expect(FleetPresentationFormatter.manufacturerDisplayName("Drake") == "Drake Interplanetary")
    }

    @Test func fleetProjectorFiltersEquipmentAndUsesHostedGreyManufacturer() async throws {
        let catalog = RSIShipCatalog(
            ships: [
                .init(
                    id: 77,
                    name: "MTC",
                    manufacturer: "Grey's Market",
                    msrpUSD: 30,
                    type: "ground",
                    focus: "Racing",
                    imageURL: URL(string: "https://example.com/mtc.webp")
                )
            ]
        )

        let package = HangarPackage(
            id: 500,
            title: "Mixed Package",
            status: "Attributed",
            insurance: "LTI",
            acquiredAt: .now,
            originalValueUSD: 40,
            currentValueUSD: 40,
            canGift: true,
            canReclaim: true,
            canUpgrade: false,
            contents: [
                PackageItem(
                    id: "500-1",
                    title: "Arden-SL Backpack",
                    detail: "FPS equipment",
                    category: .vehicle,
                    imageURL: nil,
                    upgradePricing: nil
                ),
                PackageItem(
                    id: "500-2",
                    title: "GREY MTC",
                    detail: "Ground Vehicle",
                    category: .vehicle,
                    imageURL: nil,
                    upgradePricing: nil
                )
            ]
        )

        let fleet = FleetProjector.project(packages: [package], shipCatalog: catalog)

        #expect(fleet.count == 1)
        #expect(fleet.first?.displayName == "GREY MTC")
        #expect(fleet.first?.manufacturer == "Grey's Market")
        #expect(fleet.first?.role == "Ground: Racing")
        #expect(fleet.first?.roleCategories == ["Ground", "Racing"])
        #expect(fleet.first?.msrpUSD == 30)
        #expect(fleet.first?.meltValueUSD == 40)
    }

    @Test func dragonflyEditionsResolveIndependentlyOfOrderInBothCatalogs() throws {
        let black = #"{"id":"112","name":"Dragonfly Black","msrpUsd":40,"purchasable":true,"role":"Base","pageUrl":"https://starcitizen.tools/Dragonfly","specificationSections":[{"title":"Weapons"}]}"#
        let kitten = #"{"id":"345","name":"Dragonfly Star Kitten Edition","canonicalName":"Dragonfly Black","msrpLabel":"Not For Sale","purchasable":false,"storeAvailable":true,"storeAvailability":"Available","role":"Reward","pageUrl":"https://starcitizen.tools/Dragonfly_Star_Kitten"}"#
        let yellow = #"{"id":"113","name":"Dragonfly Yellowjacket","role":"Yellow"}"#
        for rows in [[black, kitten, yellow], [yellow, kitten, black]] {
            let data = Data(("{\"ships\":[" + rows.joined(separator: ",") + "]}").utf8)
            let store = try HostedShipCatalogClient.decodeCatalog(from: data)
            let details = try HostedShipDetailCatalogClient.decodeCatalog(from: data)
            for title in ["Dragonfly Star Kitten Edition", "Drake Dragonfly Star Kitten", "Drake Interplanetary Dragonfly Star-Kitten Edition"] {
                let reward = try #require(store.matchShip(named: title))
                #expect(reward.id == 345)
                #expect(reward.msrpUSD == nil)
                #expect(reward.storeAvailable == false)
                #expect(reward.storeAvailability == "Unavailable")
                let detail = try #require(details.matchShip(named: title))
                #expect(detail.role == "Reward")
                #expect(detail.pageURL?.lastPathComponent == "Dragonfly_Star_Kitten")
                #expect(!detail.hasSpecificationData)
            }
            #expect(store.matchShip(named: "Dragonfly Black")?.msrpUSD == 40)
            #expect(store.matchShip(named: "Dragonfly Black")?.storeAvailable == true)
            #expect(details.matchShip(named: "Dragonfly Black")?.hasSpecificationData == true)
            #expect(details.matchShip(named: "Dragonfly Yellowjacket")?.role == "Yellow")
            #expect(store.matchShip(named: "Dragonfly Yellowjacket")?.id == 113)
        }
    }

    @Test func fleetProjectorKeepsStarKittenSeparateEvenWhenOnlyBlackIsListed() async throws {
        let catalog = RSIShipCatalog(
            ships: [
                .init(
                    id: 112,
                    name: "Dragonfly Black",
                    manufacturer: "Drake Interplanetary",
                    msrpUSD: 40,
                    type: "competition",
                    focus: "Racing",
                    imageURL: URL(string: "https://example.com/dragonfly-black.webp")
                )
            ]
        )

        let package = HangarPackage(
            id: 777,
            title: "IAE 2955 Referral Bonus",
            status: "Attributed",
            insurance: "120 months",
            acquiredAt: .now,
            originalValueUSD: 0,
            currentValueUSD: 0,
            canGift: false,
            canReclaim: false,
            canUpgrade: false,
            contents: [
                PackageItem(
                    id: "ship-777",
                    title: "Dragonfly Star Kitten Edition",
                    detail: "Drake",
                    category: .vehicle,
                    imageURL: nil,
                    upgradePricing: nil
                )
            ]
        )

        let fleet = FleetProjector.project(packages: [package], shipCatalog: catalog)
        let ship = try #require(fleet.first)
        #expect(ship.manufacturer == "Drake Interplanetary")
        #expect(ship.displayName == "Dragonfly Star Kitten Edition")
        #expect(ship.msrpUSD == nil)
        #expect(ship.msrpLabel == "Not For Sale")
        #expect(ship.imageURL == nil)
        #expect(ship.catalogWarning != nil)

        let reward = RSIShipCatalog.Ship(
            id: 345, name: ship.displayName, manufacturer: "Drake Interplanetary",
            msrpUSD: nil, canonicalName: "Dragonfly Black", type: "Ground", focus: "Racing",
            imageURL: URL(string: "https://example.com/star-kitten.webp")
        )
        let complete = RSIShipCatalog(ships: catalog.ships + [reward])
        let matched = try #require(FleetProjector.project(packages: [package], shipCatalog: complete).first)
        #expect(matched.role == "Ground: Racing")
        #expect(matched.roleCategories == ["Ground", "Racing"])
        #expect(matched.imageURL == reward.imageURL)
        #expect(matched.msrpUSD == nil)
        #expect(matched.msrpLabel == "Not For Sale")
        #expect(matched.catalogWarning == nil)
    }

    @Test func fleetProjectorDropsUnmatchedItemsWithoutInsurance() async throws {
        let package = HangarPackage(
            id: 888,
            title: "BIS Extras",
            status: "Attributed",
            insurance: "Unknown",
            acquiredAt: .now,
            originalValueUSD: 0,
            currentValueUSD: 0,
            canGift: false,
            canReclaim: false,
            canUpgrade: false,
            contents: [
                PackageItem(
                    id: "ship-888",
                    title: "Ship Showdown Flag",
                    detail: "FPS Equipment",
                    category: .vehicle,
                    imageURL: nil,
                    upgradePricing: nil
                ),
                PackageItem(
                    id: "ship-889",
                    title: "Terrapin 2954 Ship Showdown Poster",
                    detail: "FPS Equipment",
                    category: .vehicle,
                    imageURL: nil,
                    upgradePricing: nil
                )
            ]
        )

        let fleet = FleetProjector.project(packages: [package], shipCatalog: nil)

        #expect(fleet.isEmpty)
    }

    @Test func fleetShipsGroupByVisibleShipAttributes() async throws {
        let firstShip = FleetShip(
            id: 1,
            displayName: "Polaris",
            manufacturer: "RSI",
            role: "Capital combat",
            insurance: "LTI",
            sourcePackageID: 101,
            sourcePackageName: "Polaris Expedition Pack",
            meltValueUSD: 750,
            canGift: true,
            canReclaim: true
        )
        let duplicateShip = FleetShip(
            id: 2,
            displayName: "Polaris",
            manufacturer: "RSI",
            role: "Capital combat",
            insurance: "LTI",
            sourcePackageID: 102,
            sourcePackageName: "Fleet Bundle",
            meltValueUSD: 825,
            canGift: false,
            canReclaim: false
        )
        let insuranceVariant = FleetShip(
            id: 3,
            displayName: "Polaris",
            manufacturer: "RSI",
            role: "Capital combat",
            insurance: "120 months",
            sourcePackageID: 103,
            sourcePackageName: "Warbond Pack",
            meltValueUSD: 900,
            canGift: true,
            canReclaim: true
        )

        let grouped = [firstShip, duplicateShip, insuranceVariant].groupedForFleetDisplay

        #expect(grouped.count == 2)
        #expect(grouped.first?.quantity == 2)
        #expect(grouped.first?.totalMeltValueUSD == 1575)
        #expect(grouped.first?.individualMeltValuesUSD == [750, 825])
        #expect(grouped.first?.sourcePackageSummary == "2 packages")
        #expect(grouped.last?.quantity == 1)
        #expect(grouped.last?.representative.insurance == "120 months")
    }

    @Test func profileBackgroundOptionsCacheReusesAndInvalidatesFleetState() async throws {
        let directoryURL = resources.temporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: directoryURL)
        }

        let firstShip = FleetShip(
            id: 1,
            displayName: "Polaris",
            manufacturer: "RSI",
            role: "Capital combat",
            msrpUSD: 975,
            insurance: "LTI",
            sourcePackageID: 101,
            sourcePackageName: "Polaris Pack",
            meltValueUSD: 750,
            canGift: true,
            canReclaim: true
        )
        let duplicateShip = FleetShip(
            id: 2,
            displayName: "Polaris",
            manufacturer: "RSI",
            role: "Capital combat",
            msrpUSD: 975,
            insurance: "LTI",
            sourcePackageID: 102,
            sourcePackageName: "Fleet Pack",
            meltValueUSD: 750,
            canGift: false,
            canReclaim: false,
            imageURL: URL(string: "https://example.com/polaris.webp")
        )
        let cache = ProfileBackgroundOptionsCache(directoryURL: directoryURL)
        let initialOptions = await cache.options(
            for: [firstShip, duplicateShip],
            accountKey: "test-account"
        )

        #expect(initialOptions.count == 1)
        #expect(initialOptions.first?.quantity == 2)
        #expect(initialOptions.first?.imageURL == duplicateShip.imageURL)

        let reloadedCache = ProfileBackgroundOptionsCache(directoryURL: directoryURL)
        let diskOptions = await reloadedCache.cachedOptions(for: "test-account")
        #expect(diskOptions == initialOptions)

        let changedFleet = [
            firstShip,
            FleetShip(
                id: 3,
                displayName: "Zeus Mk II CL",
                manufacturer: "RSI",
                role: "Cargo",
                msrpUSD: 175,
                insurance: "120 months",
                sourcePackageID: 103,
                sourcePackageName: "Zeus Pack",
                meltValueUSD: 150,
                canGift: true,
                canReclaim: true
            )
        ]
        let refreshedOptions = await reloadedCache.options(
            for: changedFleet,
            accountKey: "test-account"
        )

        #expect(refreshedOptions.count == 2)
        #expect(refreshedOptions.map(\.displayName).contains("Zeus Mk II CL"))
    }

    @Test func fleetProjectorPrefersHostedShipImageForMatchedShips() async throws {
        let hangarImageURL = try #require(URL(string: "https://example.com/hangar-thumb.jpg"))
        let hostedImageURL = try #require(URL(string: "https://example.com/ship-listing-wide.webp"))
        let manufacturerLogoURL = try #require(URL(string: "https://example.com/rsi-white.png"))
        let package = HangarPackage(
            id: 700,
            title: "Polaris Expedition Pack",
            status: "Attributed",
            insurance: "LTI",
            acquiredAt: .now,
            originalValueUSD: 975,
            currentValueUSD: 975,
            canGift: true,
            canReclaim: true,
            canUpgrade: false,
            contents: [
                PackageItem(
                    id: "700-1",
                    title: "RSI Polaris",
                    detail: "Capital ship",
                    category: .ship,
                    imageURL: hangarImageURL,
                    upgradePricing: nil
                )
            ]
        )
        let catalog = RSIShipCatalog(
            ships: [
                RSIShipCatalog.Ship(
                    id: 116,
                    name: "Polaris",
                    manufacturer: "Roberts Space Industries",
                    manufacturerLogoURL: manufacturerLogoURL,
                    msrpUSD: 975,
                    type: "combat",
                    focus: "Capital",
                    imageURL: hostedImageURL
                )
            ]
        )

        let fleet = FleetProjector.project(packages: [package], shipCatalog: catalog)

        #expect(fleet.count == 1)
        #expect(fleet.first?.imageURL == hostedImageURL)
        #expect(fleet.first?.manufacturerLogoURL == manufacturerLogoURL)
        #expect(fleet.first?.role == "Combat: Capital")
        #expect(fleet.first?.roleCategories == ["Combat", "Capital"])
        #expect(fleet.first?.msrpUSD == 975)
    }

    @Test func fleetProjectorKeepsUnmatchedShipWhenHostedCatalogMissesIt() async throws {
        let hangarImageURL = try #require(URL(string: "https://example.com/idris-thumb.jpg"))
        let package = HangarPackage(
            id: 701,
            title: "Idris Owner Package",
            status: "Attributed",
            insurance: "LTI",
            acquiredAt: .now,
            originalValueUSD: 1500,
            currentValueUSD: 1500,
            canGift: false,
            canReclaim: true,
            canUpgrade: false,
            contents: [
                PackageItem(
                    id: "701-1",
                    title: "Aegis Idris",
                    detail: "Capital ship",
                    category: .ship,
                    imageURL: hangarImageURL,
                    upgradePricing: nil
                )
            ]
        )
        let catalog = RSIShipCatalog(
            ships: [
                RSIShipCatalog.Ship(
                    id: 27,
                    name: "Idris-M",
                    manufacturer: "Aegis Dynamics",
                    msrpUSD: 1000,
                    type: "combat",
                    focus: "Frigate",
                    imageURL: URL(string: "https://example.com/idris-m.webp")
                ),
                RSIShipCatalog.Ship(
                    id: 28,
                    name: "Idris-P",
                    manufacturer: "Aegis Dynamics",
                    msrpUSD: 1900,
                    type: "combat",
                    focus: "Frigate",
                    imageURL: URL(string: "https://example.com/idris-p.webp")
                )
            ]
        )

        let fleet = FleetProjector.project(packages: [package], shipCatalog: catalog)

        #expect(fleet.count == 1)
        #expect(fleet.first?.displayName == "Aegis Idris")
        #expect(fleet.first?.manufacturer == "Aegis Dynamics")
        #expect(fleet.first?.role == "Capital ship")
        #expect(fleet.first?.roleCategories == ["Capital ship"])
        #expect(fleet.first?.msrpUSD == nil)
        #expect(fleet.first?.imageURL == hangarImageURL)
    }

    @Test func fleetShipSearchHaystackIncludesShipNameAndManufacturer() async throws {
        let ship = FleetShip(
            id: 44,
            displayName: "Cutlass Black",
            manufacturer: "Drake",
            role: "Medium freight",
            insurance: "LTI",
            sourcePackageID: 204,
            sourcePackageName: "Drake Pack",
            meltValueUSD: 110,
            canGift: true,
            canReclaim: true
        )

        #expect(ship.searchHaystack.contains("cutlass black"))
        #expect(ship.searchHaystack.contains("drake"))
    }

    @Test func fleetShipDecodesLegacyCacheWithoutRoleCategories() async throws {
        let json = #"""
        {
          "id": 44,
          "displayName": "Cutlass Black",
          "manufacturer": "Drake",
          "role": "Multi / Medium Freight",
          "insurance": "LTI",
          "sourcePackageID": 204,
          "sourcePackageName": "Drake Pack",
          "meltValueUSD": 110,
          "canGift": true,
          "canReclaim": true
        }
        """#

        let ship = try JSONDecoder().decode(FleetShip.self, from: Data(json.utf8))

        #expect(ship.role == "Multi / Medium Freight")
        #expect(ship.roleCategories == ["Multi", "Medium Freight"])
        #expect(ship.msrpUSD == nil)
    }

    @Test func legacyStoredSessionPayloadStillDecodes() async throws {
        let json = """
        {
          "handle": "citizen-1",
          "displayName": "Citizen One",
          "email": "citizen@example.com",
          "credentials": {
            "loginIdentifier": "citizen@example.com",
            "password": "secret"
          },
          "cookies": [
            {
              "name": "Rsi-Token",
              "value": "cookie-value",
              "domain": ".robertsspaceindustries.com",
              "expiresAt": "2026-04-18T04:00:00Z"
            }
          ]
        }
        """

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let session = try decoder.decode(UserSession.self, from: Data(json.utf8))

        #expect(session.handle == "citizen-1")
        #expect(session.displayName == "Citizen One")
        #expect(session.authMode == .rsiNativeLogin)
        #expect(session.notes == "")
        #expect(session.avatarURL == nil)
        #expect(!session.id.uuidString.isEmpty)
        #expect(session.cookies.count == 1)
        #expect(session.cookies.first?.path == "/")
        #expect(session.cookies.first?.isSecure == true)
        #expect(session.cookies.first?.isHTTPOnly == true)
    }

    @Test func storedSessionsPayloadReplacesExistingAccountInsteadOfDuplicatingIt() async throws {
        let originalSession = makeUserSession(
            handle: "citizen-1",
            email: "citizen@example.com",
            loginIdentifier: "citizen@example.com",
            password: "old-password",
            createdAt: Date(timeIntervalSince1970: 100)
        )
        let refreshedSession = makeUserSession(
            handle: "citizen-1",
            email: "citizen@example.com",
            loginIdentifier: "CITIZEN@example.com",
            password: "new-password",
            createdAt: Date(timeIntervalSince1970: 200)
        )

        let payload = StoredSessionsPayload(
            activeSessionID: originalSession.id,
            sessions: [originalSession]
        ).saving(refreshedSession, makeActive: true)

        #expect(payload.sessions.count == 1)
        #expect(payload.snapshot.activeSession?.id == refreshedSession.id)
        #expect(payload.snapshot.savedSessions.first?.credentials?.password == "new-password")
    }

    @Test func deletingActiveSessionFallsBackToAnotherSavedAccount() async throws {
        let firstSession = makeUserSession(
            handle: "citizen-1",
            email: "citizen-1@example.com",
            loginIdentifier: "citizen-1@example.com",
            password: "secret-1",
            createdAt: Date(timeIntervalSince1970: 100)
        )
        let secondSession = makeUserSession(
            handle: "citizen-2",
            email: "citizen-2@example.com",
            loginIdentifier: "citizen-2@example.com",
            password: "secret-2",
            createdAt: Date(timeIntervalSince1970: 200)
        )

        let payload = StoredSessionsPayload(
            activeSessionID: firstSession.id,
            sessions: [firstSession, secondSession]
        ).deleting(id: firstSession.id)

        #expect(payload.snapshot.activeSession?.id == secondSession.id)
        #expect(payload.snapshot.savedSessions.count == 1)
    }

    @Test func storedSessionsPayloadLimitsSavedAccountsToTenNewestSessions() async throws {
        var payload = StoredSessionsPayload.empty
        var sessions: [UserSession] = []

        for index in 0 ... 10 {
            let session = makeUserSession(
                handle: "citizen-\(index)",
                email: "citizen-\(index)@example.com",
                loginIdentifier: "citizen-\(index)@example.com",
                password: "secret-\(index)",
                createdAt: Date(timeIntervalSince1970: TimeInterval(index))
            )
            sessions.append(session)
            payload = payload.saving(session, makeActive: true)
        }

        #expect(payload.sessions.count == StoredSessionsPayload.maxSavedSessionCount)
        #expect(payload.snapshot.savedSessions.count == StoredSessionsPayload.maxSavedSessionCount)
        #expect(payload.snapshot.activeSession?.id == sessions[10].id)
        let containsOldestSession = payload.sessions.contains { $0.id == sessions[0].id }
        #expect(!containsOldestSession)
    }

    @Test func quickLoginSessionsExcludePreviewAccounts() async throws {
        let liveSession = makeUserSession(
            handle: "citizen-3",
            email: "citizen-3@example.com",
            loginIdentifier: "citizen-3@example.com",
            password: "secret-3",
            createdAt: Date(timeIntervalSince1970: 300)
        )

        let appModel = await MainActor.run {
            AppModel(environment: .preview)
        }

        let quickLoginSessions = await MainActor.run {
            appModel.savedSessions = [.preview, liveSession]
            return appModel.quickLoginSessions
        }

        #expect(quickLoginSessions.map(\.id) == [liveSession.id])
    }

    @Test func sponsorAcknowledgementsStaySortedByContribution() async throws {
        #expect(
            SponsorDirectory.displayedSponsors.map(\.name) == [
                "阿狸",
                "Moiety",
                "BrAhMaJiNg",
                "AJMZBXS",
                "zby005160",
                "baozi3160",
                "新疆宴全羊馆",
                "Nekkonyan"
            ]
        )
    }

    @Test func referralStatsResolverPrefersStructuredLegacyCountOverPageHeuristics() async throws {
        let stats = ReferralStatsResolver.resolve(
            currentLadderCount: 42,
            legacyGraphQLCount: 12,
            legacyParsedCount: 842,
            legacyPageUnavailable: false
        )

        #expect(stats.currentLadderCount == 42)
        #expect(stats.legacyLadderCount == 12)
        #expect(stats.hasLegacyLadder)
        #expect(stats.inviteCode == nil)
    }

    @Test func referralStatsResolverMarksLegacyLadderUnavailableWhenPageIsMissing() async throws {
        let stats = ReferralStatsResolver.resolve(
            currentLadderCount: 7,
            legacyGraphQLCount: 12,
            legacyParsedCount: 12,
            legacyPageUnavailable: true
        )

        #expect(stats.currentLadderCount == 7)
        #expect(stats.legacyLadderCount == nil)
        #expect(!stats.hasLegacyLadder)
    }

    @Test func referralStatsResolverPreservesNormalizedInviteCode() async throws {
        let stats = ReferralStatsResolver.resolve(
            currentLadderCount: 7,
            inviteCode: " star-test-code ",
            legacyGraphQLCount: nil,
            legacyParsedCount: nil,
            legacyPageUnavailable: true
        )

        #expect(stats.inviteCode == "STAR-TEST-CODE")
    }

    @Test func successfulMeltRemovesPackagesImmediatelyWithoutVisibleRefreshState() async throws {
        let session = makeUserSession(
            handle: "melt-action",
            email: "melt-action@example.com",
            loginIdentifier: "melt-action@example.com",
            password: "secret-melt",
            createdAt: Date(timeIntervalSince1970: 905)
        )
        let meltedPackage = HangarPackage(
            id: 4101,
            title: "Gladius and Gold",
            status: "Attributed",
            insurance: "LTI",
            acquiredAt: .now,
            originalValueUSD: 90,
            currentValueUSD: 90,
            canGift: true,
            canReclaim: true,
            canUpgrade: true,
            contents: [
                PackageItem(
                    id: "4101-ship",
                    title: "Aegis Gladius",
                    detail: "Light Fighter",
                    category: .ship,
                    imageURL: nil,
                    upgradePricing: nil
                )
            ]
        )
        let survivingPackage = HangarPackage(
            id: 4102,
            title: "Cutter Scout",
            status: "Attributed",
            insurance: "120 months",
            acquiredAt: .now,
            originalValueUSD: 50,
            currentValueUSD: 50,
            canGift: true,
            canReclaim: true,
            canUpgrade: true,
            contents: [
                PackageItem(
                    id: "4102-ship",
                    title: "Drake Cutter Scout",
                    detail: "Starter",
                    category: .ship,
                    imageURL: nil,
                    upgradePricing: nil
                )
            ]
        )
        let cachedSnapshot = PreviewHangarRepository.sampleSnapshot.updatingHangar(
            packages: [meltedPackage, survivingPackage],
            fleet: [
                FleetShip(
                    id: 9001,
                    displayName: "Gladius",
                    manufacturer: "Aegis Dynamics",
                    role: "Combat: Light Fighter",
                    insurance: "LTI",
                    sourcePackageID: meltedPackage.id,
                    sourcePackageName: meltedPackage.title,
                    meltValueUSD: 90,
                    canGift: true,
                    canReclaim: true
                )
            ],
            lastSyncedAt: Date(timeIntervalSince1970: 906)
        )

        let repository = FakeHangarRepository(hangarSnapshot: cachedSnapshot)
        let response = repository.holdHangarRefresh(removing: [meltedPackage.id])
        defer { Task { await response.open() } }
        let appModel = AppModel(
            environment: makeTestAppEnvironment(
                sessionStore: FakeSessionStore(
                    storedSnapshot: StoredSessionsSnapshot(activeSession: session, savedSessions: [session])
                ),
                snapshotStore: FakeSnapshotStore(snapshot: cachedSnapshot),
                hangarRepository: repository
            )
        )
        appModel.session = session
        appModel.savedSessions = [session]
        appModel.loadState = .loaded(cachedSnapshot)

        let packageGroup = try #require([meltedPackage].groupedForInventoryDisplay.first)

        try await appModel.melt(packageGroup: packageGroup, quantity: 1)

        let updatedSnapshot = try #require(appModel.snapshot)
        #expect(updatedSnapshot.packages.map(\.id) == [survivingPackage.id])
        #expect(updatedSnapshot.fleet.isEmpty)
        #expect(appModel.activeRefreshScope == nil)
        #expect(appModel.refreshProgress == nil)
        #expect(!appModel.isRefreshing)

        await response.open()
        await appModel.waitForAccountOperationJobs()
        #expect(repository.invocationLog().contains("hangar-partial"))
    }

    @Test func bulkMeltRemovesAllSelectedPledgesAndSubmitsAllIDs() async throws {
        let session = makeUserSession(
            handle: "bulk-melt-action",
            email: "bulk-melt-action@example.com",
            loginIdentifier: "bulk-melt-action@example.com",
            password: "secret-bulk-melt",
            createdAt: Date(timeIntervalSince1970: 907)
        )
        let firstPackage = makeHangarActionPackage(
            id: 4201,
            title: "Gladius Pack",
            canGift: true,
            canReclaim: true,
            originalValueUSD: 90
        )
        let secondPackage = makeHangarActionPackage(
            id: 4202,
            title: "Cutter Pack",
            canGift: false,
            canReclaim: true,
            originalValueUSD: 50
        )
        let cachedSnapshot = PreviewHangarRepository.sampleSnapshot.updatingHangar(
            packages: [firstPackage, secondPackage],
            fleet: [],
            lastSyncedAt: Date(timeIntervalSince1970: 908)
        )
        let repository = FakeHangarRepository(hangarSnapshot: cachedSnapshot)
        let response = repository.holdHangarRefresh(removing: [firstPackage.id, secondPackage.id])
        defer { Task { await response.open() } }
        let appModel = AppModel(
            environment: makeTestAppEnvironment(
                sessionStore: FakeSessionStore(
                    storedSnapshot: StoredSessionsSnapshot(activeSession: session, savedSessions: [session])
                ),
                snapshotStore: FakeSnapshotStore(snapshot: cachedSnapshot),
                hangarRepository: repository
            )
        )
        appModel.session = session
        appModel.savedSessions = [session]
        appModel.loadState = .loaded(cachedSnapshot)

        let packageGroups = [firstPackage, secondPackage].groupedForInventoryDisplay

        try await appModel.melt(packageGroups: packageGroups)

        let updatedSnapshot = try #require(appModel.snapshot)
        #expect(updatedSnapshot.packages.isEmpty)
        #expect(await repository.meltRequests() == [[firstPackage.id, secondPackage.id]])

        await response.open()
        await appModel.waitForAccountOperationJobs()
        #expect(repository.invocationLog().contains("hangar-partial"))
    }

    @Test func bulkGiftRejectsSelectionWhenAnySelectedPledgeCannotBeGifted() async throws {
        let session = makeUserSession(
            handle: "bulk-gift-action",
            email: "bulk-gift-action@example.com",
            loginIdentifier: "bulk-gift-action@example.com",
            password: "secret-bulk-gift",
            createdAt: Date(timeIntervalSince1970: 909)
        )
        let giftablePackage = makeHangarActionPackage(
            id: 4301,
            title: "Giftable Pledge",
            canGift: true,
            canReclaim: true,
            originalValueUSD: 90
        )
        let lockedPackage = makeHangarActionPackage(
            id: 4302,
            title: "Locked Pledge",
            canGift: false,
            canReclaim: true,
            originalValueUSD: 50
        )
        let cachedSnapshot = PreviewHangarRepository.sampleSnapshot.updatingHangar(
            packages: [giftablePackage, lockedPackage],
            fleet: [],
            lastSyncedAt: Date(timeIntervalSince1970: 910)
        )
        let repository = FakeHangarRepository(hangarSnapshot: cachedSnapshot)
        let appModel = AppModel(
            environment: makeTestAppEnvironment(
                sessionStore: FakeSessionStore(
                    storedSnapshot: StoredSessionsSnapshot(activeSession: session, savedSessions: [session])
                ),
                snapshotStore: FakeSnapshotStore(snapshot: cachedSnapshot),
                hangarRepository: repository
            )
        )
        appModel.session = session
        appModel.savedSessions = [session]
        appModel.loadState = .loaded(cachedSnapshot)

        do {
            try await appModel.gift(
                packageGroups: [giftablePackage, lockedPackage].groupedForInventoryDisplay,
                recipientName: "",
                recipientEmail: "recipient@example.com"
            )
            Issue.record("Expected bulk gift to reject a mixed giftable and non-giftable selection.")
        } catch let error as HangarAccountActionError {
            #expect(error == .ineligibleGiftSelection)
        } catch {
            Issue.record("Expected HangarAccountActionError, got \(error).")
        }

        #expect(await repository.giftRequests().isEmpty)
    }

    @Test func characterRepairUsesUpdatedSettingsPayloadAndShowsCompletionBanner() async throws {
        let session = makeUserSession(
            handle: "repair-action",
            email: "repair-action@example.com",
            loginIdentifier: "repair-action@example.com",
            password: "",
            createdAt: Date(timeIntervalSince1970: 911)
        )
        let repository = FakeHangarRepository()
        let appModel = AppModel(
            environment: makeTestAppEnvironment(
                sessionStore: FakeSessionStore(
                    storedSnapshot: StoredSessionsSnapshot(activeSession: session, savedSessions: [session])
                ),
                snapshotStore: FakeSnapshotStore(snapshot: nil),
                hangarRepository: repository
            )
        )
        appModel.session = session
        appModel.savedSessions = [session]

        try await appModel.requestCharacterRepair(
            reason: "  My character cannot load  ",
            issueCouncilURL: "  https://issue-council.robertsspaceindustries.com/projects/STAR-CITIZEN/issues/STARC-1  "
        )

        #expect(await repository.characterRepairRequests() == [
            RecordedCharacterRepairRequest(
                reason: "My character cannot load",
                issueCouncilURL: "https://issue-council.robertsspaceindustries.com/projects/STAR-CITIZEN/issues/STARC-1"
            )
        ])
        #expect(appModel.transientBanner?.title == "Success")
        #expect(appModel.transientBanner?.message == "Your character repair request was submitted")
    }

    @Test func characterRepairUsesDefaultReasonWhenReasonIsBlank() async throws {
        let session = makeUserSession(
            handle: "repair-default-reason",
            email: "repair-default-reason@example.com",
            loginIdentifier: "repair-default-reason@example.com",
            password: "",
            createdAt: Date(timeIntervalSince1970: 912)
        )
        let repository = FakeHangarRepository()
        let appModel = AppModel(
            environment: makeTestAppEnvironment(
                sessionStore: FakeSessionStore(
                    storedSnapshot: StoredSessionsSnapshot(activeSession: session, savedSessions: [session])
                ),
                snapshotStore: FakeSnapshotStore(snapshot: nil),
                hangarRepository: repository
            )
        )
        appModel.session = session
        appModel.savedSessions = [session]

        try await appModel.requestCharacterRepair(
            reason: "  \n\t  ",
            issueCouncilURL: nil
        )

        #expect(await repository.characterRepairRequests() == [
            RecordedCharacterRepairRequest(
                reason: "My character is broken and needs repair.",
                issueCouncilURL: nil
            )
        ])
    }

    @Test func characterRepairCooldownPersistsAcrossAppModelInstances() async throws {
        let suiteName = "character-repair-cooldown-\(UUID().uuidString)"
        let userDefaults = try #require(UserDefaults(suiteName: suiteName))
        defer {
            userDefaults.removePersistentDomain(forName: suiteName)
        }

        let session = makeUserSession(
            handle: "repair-cooldown",
            email: "repair-cooldown@example.com",
            loginIdentifier: "repair-cooldown@example.com",
            password: "",
            createdAt: Date(timeIntervalSince1970: 913)
        )
        let firstRepository = FakeHangarRepository()
        let firstAppModel = AppModel(
            environment: makeTestAppEnvironment(
                sessionStore: FakeSessionStore(
                    storedSnapshot: StoredSessionsSnapshot(activeSession: session, savedSessions: [session])
                ),
                snapshotStore: FakeSnapshotStore(snapshot: nil),
                hangarRepository: firstRepository,
                userDefaults: userDefaults
            )
        )
        firstAppModel.session = session

        let requestStartedAt = Date.now
        try await firstAppModel.requestCharacterRepair(reason: "Broken character", issueCouncilURL: nil)
        let requestFinishedAt = Date.now
        let cooldownEndsAt = userDefaults.double(forKey: "account.characterRepair.cooldownUntil.\(session.id.uuidString.lowercased())")
        #expect(cooldownEndsAt >= requestStartedAt.addingTimeInterval(3_600).timeIntervalSince1970)
        #expect(cooldownEndsAt <= requestFinishedAt.addingTimeInterval(3_600).timeIntervalSince1970)
        let referenceDate = Date(timeIntervalSince1970: cooldownEndsAt - 3_600)
        #expect(firstAppModel.characterRepairCooldownRemainingSeconds(at: referenceDate) == 3_600)

        let secondRepository = FakeHangarRepository()
        let secondAppModel = AppModel(
            environment: makeTestAppEnvironment(
                sessionStore: FakeSessionStore(
                    storedSnapshot: StoredSessionsSnapshot(activeSession: session, savedSessions: [session])
                ),
                snapshotStore: FakeSnapshotStore(snapshot: nil),
                hangarRepository: secondRepository,
                userDefaults: userDefaults
            )
        )
        secondAppModel.session = session
        #expect(secondAppModel.characterRepairCooldownRemainingSeconds(at: referenceDate) == 3_600)

        do {
            try await secondAppModel.requestCharacterRepair(reason: "Retry", issueCouncilURL: nil)
            Issue.record("Expected the persisted Character Repair cooldown to block the retry.")
        } catch let error as HangarAccountActionError {
            guard case let .characterRepairCooldownActive(remainingSeconds) = error else {
                Issue.record("Expected characterRepairCooldownActive, got \(error).")
                return
            }
            #expect(remainingSeconds > 0 && remainingSeconds <= 3_600)
        }

        #expect(await secondRepository.characterRepairRequests().isEmpty)
        #expect(secondAppModel.characterRepairCooldownRemainingSeconds(at: Date(timeIntervalSince1970: cooldownEndsAt)) == 0)
    }

    @Test func characterRepairPersistsServerReportedCooldown() async throws {
        let suiteName = "character-repair-server-cooldown-\(UUID().uuidString)"
        let userDefaults = try #require(UserDefaults(suiteName: suiteName))
        defer {
            userDefaults.removePersistentDomain(forName: suiteName)
        }

        let session = makeUserSession(
            handle: "repair-server-cooldown",
            email: "repair-server-cooldown@example.com",
            loginIdentifier: "repair-server-cooldown@example.com",
            password: "",
            createdAt: Date(timeIntervalSince1970: 914)
        )
        let repository = FakeHangarRepository(
            characterRepairResult: CharacterRepairResult(
                wasSuccessful: false,
                failureMessage: "RSI cooldown",
                cooldownRemainingSeconds: 1_800,
                updatedCookies: []
            )
        )
        let appModel = AppModel(
            environment: makeTestAppEnvironment(
                sessionStore: FakeSessionStore(
                    storedSnapshot: StoredSessionsSnapshot(activeSession: session, savedSessions: [session])
                ),
                snapshotStore: FakeSnapshotStore(snapshot: nil),
                hangarRepository: repository,
                userDefaults: userDefaults
            )
        )
        appModel.session = session

        let requestStartedAt = Date.now
        do {
            try await appModel.requestCharacterRepair(reason: "Broken character", issueCouncilURL: nil)
            Issue.record("Expected RSI's Character Repair cooldown to be surfaced.")
        } catch let error as HangarAccountActionError {
            #expect(error == .characterRepairCooldownActive(remainingSeconds: 1_800))
        }

        let requestFinishedAt = Date.now
        let cooldownEndsAt = userDefaults.double(forKey: "account.characterRepair.cooldownUntil.\(session.id.uuidString.lowercased())")
        #expect(cooldownEndsAt >= requestStartedAt.addingTimeInterval(1_800).timeIntervalSince1970)
        #expect(cooldownEndsAt <= requestFinishedAt.addingTimeInterval(1_800).timeIntervalSince1970)
        #expect(appModel.characterRepairCooldownRemainingSeconds(at: Date(timeIntervalSince1970: cooldownEndsAt - 1_800)) == 1_800)
        #expect(appModel.characterRepairCooldownRemainingSeconds(at: Date(timeIntervalSince1970: cooldownEndsAt)) == 0)
    }

    @Test func successfulUpgradeRemovesConsumedUpgradeImmediatelyWithoutVisibleRefreshState() async throws {
        let session = makeUserSession(
            handle: "upgrade-action",
            email: "upgrade-action@example.com",
            loginIdentifier: "upgrade-action@example.com",
            password: "secret-upgrade",
            createdAt: Date(timeIntervalSince1970: 907)
        )
        let upgradePackage = HangarPackage(
            id: 5101,
            title: "Gladius to Sabre Upgrade",
            status: "Attributed",
            insurance: "None",
            acquiredAt: .now,
            originalValueUSD: 20,
            currentValueUSD: 20,
            canGift: true,
            canReclaim: true,
            canUpgrade: false,
            upgradeMetadata: HangarPackage.UpgradeMetadata(
                id: 77,
                name: "Gladius to Sabre Upgrade",
                upgradeType: "ship_upgrade",
                matchItems: [.init(id: nil, name: "Gladius")],
                targetItems: [.init(id: nil, name: "Sabre")]
            ),
            contents: [
                PackageItem(
                    id: "5101-upgrade",
                    title: "Gladius to Sabre Upgrade",
                    detail: "Upgrade",
                    category: .upgrade,
                    imageURL: nil,
                    upgradePricing: nil
                )
            ]
        )
        let targetPackage = HangarPackage(
            id: 5102,
            title: "Gladius Owner Pack",
            status: "Attributed",
            insurance: "LTI",
            acquiredAt: .now,
            originalValueUSD: 90,
            currentValueUSD: 90,
            canGift: true,
            canReclaim: true,
            canUpgrade: true,
            contents: [
                PackageItem(
                    id: "5102-ship",
                    title: "Aegis Gladius",
                    detail: "Light Fighter",
                    category: .ship,
                    imageURL: nil,
                    upgradePricing: nil
                )
            ]
        )
        let cachedSnapshot = PreviewHangarRepository.sampleSnapshot.updatingHangar(
            packages: [upgradePackage, targetPackage],
            fleet: [
                FleetShip(
                    id: 9002,
                    displayName: "Gladius",
                    manufacturer: "Aegis Dynamics",
                    role: "Combat: Light Fighter",
                    insurance: "LTI",
                    sourcePackageID: targetPackage.id,
                    sourcePackageName: targetPackage.title,
                    meltValueUSD: 90,
                    canGift: true,
                    canReclaim: true
                )
            ],
            lastSyncedAt: Date(timeIntervalSince1970: 908)
        )

        let repository = FakeHangarRepository(hangarSnapshot: cachedSnapshot)
        let response = repository.holdHangarRefresh(removing: [upgradePackage.id])
        defer { Task { await response.open() } }
        let appModel = AppModel(
            environment: makeTestAppEnvironment(
                sessionStore: FakeSessionStore(
                    storedSnapshot: StoredSessionsSnapshot(activeSession: session, savedSessions: [session])
                ),
                snapshotStore: FakeSnapshotStore(snapshot: cachedSnapshot),
                hangarRepository: repository
            )
        )
        appModel.session = session
        appModel.savedSessions = [session]
        appModel.loadState = .loaded(cachedSnapshot)

        let packageGroup = try #require([upgradePackage].groupedForInventoryDisplay.first)
        let target = UpgradeTargetCandidate(
            pledgeID: targetPackage.id,
            title: targetPackage.title,
            status: targetPackage.status,
            insurance: targetPackage.insurance,
            thumbnailURL: nil
        )

        try await appModel.applyUpgrade(packageGroup: packageGroup, target: target)

        let updatedSnapshot = try #require(appModel.snapshot)
        #expect(updatedSnapshot.packages.map(\.id) == [targetPackage.id])
        #expect(updatedSnapshot.fleet.map(\.sourcePackageID) == [targetPackage.id])
        #expect(appModel.activeRefreshScope == nil)
        #expect(appModel.refreshProgress == nil)
        #expect(!appModel.isRefreshing)

        await response.open()
        await appModel.waitForAccountOperationJobs()
        #expect(repository.invocationLog().contains("hangar-partial"))
    }

    @Test(arguments: [false, true])
    func updateRefreshWarnsOnlyWhileRefreshingAndRunsOnce(fails: Bool) async throws {
        let session = makeUserSession(handle: "pilot", email: "pilot@example.invalid",
                                      loginIdentifier: "pilot@example.invalid", password: "fixture", createdAt: .now,
                                      cookies: [makeSessionCookie(name: "Rsi-Token", value: "fixture")])
        let cached = PreviewHangarRepository.sampleSnapshot
        let repository = FakeHangarRepository()
        let environment = makeTestAppEnvironment(
            sessionStore: FakeSessionStore(storedSnapshot: .init(activeSession: session, savedSessions: [session])),
            snapshotStore: FakeSnapshotStore(snapshot: cached), hangarRepository: repository
        )
        resources.defaults.set("1.0.0 (1)", forKey: "app.lastLaunchedVersion")
        resources.defaults.set(HangarItemTranslationMissMode.onDevice.rawValue, forKey: HangarItemTranslationMissMode.storageKey)
        let model = AppModel(environment: environment)
        repository.fetchOverride = { [weak model] _, _ in
            let model = try #require(model)
            #expect(model.snapshot == cached)
            #expect(model.isRefreshing(.full))
            #expect(model.refreshPresentation.indicatorStyle == .updateWarning)
            #expect(model.refreshPresentation.isVisible)
            if fails { throw URLError(.notConnectedToInternet) }
            return cached
        }
        await model.bootstrap()
        #expect(repository.invocationLog() == ["full"])
        #expect(!model.isRefreshing)
        #expect(!model.refreshPresentation.isVisible)
        #expect(model.refreshPresentation.indicatorStyle == .standardCard)
        #expect((model.lastRefreshErrorMessage != nil) == fails)
        #expect(model.snapshot?.packages == cached.packages)
        #expect(model.itemTranslationMethodPrompt == nil)

        // Regular auto-refresh is disabled in this fixture.
        let nextLaunch = AppModel(environment: environment)
        await nextLaunch.bootstrap()
        #expect(repository.invocationLog() == ["full"])
        #expect(!nextLaunch.refreshPresentation.isVisible)
    }

    @Test func cancelledUpdateRefreshClearsTheWarning() async throws {
        let session = UserSession.preview
        let started = TestGate()
        let response = TestGate()
        let repository = FakeHangarRepository()
        repository.fetchOverride = { _, _ in
            await started.open()
            try await response.wait()
            return PreviewHangarRepository.sampleSnapshot
        }
        resources.defaults.set("1.0.0 (1)", forKey: "app.lastLaunchedVersion")
        let model = AppModel(environment: makeTestAppEnvironment(
            sessionStore: FakeSessionStore(storedSnapshot: .init(activeSession: session, savedSessions: [session])),
            snapshotStore: FakeSnapshotStore(snapshot: PreviewHangarRepository.sampleSnapshot),
            hangarRepository: repository
        ))
        let task = Task { await model.bootstrap() }
        defer { task.cancel(); Task { await response.open() } }
        try await started.wait()
        #expect(model.refreshPresentation.indicatorStyle == .updateWarning)
        task.cancel()
        await task.value
        #expect(!model.refreshPresentation.isVisible)
        #expect(model.startupActivity == nil)
    }

    @Test func startupSuccessBelongsToTheCurrentRestoredSession() async throws {
        let session = UserSession.preview
        let model = AppModel(environment: makeTestAppEnvironment(
            sessionStore: FakeSessionStore(storedSnapshot: .init(activeSession: session, savedSessions: [session])),
            snapshotStore: FakeSnapshotStore(snapshot: PreviewHangarRepository.sampleSnapshot),
            hangarRepository: FakeHangarRepository(snapshot: PreviewHangarRepository.sampleSnapshot)
        ))
        await model.bootstrap()
        let launch = try #require(model.startupActivity)
        #expect(launch.isComplete)
        #expect(model.snapshot != nil)

        let resume = AppModel.StartupActivity(kind: .resume)
        model.startupActivity = resume
        model.finishStartup(launch)
        #expect(model.startupActivity == resume)
        model.lastRefreshErrorMessage = "Offline"
        model.finishStartup(resume)
        #expect(model.startupActivity == nil)
    }

    @Test func activationOnlyRestoresAgainAfterBackgrounding() async throws {
        let session = UserSession.preview
        let model = AppModel(environment: makeTestAppEnvironment(
            sessionStore: FakeSessionStore(storedSnapshot: .init(activeSession: session, savedSessions: [session])),
            snapshotStore: FakeSnapshotStore(snapshot: PreviewHangarRepository.sampleSnapshot),
            hangarRepository: FakeHangarRepository(snapshot: PreviewHangarRepository.sampleSnapshot)
        ))
        await model.bootstrap()
        let launch = try #require(model.startupActivity)
        #expect(launch.kind == .launch)
        await model.handleAppDidBecomeActive()
        #expect(model.startupActivity == launch)

        model.startupActivity = nil
        model.handleAppDidLeaveActiveState(enteredBackground: false)
        await model.handleAppDidBecomeActive()
        #expect(model.startupActivity == nil)

        model.handleAppDidLeaveActiveState(enteredBackground: true)
        model.handleAppDidLeaveActiveState(enteredBackground: false)
        await model.handleAppDidBecomeActive()
        let resume = try #require(model.startupActivity)
        #expect(resume.kind == .resume && resume.isComplete)
        await model.handleAppDidBecomeActive()
        #expect(model.startupActivity == resume)
    }

    @Test func loadingErrorsDistinguishLaunchFromResume() async throws {
        let session = UserSession.preview
        let repository = FakeHangarRepository(error: AuthenticationError.unavailable("Offline"))
        let model = AppModel(environment: makeTestAppEnvironment(
            sessionStore: FakeSessionStore(storedSnapshot: .init(activeSession: session, savedSessions: [session])),
            snapshotStore: FakeSnapshotStore(snapshot: nil), hangarRepository: repository
        ))
        await model.bootstrap()
        let launch = try #require(model.lastRefreshErrorMessage)
        #expect(launch.hasPrefix("Error while opening the app\n"))
        #expect(launch.contains("Offline"))
        #expect(model.startupActivity == nil)

        model.handleAppDidLeaveActiveState(enteredBackground: true)
        await model.handleAppDidBecomeActive()
        let resume = try #require(model.lastRefreshErrorMessage)
        #expect(resume.hasPrefix("Error while resuming the app\n"))
        #expect(resume.contains("Offline"))
        #expect(model.startupActivity == nil)
    }

    @Test func startupDoesNotReportSuccessWithoutAnAccount() async {
        let model = AppModel(environment: makeTestAppEnvironment(
            sessionStore: FakeSessionStore(storedSnapshot: .empty),
            snapshotStore: FakeSnapshotStore(snapshot: nil),
            hangarRepository: FakeHangarRepository(snapshot: PreviewHangarRepository.sampleSnapshot)
        ))
        await model.bootstrap()
        #expect(model.startupActivity == nil)
    }

    @Test func refreshFailureKeepsCachedSnapshotVisibleWhenRefreshFails() async throws {
        let session = makeUserSession(
            handle: "citizen-cache",
            email: "citizen-cache@example.com",
            loginIdentifier: "citizen-cache@example.com",
            password: "secret-cache",
            createdAt: Date(timeIntervalSince1970: 500),
            cookies: [makeSessionCookie(name: "Rsi-Token", value: "test-session")]
        )
        let cachedSnapshot = PreviewHangarRepository.sampleSnapshot
        let sessionStore = FakeSessionStore(
            storedSnapshot: StoredSessionsSnapshot(activeSession: session, savedSessions: [session])
        )
        let snapshotStore = FakeSnapshotStore(snapshot: cachedSnapshot)
        let failingRepository = FakeHangarRepository(
            error: AuthenticationError.unavailable("RSI refresh timed out.")
        )

        let appModel = await MainActor.run {
            AppModel(
                environment: makeTestAppEnvironment(
                    sessionStore: sessionStore,
                    snapshotStore: snapshotStore,
                    hangarRepository: failingRepository
                )
            )
        }

        await appModel.bootstrap()
        await appModel.refresh()

        let restoredSnapshot = await MainActor.run { appModel.snapshot }
        let refreshErrorMessage = await MainActor.run { appModel.lastRefreshErrorMessage }
        let stillLoaded = await MainActor.run {
            if case .loaded = appModel.loadState {
                return true
            }

            return false
        }

        #expect(restoredSnapshot?.replacingSections(cachedSnapshot.sections) == cachedSnapshot)
        #expect(Set(restoredSnapshot?.sections.failedSections ?? []) == Set([.hangar, .buyback, .account]))
        #expect(restoredSnapshot?.sections.hangarLog == cachedSnapshot.sections.hangarLog)
        #expect(stillLoaded)
        #expect(refreshErrorMessage == "Unable to refresh the full account snapshot. RSI refresh timed out.")
    }

    @Test func refreshHangarScopeUpdatesOnlyHangarBackedSections() async throws {
        let session = makeUserSession(
            handle: "hangar-scope",
            email: "hangar-scope@example.com",
            loginIdentifier: "hangar-scope@example.com",
            password: "secret-hangar",
            createdAt: Date(timeIntervalSince1970: 600),
            cookies: [makeSessionCookie(name: "Rsi-Token", value: "test-session")]
        )
        let cachedSnapshot = PreviewHangarRepository.sampleSnapshot
        let refreshedSnapshot = cachedSnapshot.updatingHangar(
            packages: Array(cachedSnapshot.packages.prefix(1)),
            fleet: Array(cachedSnapshot.fleet.prefix(1)),
            lastSyncedAt: Date(timeIntervalSince1970: 601)
        )
        let repository = FakeHangarRepository(hangarSnapshot: refreshedSnapshot)

        let appModel = await MainActor.run {
            AppModel(
                environment: makeTestAppEnvironment(
                    sessionStore: FakeSessionStore(
                        storedSnapshot: StoredSessionsSnapshot(activeSession: session, savedSessions: [session])
                    ),
                    snapshotStore: FakeSnapshotStore(snapshot: cachedSnapshot),
                    hangarRepository: repository
                )
            )
        }

        await appModel.bootstrap()
        await appModel.refresh(scope: .hangar)

        let updatedSnapshot = try #require(await MainActor.run { appModel.snapshot })
        let invocationLog = await repository.invocationLog()

        #expect(updatedSnapshot.packages == refreshedSnapshot.packages)
        #expect(updatedSnapshot.fleet == refreshedSnapshot.fleet)
        #expect(updatedSnapshot.buyback == cachedSnapshot.buyback)
        #expect(updatedSnapshot.storeCreditUSD == cachedSnapshot.storeCreditUSD)
        #expect(updatedSnapshot.totalSpendUSD == cachedSnapshot.totalSpendUSD)
        #expect(updatedSnapshot.referralStats == cachedSnapshot.referralStats)
        #expect(invocationLog == ["hangar"])
    }

    @Test func refreshBuybackScopeUpdatesOnlyBuybackSection() async throws {
        let session = makeUserSession(
            handle: "buyback-scope",
            email: "buyback-scope@example.com",
            loginIdentifier: "buyback-scope@example.com",
            password: "secret-buyback",
            createdAt: Date(timeIntervalSince1970: 700),
            cookies: [makeSessionCookie(name: "Rsi-Token", value: "test-session")]
        )
        let cachedSnapshot = PreviewHangarRepository.sampleSnapshot
        let refreshedSnapshot = cachedSnapshot.updatingBuyback(
            buyback: Array(cachedSnapshot.buyback.prefix(1)),
            lastSyncedAt: Date(timeIntervalSince1970: 701)
        )
        let repository = FakeHangarRepository(buybackSnapshot: refreshedSnapshot)

        let appModel = await MainActor.run {
            AppModel(
                environment: makeTestAppEnvironment(
                    sessionStore: FakeSessionStore(
                        storedSnapshot: StoredSessionsSnapshot(activeSession: session, savedSessions: [session])
                    ),
                    snapshotStore: FakeSnapshotStore(snapshot: cachedSnapshot),
                    hangarRepository: repository
                )
            )
        }

        await appModel.bootstrap()
        await appModel.refresh(scope: .buyback)

        let updatedSnapshot = try #require(await MainActor.run { appModel.snapshot })
        let invocationLog = await repository.invocationLog()

        #expect(updatedSnapshot.buyback == refreshedSnapshot.buyback)
        #expect(updatedSnapshot.packages == cachedSnapshot.packages)
        #expect(updatedSnapshot.fleet == cachedSnapshot.fleet)
        #expect(updatedSnapshot.storeCreditUSD == cachedSnapshot.storeCreditUSD)
        #expect(updatedSnapshot.totalSpendUSD == cachedSnapshot.totalSpendUSD)
        #expect(updatedSnapshot.referralStats == cachedSnapshot.referralStats)
        #expect(invocationLog == ["buyback"])
    }

    @Test func refreshAccountScopeUpdatesOnlyAccountSection() async throws {
        let session = makeUserSession(
            handle: "account-scope",
            email: "account-scope@example.com",
            loginIdentifier: "account-scope@example.com",
            password: "secret-account",
            createdAt: Date(timeIntervalSince1970: 800),
            cookies: [makeSessionCookie(name: "Rsi-Token", value: "test-session")]
        )
        let cachedSnapshot = PreviewHangarRepository.sampleSnapshot
        let refreshedSnapshot = cachedSnapshot.updatingAccount(
            accountHandle: "account-scope",
            avatarURL: URL(string: "https://example.com/avatar.png"),
            primaryOrganization: nil,
            didRefreshPrimaryOrganization: true,
            storeCreditUSD: 999,
            totalSpendUSD: 1234,
            referralStats: ReferralStats(
                currentLadderCount: 51,
                legacyLadderCount: 12,
                hasLegacyLadder: true
            ),
            lastSyncedAt: Date(timeIntervalSince1970: 801)
        )
        let repository = FakeHangarRepository(accountSnapshot: refreshedSnapshot)

        let appModel = await MainActor.run {
            AppModel(
                environment: makeTestAppEnvironment(
                    sessionStore: FakeSessionStore(
                        storedSnapshot: StoredSessionsSnapshot(activeSession: session, savedSessions: [session])
                    ),
                    snapshotStore: FakeSnapshotStore(snapshot: cachedSnapshot),
                    hangarRepository: repository
                )
            )
        }

        await appModel.bootstrap()
        await appModel.refresh(scope: AppModel.RefreshScope.account)

        let updatedSnapshot = try #require(await MainActor.run { appModel.snapshot })
        let invocationLog = await repository.invocationLog()

        #expect(updatedSnapshot.avatarURL == refreshedSnapshot.avatarURL)
        #expect(updatedSnapshot.storeCreditUSD == refreshedSnapshot.storeCreditUSD)
        #expect(updatedSnapshot.totalSpendUSD == refreshedSnapshot.totalSpendUSD)
        #expect(updatedSnapshot.referralStats == refreshedSnapshot.referralStats)
        #expect(updatedSnapshot.packages == cachedSnapshot.packages)
        #expect(updatedSnapshot.fleet == cachedSnapshot.fleet)
        #expect(updatedSnapshot.buyback == cachedSnapshot.buyback)
        #expect(invocationLog == ["account"])
    }

    @Test func sessionExpiryKeepsCachedSnapshotVisibleAndPromptsForReauthentication() async throws {
        let session = makeUserSession(
            handle: "expired-session",
            email: "expired-session@example.com",
            loginIdentifier: "expired-session@example.com",
            password: "secret-expired",
            createdAt: Date(timeIntervalSince1970: 900),
            cookies: [makeSessionCookie(name: "Rsi-Token", value: "expired-cookie")]
        )
        let cachedSnapshot = PreviewHangarRepository.sampleSnapshot
        let sessionStore = FakeSessionStore(
            storedSnapshot: StoredSessionsSnapshot(activeSession: session, savedSessions: [session])
        )
        let repository = FakeHangarRepository(error: LiveHangarRepositoryError.sessionExpired)

        let appModel = await MainActor.run {
            AppModel(
                environment: makeTestAppEnvironment(
                    sessionStore: sessionStore,
                    snapshotStore: FakeSnapshotStore(snapshot: cachedSnapshot),
                    hangarRepository: repository
                )
            )
        }

        await appModel.bootstrap()
        await appModel.refresh()

        let restoredSnapshot = try #require(await MainActor.run { appModel.snapshot })
        let prompt = try #require(await MainActor.run { appModel.reauthenticationPrompt })
        let activeCookies = await MainActor.run { appModel.session?.cookies.count }
        let savedCookies = await MainActor.run { appModel.savedSessions.first?.cookies.count }
        let refreshErrorMessage = await MainActor.run { appModel.lastRefreshErrorMessage }

        #expect(restoredSnapshot == cachedSnapshot)
        #expect(prompt.message.contains("Sign in again"))
        #expect(activeCookies == 0)
        #expect(savedCookies == 0)
        #expect(refreshErrorMessage == nil)
    }

    @Test func beginReauthenticationRoutesToLoginWithSavedCredentialsPrefilled() async throws {
        let session = makeUserSession(
            handle: "reauth-session",
            email: "reauth-session@example.com",
            loginIdentifier: "reauth-session@example.com",
            password: "secret-reauth",
            createdAt: Date(timeIntervalSince1970: 950),
            cookies: [makeSessionCookie(name: "Rsi-Token", value: "expired-cookie")]
        )
        let cachedSnapshot = PreviewHangarRepository.sampleSnapshot

        let appModel = await MainActor.run {
            AppModel(
                environment: makeTestAppEnvironment(
                    sessionStore: FakeSessionStore(
                        storedSnapshot: StoredSessionsSnapshot(activeSession: session, savedSessions: [session])
                    ),
                    snapshotStore: FakeSnapshotStore(snapshot: cachedSnapshot),
                    hangarRepository: FakeHangarRepository(error: LiveHangarRepositoryError.sessionExpired)
                )
            )
        }

        await appModel.bootstrap()
        await appModel.refresh()
        await appModel.beginReauthentication()

        let currentSession = await MainActor.run { appModel.session }
        let prompt = await MainActor.run { appModel.reauthenticationPrompt }
        let draft = try #require(await MainActor.run { appModel.consumePendingAuthenticationDraft() })

        #expect(currentSession == nil)
        #expect(prompt == nil)
        #expect(draft.loginIdentifier == "reauth-session@example.com")
        #expect(draft.password == "secret-reauth")
        #expect(draft.notice?.contains("Sign in again") == true)
    }
}

private func makeCCUTestCatalog(
    additionalShips: [RSIShipCatalog.Ship] = [],
    storeUpgradeOffers: [RSIShipCatalog.StoreUpgradeOffer] = []
) -> RSIShipCatalog {
    RSIShipCatalog(
        ships: [
            makeCCUTestCatalogShip(id: 1, name: "Aurora MR", manufacturer: "RSI", msrpUSD: 30, storeAvailable: true),
            makeCCUTestCatalogShip(id: 2, name: "300i", manufacturer: "Origin", msrpUSD: 60, storeAvailable: true),
            makeCCUTestCatalogShip(id: 3, name: "Cutlass Black", manufacturer: "Drake", msrpUSD: 110, storeAvailable: true),
            makeCCUTestCatalogShip(id: 4, name: "Zeus Mk II MR", manufacturer: "RSI", msrpUSD: 190, storeAvailable: false)
        ] + additionalShips,
        storeUpgradeOffers: storeUpgradeOffers
    )
}

private func makeCCUTestCatalogShip(
    id: Int,
    name: String,
    manufacturer: String,
    msrpUSD: Decimal,
    storeAvailable: Bool
) -> RSIShipCatalog.Ship {
    RSIShipCatalog.Ship(
        id: id,
        name: name,
        manufacturer: manufacturer,
        msrpUSD: msrpUSD,
        storeAvailability: storeAvailable ? "Available" : "Unavailable",
        storeAvailable: storeAvailable,
        imageURL: nil
    )
}

private func makeCCUTestSnapshot(
    storeCreditUSD: Decimal = 0,
    fleet: [FleetShip] = [],
    packages: [HangarPackage],
    buyback: [BuybackPledge]
) -> HangarSnapshot {
    HangarSnapshot(
        accountHandle: "ccu-test",
        lastSyncedAt: Date(timeIntervalSince1970: 1_000),
        storeCreditUSD: storeCreditUSD,
        packages: packages,
        fleet: fleet,
        buyback: buyback
    )
}

private func makeCCUTestFleetShip(id: Int, name: String, meltValueUSD: Decimal) -> FleetShip {
    FleetShip(
        id: id,
        displayName: name,
        manufacturer: "Origin",
        role: "Touring",
        insurance: "6 Months",
        sourcePackageID: id,
        sourcePackageName: name,
        meltValueUSD: meltValueUSD,
        canGift: true,
        canReclaim: true
    )
}

private func makeCCUTestUpgradePackage(
    id: Int,
    title: String,
    source: String,
    target: String,
    currentValueUSD: Decimal,
    meltValueUSD: Decimal
) -> HangarPackage {
    HangarPackage(
        id: id,
        title: title,
        status: "Attributed",
        insurance: "",
        acquiredAt: Date(timeIntervalSince1970: 1_100 + TimeInterval(id)),
        originalValueUSD: meltValueUSD,
        currentValueUSD: currentValueUSD,
        canGift: true,
        canReclaim: true,
        canUpgrade: false,
        contents: [
            PackageItem(
                id: "\(id)-upgrade",
                title: title,
                detail: "Ship Upgrade",
                category: .upgrade,
                imageURL: nil,
                upgradePricing: PackageItem.UpgradePricing(
                    sourceShipName: source,
                    sourceShipMSRPUSD: nil,
                    sourceShipImageURL: nil,
                    targetShipName: target,
                    targetShipMSRPUSD: nil,
                    targetShipImageURL: nil,
                    actualValueUSD: currentValueUSD,
                    meltValueUSD: meltValueUSD
                )
            )
        ]
    )
}

private func makeUserSession(
    handle: String,
    email: String,
    loginIdentifier: String,
    password: String,
    createdAt: Date,
    avatarURL: URL? = nil,
    cookies: [SessionCookie] = [],
    accessLevel: UserSession.AccessLevel = .full
) -> UserSession {
    UserSession(
        handle: handle,
        displayName: handle,
        email: email,
        authMode: .rsiNativeLogin,
        accessLevel: accessLevel,
        notes: "",
        avatarURL: avatarURL,
        credentials: accessLevel.isReadOnly
            ? nil
            : AccountCredentials(loginIdentifier: loginIdentifier, password: password),
        cookies: cookies,
        createdAt: createdAt
    )
}

private func makeHangarActionPackage(
    id: Int,
    title: String,
    canGift: Bool,
    canReclaim: Bool,
    originalValueUSD: Decimal
) -> HangarPackage {
    HangarPackage(
        id: id,
        title: title,
        status: "Attributed",
        insurance: "LTI",
        acquiredAt: Date(timeIntervalSince1970: 1_700 + TimeInterval(id)),
        originalValueUSD: originalValueUSD,
        currentValueUSD: originalValueUSD,
        canGift: canGift,
        canReclaim: canReclaim,
        canUpgrade: true,
        contents: [
            PackageItem(
                id: "\(id)-ship",
                title: title,
                detail: "Ship",
                category: .ship,
                imageURL: nil,
                upgradePricing: nil
            )
        ]
    )
}

private func makeSessionCookie(name: String, value: String) -> SessionCookie {
    SessionCookie(
        name: name,
        value: value,
        domain: ".robertsspaceindustries.com",
        path: "/",
        expiresAt: Date(timeIntervalSince1970: 1_900_000_000),
        isSecure: true,
        isHTTPOnly: true,
        version: 0
    )
}

private func makeHostedShipDetailPayload(description: String, technicalValue: String) -> Data {
    Data(
        """
        {
          "generatedAt": "2026-04-23T19:43:33.708Z",
          "sourcePageUrl": "https://starcitizen.tools/List_of_pledge_vehicles",
          "shipCount": 1,
          "ships": [
            {
              "name": "100i",
              "pageUrl": "https://starcitizen.tools/100i",
              "manufacturer": "Origin Jumpworks",
              "career": "Multi-role",
              "role": "Starter / Touring",
              "size": "Small",
              "inGameStatus": "Flight ready",
              "pledgeAvailability": "Always available",
              "minCrew": 1,
              "maxCrew": 1,
              "description": \(jsonStringLiteral(description)),
              "technicalSpecs": [
                { "label": "Length", "value": "19 m" }
              ],
              "technicalSections": [
                {
                  "title": "Turret",
                  "items": [
                    { "label": "CF-337 Panther Repeater", "value": \(jsonStringLiteral(technicalValue)) }
                  ]
                }
              ],
              "unavailableReason": null
            }
          ]
        }
        """.utf8
    )
}

private func makeTranslationCachePersistenceSnapshot(
    epoch: Int = 0,
    revision: Int
) -> OnDeviceTranslationCachePersistenceSnapshot {
    let key = CacheKey(
        source: "Source \(revision)",
        targetLocale: "zh-Hans",
        dictionaryVersion: 1
    )
    return OnDeviceTranslationCachePersistenceSnapshot(
        epoch: epoch,
        revision: revision,
        cacheVersion: 1,
        preprocessedLocales: ["zh-Hans"],
        preprocessedTranslationKeys: [key],
        cachedTranslations: [key: "Translation \(revision)"]
    )
}

private actor TranslationCacheWriteRecorder {
    private let delayNanoseconds: UInt64
    private var revisions: [Int] = []

    init(delayNanoseconds: UInt64) {
        self.delayNanoseconds = delayNanoseconds
    }

    func record(_ snapshot: OnDeviceTranslationCachePersistenceSnapshot) async {
        revisions.append(snapshot.revision)
        try? await Task.sleep(nanoseconds: delayNanoseconds)
    }

    func writtenRevisions() -> [Int] {
        revisions
    }
}

private actor TranslationCacheCoalescingRecorder {
    private var revisions: [Int] = []
    private var didStartFirstWrite = false
    private var didReleaseFirstWrite = false
    private var startWaiters: [CheckedContinuation<Void, Never>] = []
    private var releaseWaiter: CheckedContinuation<Void, Never>?

    func record(_ snapshot: OnDeviceTranslationCachePersistenceSnapshot) async {
        revisions.append(snapshot.revision)
        guard revisions.count == 1 else { return }

        didStartFirstWrite = true
        let waiters = startWaiters
        startWaiters.removeAll()
        for waiter in waiters {
            waiter.resume()
        }

        guard !didReleaseFirstWrite else { return }
        await withCheckedContinuation { continuation in
            releaseWaiter = continuation
        }
    }

    func waitUntilFirstWriteStarts() async {
        guard !didStartFirstWrite else { return }
        await withCheckedContinuation { continuation in
            startWaiters.append(continuation)
        }
    }

    func releaseFirstWrite() {
        didReleaseFirstWrite = true
        releaseWaiter?.resume()
        releaseWaiter = nil
    }

    func writtenRevisions() -> [Int] {
        revisions
    }
}

private func makeHangarItemTranslationPayload(version: Int = 1) -> Data {
    let payload = #"""
        {
          "locale": "zh-Hans",
          "version": 1,
          "generatedAt": "2026-06-10T00:00:00.000Z",
          "count": 3,
          "sourceCount": 3,
          "entries": [
            {
              "source": "F8C Lightning",
              "translation": "F8C 闪电",
              "kind": "ship",
              "aliases": ["Anvil F8C Lightning"]
            },
            {
              "source": "Package - Praetorian Pack",
              "translation": "组合包 - 执政官包",
              "kind": "package",
              "aliases": []
            },
            {
              "source": "Standalone Ships",
              "translation": "独立舰船",
              "kind": "keyword",
              "aliases": ["Standalone Ship"]
            }
          ]
        }
        """#
    return Data(
        payload.replacingOccurrences(
            of: #""version": 1"#,
            with: #""version": \#(version)"#
        ).utf8
    )
}

private func jsonStringLiteral(_ value: String) -> String {
    let data = try? JSONSerialization.data(withJSONObject: [value])
    let arrayLiteral = data.flatMap { String(data: $0, encoding: .utf8) } ?? "[\"\"]"
    return String(arrayLiteral.dropFirst().dropLast())
}

private struct CloudTranslationRequestObservation: Equatable, Sendable {
    let itemCount: Int
    let dictionaryVersion: Int?
    let contentType: String?
    let allowsConstrainedNetworkAccess: Bool
    let allowsExpensiveNetworkAccess: Bool
}

private final class CloudTranslationRequestObservationBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storedValues: [CloudTranslationRequestObservation] = []

    var values: [CloudTranslationRequestObservation] {
        lock.withLock { storedValues }
    }

    func append(_ value: CloudTranslationRequestObservation) {
        lock.withLock {
            storedValues.append(value)
        }
    }
}

private final class CloudTranslationUploadProgressBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storedValues: [RemoteHangarItemTranslationUploadProgress] = []

    var values: [RemoteHangarItemTranslationUploadProgress] {
        lock.withLock { storedValues }
    }

    func append(_ value: RemoteHangarItemTranslationUploadProgress) {
        lock.withLock {
            storedValues.append(value)
        }
    }
}
