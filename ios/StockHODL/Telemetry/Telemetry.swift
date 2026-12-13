import Foundation

/// One property value an event may carry: a short string, an integer or a
/// boolean — enums, counts, durations in ms and flags, nothing else
/// (analytics/events.md). No floating-point case: there is nothing a usage
/// event needs one for, and convention 1 keeps `Double` away from this client.
enum TelemetryValue: Sendable, Equatable, Encodable,
    ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByBooleanLiteral
{
    case string(String)
    case int(Int)
    case bool(Bool)

    init(stringLiteral value: String) { self = .string(value) }
    init(integerLiteral value: Int) { self = .int(value) }
    init(booleanLiteral value: Bool) { self = .bool(value) }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case let .string(value): try container.encode(value)
        case let .int(value): try container.encode(value)
        case let .bool(value): try container.encode(value)
        }
    }
}

/// Anonymous product telemetry — the one wrapper every event goes through.
///
/// Named `Telemetry` because `Analytics` is the portfolio-returns screen. The
/// catalogue of events is `analytics/events.md`; a `track` call whose name is
/// not in it fails `analytics_check.py`.
///
/// The phone never talks to PostHog: events are queued in memory and posted
/// to this app's own server (`POST /api/mobile/v1/events`), which validates
/// them again, replaces the account with an anonymous id and forwards them
/// (`src/lib/telemetry`). With no PostHog key on the server they are dropped
/// there.
///
/// Never send a ticker, an amount, a price, a quantity, a name, an email, a
/// portfolio name, a note, search text or a URL. `sanitize` drops anything
/// that is not a short string, an integer or a boolean, but it cannot tell a
/// ticker from an enum — that discipline is the call site's.
///
/// Off in tests, when `telemetry.optOut` is set in UserDefaults, and while
/// signed out (events wait in memory, capped, and go once a session exists;
/// sign-out clears them). Never throws; a failed post is dropped.
enum Telemetry {
    /// UserDefaults key; `true` turns telemetry off entirely.
    static let optOutKey = "telemetry.optOut"

    static let maxEventsPerPost = 50
    static let flushThreshold = 20
    static let flushInterval: Duration = .seconds(30)
    /// The most events held while nothing can be posted (signed out, offline).
    static let maxQueued = 200
    static let maxString = 64
    static let maxProperties = 20

    /// Record one event. Callable from anywhere; the queue lives on the main
    /// actor; off the main thread this hops there and returns at once.
    nonisolated static func track(_ event: String, _ props: [String: TelemetryValue] = [:]) {
        guard isEnabled, isValidName(event) else { return }
        let at = Date()
        let properties = sanitize(props)
        // On the main thread already (every view and store): enqueue now, so
        // a `flush()` on the next line sees the event.
        if Thread.isMainThread {
            MainActor.assumeIsolated { TelemetryQueue.shared.enqueue(event: event, properties: properties, at: at) }
        } else {
            Task { @MainActor in TelemetryQueue.shared.enqueue(event: event, properties: properties, at: at) }
        }
    }

    /// Give the queue a way to authenticate. Called once a session exists.
    @MainActor
    static func attach(config: AppConfig = .current, token: @escaping @MainActor () -> String?) {
        TelemetryQueue.shared.attach(config: config, token: token)
    }

    /// Post what is queued now (the app is leaving the foreground, or the
    /// user is signing out and the session is about to stop working).
    @MainActor
    static func flush() async {
        await TelemetryQueue.shared.flush()
    }

    /// Forget the session and every queued event.
    @MainActor
    static func detach() {
        TelemetryQueue.shared.detach()
    }

    // MARK: - Rules shared with the server (src/lib/telemetry/batch.ts)

