import Foundation
import Testing
@testable import Hanger_Express

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LocalizationPresentationTests {
    private func chineseBundle() throws -> Bundle {
        let path = try #require(Bundle.main.path(forResource: "zh-Hans", ofType: "lproj"))
        return try #require(Bundle(path: path))
    }

    @Test func irreversibleActionWarningsAndDynamicFormatsHaveBundledChinese() throws {
        let bundle = try chineseBundle()
        let keys = [
            "Confirm Gift", "Confirm Melt", "Selected Pledges", "Copies Owned", "Giftable Pledge Warning",
            "This action cannot be undone. Once RSI confirms the melt, the selected item(s) are permanently converted into store credit.",
            "This package contains Squadron 42. If you melt it, RSI does not allow this entitlement to be bought back later.",
            "One or more selected pledges can still be gifted. Melting them permanently gives up the option to send those pledges to another account.",
            "Every Time I Open the App", "Auto Inventory Refresh Interval", "Automatic", "RSI Sign In",
            "Incorrect RSI email/Login ID or password. Check your credentials and try again.",
            "That verification code was not accepted. Use the newest RSI code and try again."
        ]
        for key in keys {
            let value = bundle.localizedString(forKey: key, value: nil, table: nil)
            #expect(value != key, "Missing Chinese: \(key)")
            #expect(value.range(of: "\\p{Han}", options: .regularExpression) != nil)
        }
        let format = bundle.localizedString(forKey: "Gift %lld Items", value: nil, table: nil)
        #expect(String(format: format, Int64(12)) == "赠送 12 个物品")
        let log = bundle.localizedString(forKey: "Created by %@", value: nil, table: nil)
        #expect(String(format: log, "PublicPilot") == "由PublicPilot创建")
        #expect(bundle.localizedString(forKey: "I understand", value: nil, table: nil) == "我已知晓")
        #expect(bundle.localizedString(forKey: "Type \"I understand\"", value: nil, table: nil).contains("我已知晓"))
        let removal = bundle.localizedString(forKey: "RSI did not remove %@ within %lld seconds.", value: nil, table: nil)
        #expect(String(format: removal, "PublicPilot", Int64(7)) == "RSI 未在 7 秒内移除 PublicPilot。")
    }

    @Test func catalogTerminologyTranslatesWithoutChangingNamesNumbersOrAbbreviations() throws {
        let bundle = try chineseBundle()
        func translated(_ value: String) -> String {
            CatalogDisplayText.translated(value) { bundle.localizedString(forKey: $0, value: nil, table: nil) }
        }
        #expect(translated("Flight ready") == "已可飞行")
        #expect(translated("Limited edition (No longer available)") == "限量版 (已停售)")
        #expect(translated("Heavy Fighter / Bomber") == "重型战斗机 / 轰炸机")
        #expect(translated("Length") == "长度")
        #expect(translated("Dimensions") == "外形尺寸")
        #expect(translated("Storage") == "存储")
        #expect(translated("SCM Speed") == "SCM 速度")
        #expect(translated("19 m / 2 SCU / S3") == "19 m / 2 SCU / S3")
        #expect(translated("CF-337 Panther") == "CF-337 Panther")
        #expect(translated("Smallville Capitalist") == "Smallville Capitalist")
        #expect(translated("SMALL") == "小型")
        #expect(translated("- Military · Grade A · 26 units") == "- 军用 · 等级 A · 26 单位")
        #expect(translated("Body 1 700HP Physical -25 %") == "主体 1 700HP 物理 -25 %")
    }

    @Test func checkoutWarningsDoNotBecomeSuccessfulStatusMessages() throws {
        let bundle = try chineseBundle()
        let cases: [(String, String)] = [
            ("Cart total $120 exceeds expected $60. Stopping checkout automation so duplicate cart items are not purchased.",
             "Checkout paused because the cart total is higher than expected. Review the cart before paying."),
            ("GraphQL store credit update failed: fixture error. Continuing with page controls.",
             "RSI has not confirmed this checkout step. Checking the page controls."),
            ("Checkout automation injection failed: fixture", "Unable to start checkout assistance. You can continue on the RSI page."),
            ("RSI checkout confirmation page reached.", "The RSI confirmation page is ready. Review the order before paying."),
            ("An unknown future diagnostic", "Checkout assistance status updated. Copy the logs for technical details.")
        ]
        for (raw, expected) in cases {
            let key = CheckoutAutomationPresentation.statusKey(for: raw)
            #expect(key == expected)
            #expect(bundle.localizedString(forKey: key, value: nil, table: nil) != key)
        }
    }

    @Test func systemPermissionExplanationsAreBundledInChinese() throws {
        let bundle = try chineseBundle()
        for key in ["NSFaceIDUsageDescription", "NSCalendarsWriteOnlyAccessUsageDescription", "NSPhotoLibraryAddUsageDescription"] {
            let value = bundle.localizedString(forKey: key, value: nil, table: "InfoPlist")
            #expect(value != key)
            #expect(value.contains("机库通"))
        }
    }
}
