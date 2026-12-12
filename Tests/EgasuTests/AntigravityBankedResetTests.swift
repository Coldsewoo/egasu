import Foundation
import XCTest

@testable import Egasu

private let fixtureLoginKey = AntigravityKeychainToken(accessToken: "fixture-token").bankedResetLoginKey!

final class AntigravityBankedResetParserTests: XCTestCase {
    private static let groups = #""groups":[{"buckets":[{"bucketId":"gemini-5h","remainingFraction":0.5}]}]"#

    func testLanguageServerEnvelopeAppliesProto3Defaults() throws {
        let body = Data(
            """
            {"response":{\(Self.groups),"bankedResets":[
              {"resetId":"r1","displayLabel":"Gemini","expireTime":"2026-12-20T10:00:00.123456789Z",
               "claimable":true,"remainingCount":2,"bucketIds":["gemini-5h"]},
              {"resetId":"r2","ineligibleReason":"QUOTA_SUMMARY_BANKED_RESET_INELIGIBLE_REASON_USAGE_BELOW_THRESHOLD"},
              {"resetId":"r3","claimable":true}
            ]}}
            """.utf8
        )

        let resets = try XCTUnwrap(AntigravityBankedResetParser.parse(body))

        XCTAssertEqual(resets.map(\.resetID), ["r1", "r2", "r3"])
        XCTAssertEqual(resets[0].label, "Gemini")
        XCTAssertEqual(
            resets[0].expiresAt.map { Int($0.timeIntervalSince1970) },
            Int(try XCTUnwrap(EgasuISO8601.date(from: "2026-12-20T10:00:00Z")).timeIntervalSince1970),
            "나노초 Timestamp도 만료 시각으로 인식"
        )
        XCTAssertEqual(resets.map(\.availableCount), [2, 0, 1], "생략된 개수는 사용 가능 항목만 1개로 계산")
        XCTAssertFalse(resets[1].claimable)
        XCTAssertEqual(resets[1].ineligibleReason, .usageBelowThreshold)
        XCTAssertNil(resets[1].expiresAt)
    }

