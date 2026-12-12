import XCTest

@testable import Egasu

@MainActor
final class ClaudeResetCreditTests: XCTestCase {
    private let now = EgasuISO8601.date(from: "2026-11-11T00:00:00Z")!
    private let baseURL = "https://api.anthropic.com/api/oauth/usage"
    private let label = "Rate Limit Resets"

    func testUsageRetriesWithoutTheOptionOnlyWhenRejected() async throws {
        let config = try config()
        for status in [200, 400, 401, 403, 404, 429, 503] {
            let http = RoutingHTTPClient { request in
                HTTPResponse(statusCode: request.url.query == nil ? 200 : status, headers: [:], body: Data())
            }

            let response = try await ClaudeUsageClient(httpClient: http).fetchUsage(
                accessToken: "fixture",
                config: config
            )

            let fallback = status == 400 || status == 403
            XCTAssertEqual(response.statusCode, fallback ? 200 : status)
            XCTAssertEqual(
                http.requests.map(\.url.absoluteString),
                [baseURL + "?cedar_ember=1"] + (fallback ? [baseURL] : [])
            )
            XCTAssertEqual(http.requests.first?.headers["Cache-Control"], "no-cache, no-store")
            for request in http.requests {
                XCTAssertEqual(request.method, "GET")
                XCTAssertEqual(request.headers["Authorization"], "Bearer fixture")
                XCTAssertEqual(request.headers["User-Agent"], "claude-code/2.1.69")
                XCTAssertFalse(request.allowsRedirects)
            }
        }
    }

