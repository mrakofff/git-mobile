import Foundation
import Testing
@testable import GitMobile

@Suite("Pro configuration")
struct ProConfigurationTests {
    private let plist: [String: Any] = [
        "ProMonthlyProductID": "m",
        "ProYearlyProductID": "y",
        "FreeAccountLimitPerProvider": 2,
        "ProOverrideForPersonalBuild": true,
    ]

    @Test("Parses all keys from the plist")
    func parses() throws {
        let configuration = try #require(
            ProConfiguration(plist: plist)
        )
        #expect(configuration.monthlyProductID == "m")
        #expect(configuration.yearlyProductID == "y")
        #expect(configuration.freeAccountLimitPerProvider == 2)
        #expect(configuration.proOverrideForPersonalBuild)
    }

    @Test("A missing key rejects the plist")
    func missingKey() {
        var broken = plist
        broken["ProOverrideForPersonalBuild"] = nil
        #expect(ProConfiguration(plist: broken) == nil)
    }

    @Test("The bundled Pro.plist loads with the override on")
    func bundledPlist() {
        let configuration = ProConfiguration.load(arguments: [])
        #expect(configuration.monthlyProductID == "pro.monthly")
        #expect(configuration.yearlyProductID == "pro.yearly")
        #expect(configuration.freeAccountLimitPerProvider == 1)
        #expect(configuration.proOverrideForPersonalBuild)
    }

    @Test("The launch argument switches the override off")
    func overrideOffArgument() {
        let configuration = ProConfiguration.load(
            arguments: [ProConfiguration.overrideOffLaunchArgument]
        )
        #expect(!configuration.proOverrideForPersonalBuild)
    }

    @Test("A missing plist never grants Pro")
    func missingPlistIsStrict() throws {
        let directory = URL.temporaryDirectory.appending(
            path: "ProConfigurationTests-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        let bundle = try #require(Bundle(path: directory.path))
        let configuration = ProConfiguration.load(
            bundle: bundle,
            arguments: []
        )
        #expect(!configuration.proOverrideForPersonalBuild)
    }
}
