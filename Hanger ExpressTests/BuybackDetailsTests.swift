import Foundation
import Testing
@testable import Hanger_Express

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct BuybackDetailsTests {
    let resources = TestResources()

    @Test func catalogEstimateRecognizesStandardEditionAndRejectsUnknownVariants() throws {
        let catalog = RSIShipCatalog(ships: [
            .init(id: 10, name: "Starlancer TAC", msrpUSD: 330, imageURL: nil),
            .init(id: 20, name: "Galaxy", msrpUSD: 400, imageURL: nil)
        ])
        let standard = try #require(UpgradeTitleParser.parse("Upgrade - Starlancer TAC to Galaxy Standard Edition"))
        #expect(catalog.buybackUpgradeEstimateUSD(for: standard) == 70)
        let unknownEdition = ShipUpgradePath(sourceShipName: "Starlancer TAC", targetShipName: "Galaxy Special Edition")
        #expect(catalog.buybackUpgradeEstimateUSD(for: unknownEdition) == nil)
        let reversed = ShipUpgradePath(sourceShipName: "Galaxy", targetShipName: "Starlancer TAC")
        #expect(catalog.buybackUpgradeEstimateUSD(for: reversed) == nil)
    }

    @Test func fetchesOnlyTheSelectedPledgeAndReadsItsCurrentPriceAndContents() async throws {
        let html = """
        <h2 class="buy-back-title">Test Fleet Pack</h2>
        <div class="price"><strong class="final-price" data-value="41050" data-currency="EUR">€410.50 EUR</strong></div>
        <ul><li>Unrelated store notice</li></ul>
        <div class="package-listing ship">
          <ul><li><div class="info">Ship: <span>Gladius</span></div><div class="info">Focus: <span>Fighter</span></div></li>
              <li><div class="info">Ship: <span>Hornet</span></div></li></ul>
        </div>
        <div class="package-listing item">
          <ul><li>Lifetime Insurance</li><li>Paint &amp; Decal</li><li>Paint &amp; Decal</li></ul>
        </div>
        """
        let session = resources.session { request in
            #expect(request.httpMethod == "GET")
            #expect(request.url?.absoluteString == "https://robertsspaceindustries.com/pledge/buyback/42")
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(html.utf8))
        }
        let details = try await RSIAccountHTTPPageClient(cookies: [], session: session).fetchBuybackDetails(pledgeID: 42)
        #expect(details.price?.amount == Decimal(string: "410.50"))
        #expect(details.price?.currencyCode == "EUR")
        #expect(details.ships == ["Gladius", "Hornet"])
        #expect(details.items == ["Lifetime Insurance", "Paint & Decal", "Paint & Decal"])
    }

    @Test func missingPriceDoesNotBecomeZeroOrHideKnownContents() throws {
        let details = try RSIAccountHTMLParser.parseBuybackDetails(html: """
        <h2 class="buy-back-title">Test Upgrade</h2>
        <div class="price"><strong class="final-price" data-value="" data-currency="USD">See checkout</strong></div>
        <div class="package-listing item"><ul><li>Ship Upgrade</li></ul></div>
        """)
        #expect(details.price == nil)
        #expect(details.items == ["Ship Upgrade"])
        #expect(throws: LiveHangarRepositoryError.sessionExpired) {
            try RSIAccountHTMLParser.parseBuybackDetails(html: "<title>Access Denied</title>")
        }
    }
}