    func testRemoteAndSnakeCaseSpellingsAndMissingKey() {
        let remote = Data(#"{"groups":[],"bankedResets":[{"resetId":"a","claimable":true}]}"#.utf8)
        let snake = Data(#"{"response":{"banked_resets":[{"reset_id":"b","remaining_count":"3"}]}}"#.utf8)
        XCTAssertEqual(AntigravityBankedResetParser.parse(remote)?.map(\.resetID), ["a"])
        XCTAssertEqual(AntigravityBankedResetParser.parse(snake)?.first?.remainingCount, 3)
        XCTAssertNil(AntigravityBankedResetParser.parse(Data("{\(Self.groups)}".utf8)), "키가 없으면 행 없음")
        XCTAssertEqual(
            AntigravityBankedResetParser.parse(Data(#"{"bankedResets":[{"displayLabel":"x"}]}"#.utf8))?.count,
            0,
            "ID 없는 항목은 사용할 수 없어 제외"
        )
    }

    func testMalformedCountsCannotGrantACreditOrExpandUnboundedExpiryLists() throws {
        let body = Data(
            """
            {"bankedResets":[
              {"resetId":"negative","remainingCount":-1,"claimable":true},
              {"resetId":"fraction","remainingCount":1.5,"claimable":true},
              {"resetId":"bool","remainingCount":true,"claimable":true},
              {"resetId":"huge","remainingCount":"\(Int.max)","expireTime":"2026-12-20T10:00:00Z"},
              {"resetId":"first","remainingCount":10001,"expireTime":"2026-12-20T10:00:00Z"},
              {"resetId":"other","remaining_count":"2"},
              {"resetId":"last","claimable":true}
            ]}
            """.utf8
        )
        let resets = try XCTUnwrap(AntigravityBankedResetParser.parse(body))
        XCTAssertEqual(resets.map(\.resetID), ["first", "other", "last"])
        guard case .values(_, let values, _, let expiries, _, _) = AntigravityBankedResetParser.line(for: resets)
        else { return XCTFail("values line expected") }
        XCTAssertEqual(values.first?.number, 10_004)
        XCTAssertEqual(expiries, [try XCTUnwrap(resets.first?.expiresAt)])
    }

    func testInventoryValidatesTheFinalTotalRegardlessOfOrder() throws {
        func body(_ counts: [Int]) -> Data {
            let items = counts.enumerated().map { id, count in
                #"{"resetId":"\#(id)","remainingCount":"\#(count)"}"#
            }
            return Data(#"{"bankedResets":[\#(items.joined(separator: ","))]}"#.utf8)
        }
        let large = 1 << 53
        for complete in [false, true] {
            for counts in [[large, 1, 1], [1, 1, large]] {
                let result = AntigravityBankedResetParser.parse(body(counts), requireCompleteInventory: complete)
                XCTAssertEqual(result?.map(\.availableCount), counts)
            }
            XCTAssertNil(AntigravityBankedResetParser.parse(body([large, 1]), requireCompleteInventory: complete))
        }
    }

    func testIneligibleReasonsAcceptFullShortAndUnknownNames() {
        typealias Parser = AntigravityBankedResetParser
        XCTAssertEqual(
            Parser.ineligibleReason("QUOTA_SUMMARY_BANKED_RESET_INELIGIBLE_REASON_PLAN_MANAGER_ONLY"),
            .planManagerOnly
        )
        XCTAssertEqual(Parser.ineligibleReason("USAGE_BELOW_THRESHOLD"), .usageBelowThreshold)
        XCTAssertNil(Parser.ineligibleReason("QUOTA_SUMMARY_BANKED_RESET_INELIGIBLE_REASON_UNSPECIFIED"))
        XCTAssertEqual(Parser.ineligibleReason("QUOTA_SUMMARY_BANKED_RESET_INELIGIBLE_REASON_NEW_RULE"), .other)
        let claimable = Data(
            #"{"bankedResets":[{"resetId":"a","claimable":true,"ineligibleReason":"PLAN_MANAGER_ONLY"}]}"#.utf8
        )
        XCTAssertNil(Parser.parse(claimable)?.first?.ineligibleReason, "사용 가능 항목에는 사유 미표시")
    }

    func testLineSumsCountsAndRepeatsExpiriesPerReset() {
        let soon = Date(timeIntervalSince1970: 1_800_000_000)
        let later = soon.addingTimeInterval(3_600)
        let resets = [
            reset("a", expiresAt: later, claimable: true, remaining: 2),
            reset("b", expiresAt: soon, claimable: true),
            reset("c", expiresAt: nil, claimable: true),
            reset("d", expiresAt: soon, claimable: false),
        ]

        guard
            case .values(let label, let values, _, let expiries, _, _) = AntigravityBankedResetParser.line(for: resets)
        else { return XCTFail("values line expected") }

        XCTAssertEqual(label, "Banked Resets")
        XCTAssertEqual(values.first?.number, 4)
        XCTAssertEqual(values.first?.label, "available")
        XCTAssertEqual(expiries, [soon, later, later])
    }

    func testCloudStateUsesFirstServerWithTheKeyWithoutMerging() {
        let daily = Data(#"{"groups":[]}"#.utf8)
        let production = Data(#"{"groups":[],"bankedResets":[{"resetId":"p","claimable":true}]}"#.utf8)
        let extra = Data(#"{"groups":[],"bankedResets":[{"resetId":"q","claimable":true}]}"#.utf8)

        let state = AntigravityBankedResetParser.firstState(
            bodies: [daily, production, extra],
            bases: ["https://daily", "https://prod", "https://extra"],
            loginKey: fixtureLoginKey
        )

        XCTAssertEqual(state?.resets.map(\.resetID), ["p"])
        XCTAssertEqual(state?.origin, .cloudCode(base: "https://prod", loginKey: fixtureLoginKey))
        XCTAssertEqual(state?.origin.scope, .cloudCode(fixtureLoginKey))
        XCTAssertNil(
            AntigravityBankedResetParser.firstState(
                bodies: [daily],
                bases: ["https://daily"],
                loginKey: fixtureLoginKey
            )
        )
    }

    func testPrecheckStopsBeforeClaimWhenResetIsGoneOrIneligible() {
        typealias Claimer = AntigravityBankedResetClaimer
        let below = AntigravityBankedReset(
            resetID: "b",
            label: nil,
            expiresAt: nil,
            claimable: false,
            ineligibleReason: .usageBelowThreshold,
            remainingCount: 1
        )
        XCTAssertNil(Claimer.precheck([reset("a", claimable: true)], resetID: "a"))
        XCTAssertEqual(Claimer.precheck([reset("a", claimable: true)], resetID: "x"), .noCredit)
        XCTAssertEqual(Claimer.precheck(nil, resetID: "a"), .noCredit)
        XCTAssertEqual(Claimer.precheck([below], resetID: "b"), .nothingToReset)
        XCTAssertEqual(Claimer.precheck([reset("c", claimable: false)], resetID: "c"), .noCredit)
    }

    func testConfirmationRequiresTheSameResetIDAndExpiry() {
        let expiry = Date(timeIntervalSince1970: 1_800_000_000)
        let selected = reset("a", expiresAt: expiry, claimable: true)
        let replacement = reset("a", expiresAt: expiry.addingTimeInterval(60), claimable: true)
        let undated = reset("a", claimable: true)
        XCTAssertTrue(reset("a", expiresAt: expiry, claimable: true, remaining: 2).matchesClaimTarget(selected))
        XCTAssertFalse(reset("b", expiresAt: expiry, claimable: true).matchesClaimTarget(selected))
        XCTAssertFalse(replacement.matchesClaimTarget(selected))
        XCTAssertFalse(undated.matchesClaimTarget(selected))
        XCTAssertFalse(selected.matchesClaimTarget(undated))
    }

    @MainActor
    func testDetailOrdersClaimableFirstThenSoonestAndExplainsStatus() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let manager = AntigravityBankedReset(
            resetID: "m",
            label: nil,
            expiresAt: now.addingTimeInterval(60),
            claimable: false,
            ineligibleReason: .planManagerOnly,
            remainingCount: 1
        )
        let resets = [
            manager,
            reset("none", expiresAt: nil, claimable: true),
            reset("late", expiresAt: now.addingTimeInterval(7_200), claimable: true),
            reset("soon", expiresAt: now.addingTimeInterval(3_600), claimable: true),
        ]

        XCTAssertEqual(AntigravityBankedResetsDetail.ordered(resets).map(\.resetID), ["soon", "late", "none", "m"])
        let managerLines = AntigravityBankedResetsDetail.statusLines(for: manager, now: now)
        XCTAssertEqual(managerLines.first, "Only your Google One family plan manager can redeem banked resets")
        XCTAssertEqual(managerLines.count, 2, "사용 불가 이유와 만료 문구를 함께 표시")
        XCTAssertEqual(AntigravityBankedResetsDetail.statusLines(for: resets[1], now: now), ["No expiration"])
        let soonLines = AntigravityBankedResetsDetail.statusLines(for: resets[3], now: now)
        XCTAssertEqual(soonLines.count, 1)
        XCTAssertTrue(soonLines[0].hasPrefix("Expires "))
    }

    private func reset(
        _ id: String,
        expiresAt: Date? = nil,
        claimable: Bool,
        remaining: Int = 0
    ) -> AntigravityBankedReset {
        AntigravityBankedReset(
            resetID: id,
            label: nil,
            expiresAt: expiresAt,
            claimable: claimable,
            ineligibleReason: nil,
            remainingCount: remaining
        )
    }
}

@MainActor
final class AntigravityBankedResetClaimTests: XCTestCase {
    private nonisolated static let claimable = #"{"groups":[],"bankedResets":[{"resetId":"r1","claimable":true}]}"#
    private static let production = "https://cloudcode-pa.googleapis.com"
    private let displayed = AntigravityBankedReset(
        resetID: "r1",
        label: nil,
        expiresAt: nil,
        claimable: true,
        ineligibleReason: nil,
        remainingCount: 1
    )

    func testCloudClaimUsesOnlyThePinnedServerWithResetAndRequestIDs() async throws {
        let http = RoutingHTTPClient { request in
            switch request.url.path {
            case AntigravityUsageClient.quotaSummaryPath:
                return HTTPResponse(statusCode: 200, headers: [:], body: Data(Self.claimable.utf8))
            case AntigravityUsageClient.claimBankedResetPath:
                return HTTPResponse(statusCode: 200, headers: [:], body: Data("{}".utf8))
            default:
                return HTTPResponse(statusCode: 404, headers: [:], body: Data())
            }
        }

        let result = await claimer(http).claim(
            displayed,
            requestID: "req-1",
            origin: .cloudCode(base: Self.production, loginKey: fixtureLoginKey)
        )

        XCTAssertEqual(result.outcome, .success)
        XCTAssertEqual(result.resets, [])
        XCTAssertEqual(
            http.requests.map(\.url.absoluteString),
            [
                Self.production + AntigravityUsageClient.quotaSummaryPath,
                Self.production + AntigravityUsageClient.claimBankedResetPath,
            ]
        )
        XCTAssertFalse(http.requests.contains(where: \.allowsRedirects))
        let claim = try XCTUnwrap(http.requests.last)
        XCTAssertEqual(claim.method, "POST")
        XCTAssertEqual(claim.headers["Authorization"], "Bearer fixture-token")
        XCTAssertEqual(
            String(decoding: try XCTUnwrap(claim.body), as: UTF8.self),
            #"{"requestId":"req-1","resetId":"r1"}"#
        )
    }

    func testMalformedOrAmbiguousResetsAreExcludedAndPreventClaim() async {
        for invalid in [
            #"{"resetId":"r1","claimable":true,"expireTime":"bad"}"#,
            #"{"resetId":"r1","claimable":true,"expire_time":123}"#,
            #"{"resetId":"r1","claimable":1}"#,
            #"{"resetId":"r1","claimable":true},{"reset_id":"r1","remainingCount":2}"#,
        ] {
            let body = Data(#"{"groups":[],"bankedResets":[\#(invalid),{"resetId":"other","claimable":true}]}"#.utf8)
            XCTAssertEqual(AntigravityBankedResetParser.parse(body)?.map(\.resetID), ["other"])
            let http = RoutingHTTPClient { _ in HTTPResponse(statusCode: 200, headers: [:], body: body) }
            let result = await claimer(http).claim(
                displayed,
                requestID: "req",
                origin: .cloudCode(base: Self.production, loginKey: fixtureLoginKey)
            )
            XCTAssertEqual(result.outcome, .failed)
            XCTAssertNil(result.resets)
            XCTAssertEqual(http.requests.map(\.url.path), [AntigravityUsageClient.quotaSummaryPath])
        }
    }

    func testCloudClaimSendsNothingWhenResetIsNoLongerClaimable() async {
        let http = RoutingHTTPClient { _ in
            HTTPResponse(statusCode: 200, headers: [:], body: Data(#"{"groups":[]}"#.utf8))
        }

        let result = await claimer(http).claim(
            displayed,
            requestID: "req",
            origin: .cloudCode(base: Self.production, loginKey: fixtureLoginKey)
        )

        XCTAssertEqual(result.outcome, .noCredit)
        XCTAssertEqual(result.resets, [])
        XCTAssertFalse(http.requests.contains { $0.url.path == AntigravityUsageClient.claimBankedResetPath })
    }

    func testCloudClaimFailureDoesNotFallThroughToAnotherServer() async {
        let http = RoutingHTTPClient { request in
            if request.url.path == AntigravityUsageClient.quotaSummaryPath {
                return HTTPResponse(statusCode: 200, headers: [:], body: Data(Self.claimable.utf8))
            }
            return HTTPResponse(statusCode: 500, headers: [:], body: Data())
        }
        let daily = "https://daily-cloudcode-pa.googleapis.com"

        let result = await claimer(http).claim(
            displayed,
            requestID: "req",
            origin: .cloudCode(base: daily, loginKey: fixtureLoginKey)
        )

        XCTAssertEqual(result.outcome, .failed)
        XCTAssertNil(result.resets)
        XCTAssertEqual(http.requests.count, 2)
        XCTAssertTrue(http.requests.allSatisfy { $0.url.absoluteString.hasPrefix(daily) })
    }

    func testLanguageServerClaimSendsOnlyResetAndRequestIDsToTheCheckedEndpoint() async throws {
        let routing = RoutingHTTPClient { request in
            if request.url.path.hasSuffix("/RetrieveUserQuotaSummary") {
                return HTTPResponse(
                    statusCode: 200,
                    headers: [:],
                    body: Data(#"{"response":{"groups":[],"bankedResets":[{"resetId":"r1","claimable":true}]}}"#.utf8)
                )
            }
            if request.url.path.hasSuffix("/ClaimBankedQuotaReset") {
                return HTTPResponse(statusCode: 200, headers: [:], body: Data("{}".utf8))
            }
            return HTTPResponse(statusCode: 404, headers: [:], body: Data())
        }
        let claimer = AntigravityBankedResetClaimer(
            usageClient: AntigravityUsageClient(lsHTTP: routing, http: routing),
            discovery: LanguageServerDiscovery(processRunner: BankedResetLSProcessRunner()),
            authStore: AntigravityAuthStore(keychain: FakeKeychain(nil), files: FakeFiles())
        )

        let result = await claimer.claim(displayed, requestID: "req-2", origin: .languageServer(.app))

        XCTAssertEqual(result.outcome, .success)
        XCTAssertEqual(result.resets, [])
        XCTAssertFalse(routing.requests.contains(where: \.allowsRedirects))
        let claim = try XCTUnwrap(routing.requests.last)
        XCTAssertEqual(
            claim.url.absoluteString,
            "https://127.0.0.1:52168/\(AntigravityUsageClient.lsService)/ClaimBankedQuotaReset"
        )
        XCTAssertEqual(claim.headers["x-codeium-csrf-token"], "tok")
        XCTAssertEqual(
            String(decoding: try XCTUnwrap(claim.body), as: UTF8.self),
            #"{"requestId":"req-2","resetId":"r1"}"#
        )
        XCTAssertEqual(routing.requests.filter { $0.url.path.hasSuffix("/ClaimBankedQuotaReset") }.count, 1)
    }

    func testRefreshCarriesBankedResetsOnlyInMemoryWithTheirOrigin() async throws {
        let http = RoutingHTTPClient { request in
            if request.url.path == AntigravityUsageClient.quotaSummaryPath {
                let body =
                    #"{"groups":[{"buckets":[{"bucketId":"gemini-5h","remainingFraction":0.5}]}],"#
                    + #""bankedResets":[{"resetId":"r1","claimable":true,"remainingCount":2}]}"#
                return HTTPResponse(statusCode: 200, headers: [:], body: Data(body.utf8))
            }
            return HTTPResponse(statusCode: 404, headers: [:], body: Data())
        }
        let provider = AntigravityProvider(
            authStore: AntigravityAuthStore(keychain: FakeKeychain(Self.token), files: FakeFiles()),
            usageClient: AntigravityUsageClient(lsHTTP: http, http: http),
            discovery: LanguageServerDiscovery(processRunner: BankedResetNoProcessRunner()),
            usageScan: { _, _ in nil },
            pricing: { .empty }
        )

        let snapshot = await provider.refresh()

        let summaries = http.requests.filter { $0.url.path == AntigravityUsageClient.quotaSummaryPath }
        XCTAssertFalse(summaries.contains(where: \.allowsRedirects))
        guard case .values(_, let values, _, _, _, _) = snapshot.line(label: "Banked Resets") else {
            return XCTFail("banked resets line expected")
        }
        XCTAssertEqual(values.first?.number, 2)
        XCTAssertEqual(
            snapshot.antigravityBankedResets?.origin,
            .cloudCode(base: "https://daily-cloudcode-pa.googleapis.com", loginKey: fixtureLoginKey)
        )
        let decoded = try JSONDecoder().decode(ProviderSnapshot.self, from: JSONEncoder().encode(snapshot))
        XCTAssertNil(decoded.antigravityBankedResets, "디스크 캐시·공유 출력에 사용 정보 미포함")
        XCTAssertNotNil(decoded.line(label: "Banked Resets"))
    }

    func testResolverAttachesStateOnlyToTheBankedResetsRow() throws {
        let descriptors = AntigravityProvider().widgetDescriptors
        let banked = try XCTUnwrap(descriptors.first { $0.id == "antigravity.bankedResets" })
        let session = try XCTUnwrap(descriptors.first { $0.id == AntigravityMetric.geminiID })
        XCTAssertEqual(descriptors.last?.id, "antigravity.bankedResets", "Reset Watch 뒤에 배치")
        let state = AntigravityBankedResetState(
            resets: [
                AntigravityBankedReset(
                    resetID: "r1",
                    label: nil,
                    expiresAt: nil,
                    claimable: true,
                    ineligibleReason: nil,
                    remainingCount: 1
                )
            ],
            origin: .languageServer(.cli)
        )
        var snapshot = ProviderSnapshot(
            providerID: "antigravity",
            displayName: "Antigravity",
            lines: [
                AntigravityBankedResetParser.line(for: state.resets),
                .progress(label: AntigravityMetric.sessionLabel, used: 10, limit: 100, format: .percent),
            ]
        )
        snapshot.antigravityBankedResets = state

        let bankedData = WidgetDataResolver.resolve(banked, snapshot: snapshot, codexResetWatch: .init())
        let sessionData = WidgetDataResolver.resolve(session, snapshot: snapshot, codexResetWatch: .init())

        XCTAssertEqual(bankedData.antigravityBankedResets, state)
        XCTAssertEqual(bankedData.resetCreditCount, 1)
        XCTAssertEqual(bankedData.rowDetail(reportsModels: false), .resets)
        XCTAssertNil(sessionData.antigravityBankedResets)
    }

    private static let token = #"{"token":{"access_token":"fixture-token","expiry":"2099-01-01T00:00:00Z"}}"#

    private func claimer(_ http: RoutingHTTPClient) -> AntigravityBankedResetClaimer {
        AntigravityBankedResetClaimer(
            usageClient: AntigravityUsageClient(lsHTTP: http, http: http),
            discovery: LanguageServerDiscovery(processRunner: BankedResetNoProcessRunner()),
            authStore: AntigravityAuthStore(keychain: FakeKeychain(Self.token), files: FakeFiles())
        )
    }
}

struct BankedResetNoProcessRunner: ProcessRunning {
    func run(
        executable: String,
        arguments: [String],
        environment: [String: String],
        timeout: TimeInterval
    ) throws -> ProcessResult {
        ProcessResult(exitCode: 0, stdout: "", stderr: "")
    }
}

/// 실행 중인 Antigravity `language_server`(pid 4276, port 52168) fake.
struct BankedResetLSProcessRunner: ProcessRunning {
    var source: AntigravityLanguageServerSource = .app

    func run(
        executable: String,
        arguments: [String],
        environment: [String: String],
        timeout: TimeInterval
    ) throws -> ProcessResult {
        if executable.hasSuffix("/ps") {
            let command =
                switch source {
                case .app:
                    "4276 /Applications/Antigravity.app/Contents/Resources/bin/language_server --standalone --override_ide_name antigravity --csrf_token tok --app_data_dir antigravity\n"
                case .cli:
                    "4276 /fixture/.gemini/bin/agy --hub --hub-port=52168 --app_data_dir=antigravity\n"
                }
            return ProcessResult(exitCode: 0, stdout: command, stderr: "")
        }
        let lsof = "language_ 4276 user 6u IPv4 0x0 0t0 TCP 127.0.0.1:52168 (LISTEN)\n"
        return ProcessResult(exitCode: 0, stdout: lsof, stderr: "")
    }
}

@MainActor
final class AntigravityBankedResetPipelineTests: XCTestCase {
    private static let production = "https://cloudcode-pa.googleapis.com"
    private static let token = #"{"token":{"access_token":"fixture-token","expiry":"2099-01-01T00:00:00Z"}}"#
    private nonisolated static let summary =
        #"{"groups":[{"buckets":[{"bucketId":"gemini-5h","remainingFraction":0.5}]}],"#
        + #""bankedResets":[{"resetId":"r1","claimable":true,"remainingCount":2}]}"#

    func testFailedClaimKeepsItsRequestIDAfterThePopoverReopens() async throws {
        let claims = BankedResetCounter()
        let http = RoutingHTTPClient { request in
            if request.url.path == AntigravityUsageClient.quotaSummaryPath {
                return HTTPResponse(statusCode: 200, headers: [:], body: Data(Self.summary.utf8))
            }
            let attempt = claims.next()
            return HTTPResponse(statusCode: attempt == 1 ? 500 : 200, headers: [:], body: Data("{}".utf8))
        }
        let ids = BankedResetCounter()
        var refreshed: [String] = []
        let router = AntigravityBankedResetClaimRouter(
            providers: [makeProvider(http)],
            refreshAfterClaim: { refreshed.append($0) },
            makeRequestID: { "id-\(ids.next())" }
        )
        let state = AntigravityBankedResetState(
            resets: [
                AntigravityBankedReset(
                    resetID: "r1",
                    label: nil,
                    expiresAt: nil,
                    claimable: true,
                    ineligibleReason: nil,
                    remainingCount: 2
                )
            ],
            origin: .cloudCode(base: Self.production, loginKey: fixtureLoginKey)
        )

        var inventories: [AntigravityBankedResetState] = []
        router.onInventory = { inventories.append($0) }
        let first = try XCTUnwrap(router.claimAction(for: "antigravity", state: state))
        let firstOutcome = await first("r1")
        XCTAssertTrue(inventories.isEmpty)
        let reopened = try XCTUnwrap(router.claimAction(for: "antigravity", state: state))
        let retryOutcome = await reopened("r1")
        XCTAssertTrue(inventories.isEmpty, "재시도 성공은 실제 잔량 확인 전까지 중복 차감하지 않음")
        let nextOutcome = await reopened("r1")

        XCTAssertEqual([firstOutcome, retryOutcome, nextOutcome], [.failed, .success, .success])
        XCTAssertEqual(inventories.map(\.origin), [state.origin])
        XCTAssertEqual(inventories.map(\.availableCount), [1])
        let requestIDs = try http.requests
            .filter { $0.url.path == AntigravityUsageClient.claimBankedResetPath }
            .map { request -> String in
                let body = try XCTUnwrap(request.body)
                let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: body) as? [String: String])
                return try XCTUnwrap(json["requestId"])
            }
        XCTAssertEqual(requestIDs, ["id-1", "id-1", "id-2"], "실패 재시도는 같은 ID, 성공 뒤 다음 사용은 새 ID")
        XCTAssertNil(router.claimAction(for: "antigravity@other", state: state), "다른 카드의 인증으로 사용 금지")
    }

    func testStorePipelineKeepsClaimStateAndRefreshesAfterClaim() async throws {
        let http = RoutingHTTPClient { request in
            if request.url.path == AntigravityUsageClient.quotaSummaryPath {
                return HTTPResponse(statusCode: 200, headers: [:], body: Data(Self.summary.utf8))
            }
            return HTTPResponse(statusCode: 404, headers: [:], body: Data())
        }
        let provider = makeProvider(http)
        let suite = "AntigravityBankedResetPipelineTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let registry = WidgetRegistry.from([provider])
        let store = WidgetDataStore(
            registry: registry,
            providers: [provider],
            cache: ProviderSnapshotCache(userDefaults: defaults, storageKey: "snapshots"),
            defaults: defaults
        )

        _ = await store.refresh(providerID: "antigravity", force: true)

        let descriptor = try XCTUnwrap(registry.descriptor(id: "antigravity.bankedResets"))
        let data = store.data(for: descriptor)
        XCTAssertEqual(
            data.antigravityBankedResets?.origin,
            .cloudCode(base: "https://daily-cloudcode-pa.googleapis.com", loginKey: fixtureLoginKey)
        )
        XCTAssertEqual(data.resetCreditCount, 2)
        XCTAssertEqual(data.rowDetail(reportsModels: false), .resets)

        let state = try XCTUnwrap(data.antigravityBankedResets)
        var remaining = try XCTUnwrap(state.resets.first)
        remaining.remainingCount = 1
        store.updateBankedResets(origin: state.origin, resets: [remaining])
        XCTAssertEqual(store.data(for: descriptor).resetCreditCount, 1)
        store.updateBankedResets(origin: .languageServer(.cli), resets: nil)
        XCTAssertEqual(store.localSnapshots["antigravity"]?.antigravityBankedResets?.availableCount, 1)
        store.updateBankedResets(origin: state.origin, resets: nil)
        XCTAssertNil(store.data(for: descriptor).antigravityBankedResets)
        XCTAssertNil(store.localSnapshots["antigravity"]?.line(label: AntigravityBankedResetParser.metricLabel))

        let summaryRequests = { http.requests.filter { $0.url.path == AntigravityUsageClient.quotaSummaryPath }.count }
        let before = summaryRequests()
        await store.refreshAfterClaim(providerID: "antigravity", maxAttempts: 3, retryDelay: .zero)
        XCTAssertGreaterThan(summaryRequests(), before, "사용 뒤 강제 재조회")
    }

    private func makeProvider(_ http: RoutingHTTPClient) -> AntigravityProvider {
        AntigravityProvider(
            authStore: AntigravityAuthStore(keychain: FakeKeychain(Self.token), files: FakeFiles()),
            usageClient: AntigravityUsageClient(lsHTTP: http, http: http),
            discovery: LanguageServerDiscovery(processRunner: BankedResetNoProcessRunner()),
            usageScan: { _, _ in nil },
            pricing: { .empty }
        )
    }
}

private final class BankedResetCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func next() -> Int {
        lock.withLock {
            value += 1
            return value
        }
    }
}