    nonisolated static var isEnabled: Bool {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return false }
        return !UserDefaults.standard.bool(forKey: optOutKey)
    }

    nonisolated static func isValidName(_ event: String) -> Bool {
        event.count <= maxString
            && event.range(of: #"^[a-z][a-z0-9]*(_[a-z0-9]+)+$"#, options: .regularExpression) != nil
    }

    nonisolated static func isValidKey(_ key: String) -> Bool {
        key.range(of: #"^[a-z][a-z0-9_]{0,39}$"#, options: .regularExpression) != nil
    }

    /// Drop over-long strings and malformed keys; keep at most `maxProperties`.
    nonisolated static func sanitize(_ props: [String: TelemetryValue]) -> [String: TelemetryValue] {
        var out: [String: TelemetryValue] = [:]
        for key in props.keys.sorted() where out.count < maxProperties {
            guard isValidKey(key), let value = props[key] else { continue }
            if case let .string(text) = value, text.count > maxString { continue }
            out[key] = value
        }
        return out
    }

    /// Sent on every event: which build said it.
    nonisolated static let superProperties: [String: TelemetryValue] = {
        var props: [String: TelemetryValue] = [:]
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        props["app_version"] = .string(String((version ?? "unknown").prefix(maxString)))
        #if os(macOS)
            props["platform"] = "macos"
        #else
            props["platform"] = "ios"
        #endif
        #if DEBUG
            props["build"] = "debug"
        #else
            props["build"] = "release"
        #endif
        return props
    }()

    /// Snake-case name of an enum case, without its associated values — a
    /// `Route.instrument("AAPL")` becomes `instrument`, never the ticker.
    nonisolated static func caseName(_ value: some Any) -> String {
        let described = String(describing: value)
        let bare = described.split(separator: "(", maxSplits: 1).first.map(String.init) ?? described
        var out = ""
        for character in bare {
            if character.isUppercase {
                if !out.isEmpty { out.append("_") }
                out.append(contentsOf: character.lowercased())
            } else if character.isLetter || character.isNumber {
                out.append(character)
            }
        }
        return String(out.prefix(maxString))
    }

    /// A coarse, enum-valued kind for an error — never its message.
    nonisolated static func errorKind(_ error: Error?) -> String {
        guard let error else { return "unknown" }
        switch error {
        case let APIError.http(status, _):
            switch status {
            case 401: return "unauthorized"
            case 400..<500: return "rejected"
            default: return "server"
            }
        case APIError.transport: return "network"
        case APIError.decoding: return "decoding"
        case APIError.missingSessionToken: return "no_session_token"
        case is CancellationError: return "cancelled"
        case is URLError: return "network"
        default: return "other"
        }
    }
}

/// The in-memory queue behind `Telemetry`. Main-actor state; the post itself
/// runs off it through `APIClient`.
@MainActor
final class TelemetryQueue {
    static let shared = TelemetryQueue()

    private struct Event: Encodable {
        let event: String
        let properties: [String: TelemetryValue]
        let timestamp: String
    }

    private struct Body: Encodable {
        let events: [Event]
    }

    private var queue: [Event] = []
    private var config: AppConfig?
    private var token: (@MainActor () -> String?)?
    private var timer: Task<Void, Never>?
    private var isFlushing = false
    /// Last send per throttled event + screen: a poll that fails every few
    /// seconds offline would otherwise fill the queue with one fact.
    private var lastThrottled: [String: Date] = [:]
    private static let throttledEvents: Set<String> = ["data_refresh_failed"]
    private static let throttleWindow: TimeInterval = 300

    private static let formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    func enqueue(event: String, properties: [String: TelemetryValue], at date: Date) {
        if Self.throttledEvents.contains(event) {
            let key = "\(event)|\(properties["screen"].map { "\($0)" } ?? "")"
            if let last = lastThrottled[key], date.timeIntervalSince(last) < Self.throttleWindow { return }
            lastThrottled[key] = date
        }
        let merged = properties.merging(Telemetry.superProperties) { _, build in build }
        queue.append(Event(event: event, properties: merged, timestamp: Self.formatter.string(from: date)))
        if queue.count > Telemetry.maxQueued { queue.removeFirst(queue.count - Telemetry.maxQueued) }
        startTimer()
        if queue.count >= Telemetry.flushThreshold { Task { await flush() } }
    }

    func attach(config: AppConfig, token: @escaping @MainActor () -> String?) {
        self.config = config
        self.token = token
        startTimer()
    }

    func detach() {
        queue.removeAll()
        token = nil
        timer?.cancel()
        timer = nil
    }

    func flush() async {
        guard !isFlushing, !queue.isEmpty, Telemetry.isEnabled,
              let config, let bearer = token?(), !bearer.isEmpty
        else { return }
        isFlushing = true
        defer { isFlushing = false }

        let batch = Array(queue.prefix(Telemetry.maxEventsPerPost))
        queue.removeFirst(batch.count)
        guard let body = try? JSONEncoder().encode(Body(events: batch)) else { return }

        let request = APIRequest(method: "POST", path: "/api/mobile/v1/events", body: body, bearerToken: bearer)
        // Dropped on any failure: a usage event is not worth a retry queue.
        _ = try? await APIClient(config: config).send(request)
    }

    private func startTimer() {
        guard timer == nil, token != nil else { return }
        timer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Telemetry.flushInterval)
                guard !Task.isCancelled else { return }
                await self?.flush()
            }
        }
    }
}
