import Foundation
import Testing

@testable import StockHODL

/// The client half of the telemetry rules (src/lib/telemetry/batch.ts is the
/// server half): names, property sanitising, case names and error kinds.
@Suite("Telemetry")
struct TelemetryTests {
    @Test("off under XCTest, so tests never post")
    func offInTests() { #expect(Telemetry.isEnabled == false) }

    @Test("names must be snake_case object_verb")
    func names() {
        #expect(Telemetry.isValidName("transaction_created"))
        #expect(Telemetry.isValidName("screen_viewed"))
        #expect(!Telemetry.isValidName("created"))
        #expect(!Telemetry.isValidName("Transaction_created"))
        #expect(!Telemetry.isValidName("$pageview"))
        #expect(!Telemetry.isValidName(String(repeating: "a", count: 70) + "_x"))
    }

    @Test("long strings and bad keys are dropped, at most 20 kept")
    func sanitize() {
        let out = Telemetry.sanitize([
            "screen": "holdings",
            "count": 3,
            "ok": true,
            "long": .string(String(repeating: "x", count: 65)),
            "Bad Key": "x",
            "$set": "x",
        ])
        #expect(out == ["screen": "holdings", "count": 3, "ok": true])

        var many: [String: TelemetryValue] = [:]
        for index in 0..<30 { many["k\(index)"] = .int(index) }
        #expect(Telemetry.sanitize(many).count == Telemetry.maxProperties)
    }

    @Test("a route sends its case name, never what it carries")
    func caseNames() {
        #expect(Telemetry.caseName(Route.instrument("AAPL")) == "instrument")
        #expect(Telemetry.caseName(Route.dayReport(day: "2026-12-12", kind: .close)) == "day_report")
        #expect(Telemetry.caseName(Route.transactions) == "transactions")
        #expect(Telemetry.caseName(HoldingsSort.valueDesc) == "value_desc")
    }

    @Test("errors become a coarse kind, never a message")
    func errorKinds() {
        #expect(Telemetry.errorKind(APIError.http(status: 401, message: "secret")) == "unauthorized")
        #expect(Telemetry.errorKind(APIError.http(status: 409, message: nil)) == "rejected")
        #expect(Telemetry.errorKind(APIError.http(status: 503, message: nil)) == "server")
        #expect(Telemetry.errorKind(APIError.transport(URLError(.notConnectedToInternet))) == "network")
        #expect(Telemetry.errorKind(nil) == "unknown")
    }

    @Test("super properties name the platform and build")
    func superProperties() {
        #expect(Telemetry.superProperties["platform"] == "ios" || Telemetry.superProperties["platform"] == "macos")
        #expect(Telemetry.superProperties["build"] == "debug")
        #expect(Telemetry.superProperties["app_version"] != nil)
    }
}