    func testMissingScopeIsNotRetriedAsAnInventoryRejection() async throws {
        let http = RoutingHTTPClient { _ in
            HTTPResponse(statusCode: 403, headers: [:], body: Data(#"{"error":"missing user:profile"}"#.utf8))
        }
        let result = try await ClaudeUsageClient(httpClient: http).fetchUsage(accessToken: "fixture", config: config())
        XCTAssertEqual(result.statusCode, 403)
        XCTAssertEqual(http.requests.count, 1)
    }

    func testNonProductionUsageDoesNotSendOrRetryTheOption() async throws {
        for base in ["https://custom.example/prefix", "https://api-staging.anthropic.com", "http://localhost:8000"] {
            let config = try config(["CLAUDE_CODE_CUSTOM_OAUTH_URL": base])
            let http = FakeHTTPClient(response: .init(statusCode: 403, headers: [:], body: Data()))

            _ = try await ClaudeUsageClient(httpClient: http).fetchUsage(accessToken: "fixture", config: config)

            XCTAssertEqual(http.requests.map(\.url.absoluteString), [base + "/api/oauth/usage"])
        }
    }

    func testHeldCreditsRespectKindQuantityAndExpiryButNotImmediateUsability() throws {
        let first = now.addingTimeInterval(60)
        let firstText = EgasuISO8601.string(from: first)
        let grant = item([
            "id": "shared", "ends_at": firstText, "resets_left": 2, "resets_total": 3, "usable_now": false,
        ])
        let result = try map(grants: [
            grant, grant,
            item(["id": "other", "gives_back_weekly": true, "ends_at": firstText]),
            item(["type": "session"]), item(["type": "weekly"]), item(["type": "new", "ends_at": NSNull()]),
        ])
        XCTAssertEqual(
            result.claudeResetCredits,
            [
                .init(kind: .full, expiresAt: first), .init(kind: .full, expiresAt: first),
                .init(kind: .fable, expiresAt: first), .init(kind: .fiveHour, expiresAt: nil),
                .init(kind: .weekly, expiresAt: nil), .init(kind: .other, expiresAt: nil),
            ]
        )
        let saved = try JSONEncoder().encode(result)
        let restored = try JSONDecoder().decode(ClaudeMappedUsage.self, from: saved)
        XCTAssertNil(restored.claudeResetCredits)
        XCTAssertEqual(restored.lines.map(\.label), ["Session"])
    }

    func testConfirmedEmptyIsDistinctFromUnreportedAndUnsupported() throws {
        XCTAssertEqual(try map(grants: []).claudeResetCredits, [])
        let empty = try map(grants: [
            item(["resets_left": 0]), item(["paused": true]),
            item(["starts_at": EgasuISO8601.string(from: now.addingTimeInterval(1))]),
            item(["ends_at": EgasuISO8601.string(from: now)]),
        ])
        XCTAssertEqual(empty.claudeResetCredits, [])
        let started = try map(grants: [item(["starts_at": EgasuISO8601.string(from: now)])])
        XCTAssertEqual(started.claudeResetCredits?.count, 1)
        let unsupported: [Any?] = [
            nil, NSNull(), ["eligible": false, "grants": []], ["eligible": true],
            ["eligible": 1, "grants": []], ["eligible": true, "grants": "invalid"],
        ]
        for value in unsupported {
            let result = try ClaudeUsageMapper.mapUsageResponse(response(value), credentials: .init(), now: now)
            XCTAssertNil(result.claudeResetCredits)
            XCTAssertEqual(result.lines.map(\.label), ["Session"])
        }
    }

    func testInvalidOrOversizedInventoryCannotReplaceQuotaOrConfirmZero() throws {
        let invalid: [[String: Any]] = [
            [:], ["resets_left": 1], ["paused": false],
            item(["resets_left": true]), item(["resets_left": -1]), item(["resets_left": 0.5]),
            item(["resets_total": 0]), item(["resets_total": true]), item(["paused": 0]),
            item(["resets_left": 1e100]), item(["gives_back_weekly": 1]), item(["id": " "]),
            item(["starts_at": "bad"]), item(["ends_at": "bad"]), item(["ends_at": 0]),
            item(["starts_at": "2026-11-12T12:00:00Z", "ends_at": "2026-11-11T12:00:00Z"]),
        ]
        for grant in invalid {
            let result = try map(grants: [item(), grant])
            XCTAssertNil(result.claudeResetCredits, "\(grant)")
            XCTAssertEqual(result.lines.map(\.label), ["Session"])
        }
        let conflict = [item(["id": "a"]), item(["id": "a", "resets_left": 0])]
        XCTAssertNil(try map(grants: conflict).claudeResetCredits)
        let limit = item(["resets_left": 50])
        XCTAssertEqual(try map(grants: [limit]).claudeResetCredits?.count, 50)
        XCTAssertNil(try map(grants: [limit, item()]).claudeResetCredits)
        XCTAssertNil(try map(grants: Array(repeating: item(["paused": true]), count: 201)).claudeResetCredits)
    }

    func testAccountCreditRowIsLiveOnlyAndHiddenAfterCooldownOrExhaustion() async throws {
        let store = isolatedClaudeUsageStore()
        defer { try? FileManager.default.removeItem(at: store.directory) }
        let now = now
        let end = now.addingTimeInterval(120)
        let grants = [item(["ends_at": EgasuISO8601.string(from: end), "resets_left": 2]), item()]
        let http = FakeHTTPClient(response: try response(["eligible": true, "grants": []]))
        let provider = ClaudeProvider(
            provider: ClaudeProvider.makeProvider(id: "claude@fixture"),
            authStore: ClaudeAuthStore(
                environment: FakeEnvironment([:]),
                files: FakeFiles([
                    "/tmp/claude/.claude.json": claudeUsageTestIdentity(),
                    "/tmp/claude/.credentials.json":
                        #"{"claudeAiOauth":{"accessToken":"fixture","expiresAt":4102444800000,"scopes":["user:profile"]}}"#,
                ]),
                keychain: FakeKeychain(),
                scope: .configDir(path: "/tmp/claude", keychainLiteral: "/tmp/claude"),
                now: { now }
            ),
            usageClient: ClaudeUsageClient(httpClient: http),
            usageStateStore: store,
            logUsageScanner: ClaudeLogFixture.scanner(home: nil),
            includeSharedUsage: false,
            now: { now },
            pricing: { TestPricing.bundled }
        )
        let empty = await provider.refresh()
        XCTAssertEqual(empty.claudeResetCredits, [])
        XCTAssertNil(empty.line(label: label))
        http.response = try response(["eligible": true, "grants": grants])
        let live = await provider.refresh()
        XCTAssertEqual(provider.widgetDescriptors.prefix(4).map(\.id).last, "claude@fixture.rateLimitResets")
        XCTAssertEqual(live.claudeResetCredits?.count, 3)
        XCTAssertEqual(
            live.line(label: label),
            .values(
                label: label,
                values: [.init(number: 3, kind: .count, label: "available")],
                expiriesAt: [end, end]
            )
        )
        http.response = .init(statusCode: 429, headers: [:], body: Data())
        let limited = await provider.refresh()
        XCTAssertNotNil(limited.usageRetryAfter)
        XCTAssertNotNil(limited.line(label: "Session"))
        XCTAssertNil(limited.line(label: label))
        XCTAssertNil(limited.claudeResetCredits)
    }

    private func config(_ environment: [String: String] = [:]) throws -> ClaudeOAuthConfig {
        try ClaudeAuthStore(environment: FakeEnvironment(environment), files: FakeFiles(), keychain: FakeKeychain())
            .oauthConfig()
    }

    private func item(_ fields: [String: Any] = [:]) -> [String: Any] {
        ["type": "full", "paused": false, "resets_left": 1].merging(fields) { _, value in value }
    }

    private func map(grants: [[String: Any]]) throws -> ClaudeMappedUsage {
        try ClaudeUsageMapper.mapUsageResponse(
            response(["eligible": true, "grants": grants]),
            credentials: ClaudeOAuth(),
            now: now
        )
    }

    private func response(_ inventory: Any?) throws -> HTTPResponse {
        var body: [String: Any] = ["five_hour": ["utilization": 35]]
        body["cedar_ember"] = inventory
        return HTTPResponse(statusCode: 200, headers: [:], body: try JSONSerialization.data(withJSONObject: body))
    }
}
