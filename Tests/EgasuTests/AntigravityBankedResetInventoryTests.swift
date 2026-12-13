import Foundation
import XCTest

@testable import Egasu

@MainActor
final class AntigravityBankedResetInventoryTests: XCTestCase {
    private static let summary =
        #"{"groups":[{"buckets":[{"bucketId":"gemini-5h","remainingFraction":0.5}]}],"#
        + #""bankedResets":[{"resetId":"r1","claimable":true,"remainingCount":2}]}"#
    private let origin = AntigravityBankedResetOrigin.cloudCode(
        base: "https://cloudcode-pa.googleapis.com",
        loginKey: AntigravityKeychainToken(accessToken: "first").bankedResetLoginKey!
    )

    func testClaimDeductsFromRecheckedInventoryAndKeepsOtherResets() async throws {
        let precheck = """
            {"groups":[],"bankedResets":[
              {"resetId":"r1","claimable":true},
              {"resetId":"r2","remainingCount":3,"expireTime":"2027-01-01T00:00:00Z"}
            ]}
            """
        let (outcome, inventory) = try await claim(precheck)
        XCTAssertEqual(outcome, .success)
        XCTAssertEqual(inventory?.origin, origin)
        XCTAssertEqual(inventory?.resets.map(\.resetID), ["r2"])
        XCTAssertEqual(inventory?.availableCount, 3)
        XCTAssertNotNil(inventory?.resets.first?.expiresAt)
    }

    func testIneligibleAndMissingResetsUseRecheckedInventoryWithoutDeducting() async throws {
        for reason in ["PLAN_MANAGER_ONLY", "USAGE_BELOW_THRESHOLD"] {
            let precheck = """
                {"groups":[],"bankedResets":[{"resetId":"r1","remainingCount":3,"ineligibleReason":"\(reason)"}]}
                """
            let (outcome, inventory) = try await claim(precheck)
            XCTAssertEqual(outcome, reason == "PLAN_MANAGER_ONLY" ? .noCredit : .nothingToReset)
            XCTAssertEqual(inventory?.availableCount, 3)
        }
        for precheck in [#"{"groups":[]}"#, #"{"groups":[],"bankedResets":[]}"#] {
            let (outcome, inventory) = try await claim(precheck)
            XCTAssertEqual(outcome, .noCredit)
            XCTAssertEqual(inventory?.resets, [])
        }
    }

    func testReusedResetIDWithDifferentExpiryRequiresNewConfirmation() async throws {
        let precheck = """
            {"groups":[],"bankedResets":[{"resetId":"r1","claimable":true,"expireTime":"2099-01-01T00:00:00Z"}]}
            """
        let (outcome, inventory) = try await claim(precheck)
        XCTAssertEqual(outcome, .noCredit)
        XCTAssertNotNil(inventory?.resets.first?.expiresAt)
    }

    func testMissingAndIneligibleTargetsRefreshTheCardWithoutSubmitting() async throws {
        let displayed = try XCTUnwrap(AntigravityBankedResetParser.parse(Data(Self.summary.utf8)))
        let state = AntigravityBankedResetState(resets: displayed, origin: origin)
        for (body, expected) in [
            (#"{"groups":[]}"#, ResetClaimOutcome.noCredit),
            (
                #"{"groups":[],"bankedResets":[{"resetId":"r1","ineligibleReason":"USAGE_BELOW_THRESHOLD"}]}"#,
                .nothingToReset
            ),
        ] {
            let http = client(body)
            let refreshed = expectation(description: "사용 가능 여부 갱신")
            let router = AntigravityBankedResetClaimRouter(
                providers: [provider(http: http, keychain: FakeKeychain("first"))],
                refreshAfterClaim: { card in
                    XCTAssertEqual(card, "antigravity")
                    refreshed.fulfill()
                }
            )
            let action = try XCTUnwrap(router.claimAction(for: "antigravity", state: state))
            let result = await action("r1")
            XCTAssertEqual(result, expected)
            await fulfillment(of: [refreshed], timeout: 2)
            XCTAssertEqual(http.requests.map(\.url.path), [AntigravityUsageClient.quotaSummaryPath])
        }
    }

    func testInvalidPrecheckDoesNotReplaceInventoryOrSubmitClaim() async throws {
        for precheck in [
            #"{"bankedResets":[]}"#,
            #"{"groups":[],"bankedResets":{}}"#,
            #"{"groups":[],"bankedResets":[{"resetId":"r1","claimable":true},{"resetId":"bad","remainingCount":-1}]}"#,
        ] {
            let (outcome, inventory) = try await claim(precheck)
            XCTAssertEqual(outcome, .failed)
            XCTAssertNil(inventory)
        }
    }

    func testDisplayedResetExpiringBeforeOrDuringPrecheckNeverReachesClaim() async throws {
        let expiry = Date(timeIntervalSince1970: 1_800_000_000)
        let reset = AntigravityBankedReset(
            resetID: "r1",
            label: nil,
            expiresAt: expiry,
            claimable: true,
            ineligibleReason: nil,
            remainingCount: 1
        )
        let state = AntigravityBankedResetState(resets: [reset], origin: origin)
        for expiredAtStart in [true, false] {
            let http = client(Self.summary)
            let clock: @Sendable () -> Date = {
                expiredAtStart || !http.requests.isEmpty ? expiry : expiry.addingTimeInterval(-1)
            }
            let runtime = provider(now: clock, http: http, keychain: FakeKeychain("first"))
            let router = AntigravityBankedResetClaimRouter(providers: [runtime], refreshAfterClaim: { _ in })
            let action = try XCTUnwrap(router.claimAction(for: "antigravity", state: state))
            let outcome = await action("r1")
            XCTAssertEqual(outcome, .noCredit)
            let paths = http.requests.map(\.url.path)
            XCTAssertEqual(paths, expiredAtStart ? [] : [AntigravityUsageClient.quotaSummaryPath])
        }
    }

    func testExpiredResetInRecheckedInventoryCannotBeClaimedEvenWhenMarkedClaimable() async throws {
        let precheck = """
            {"groups":[],"bankedResets":[{"resetId":"r1","claimable":true,"expireTime":"2000-01-01T00:00:00Z"}]}
            """
        let (outcome, _) = try await claim(precheck)
        XCTAssertEqual(outcome, .noCredit)
    }

    func testCloudLoginChangeDuringPrecheckStopsClaimAndInvalidatesInventory() async throws {
        let (outcome, inventory) = try await claim(Self.summary, changeLoginAt: AntigravityUsageClient.quotaSummaryPath)
        XCTAssertEqual(outcome, .failed)
        XCTAssertNil(inventory)
    }

    func testCloudClaimRejectsLoginChangedAfterDisplayBeforeSendingAnyRequest() async throws {
        let keychain = FakeKeychain(#"{"access_token":"first","refresh_token":"account-a"}"#)
        let http = client(Self.summary)
        let provider = provider(http: http, keychain: keychain)
        let snapshot = await provider.refresh()
        let displayed = try XCTUnwrap(snapshot.antigravityBankedResets)
        let refresh = expectation(description: "로그인 변경 후 재조회")
        refresh.expectedFulfillmentCount = 3
        let router = AntigravityBankedResetClaimRouter(
            providers: [provider],
            refreshAfterClaim: { _ in refresh.fulfill() }
        )
        let action = try XCTUnwrap(router.claimAction(for: "antigravity", state: displayed))
        var invalidated: [AntigravityBankedResetOrigin] = []
        router.onLoginChanged = { invalidated.append($0) }
        router.onInventory = { _ in XCTFail("Do not publish a different account's inventory") }
        let requests = http.requests.count
        for replacement in [#"{"access_token":"second","refresh_token":"account-b"}"#, "account-a", nil] {
            keychain.value = replacement
            let result = await action("r1")
            XCTAssertEqual(result, .failed)
            XCTAssertEqual(http.requests.count, requests)
        }
        await fulfillment(of: [refresh], timeout: 2)
        XCTAssertEqual(invalidated, Array(repeating: displayed.origin, count: 3))
    }

    func testCloudClaimAllowsRotatedAccessTokenForDisplayedLogin() async throws {
        let keychain = FakeKeychain(#"{"access_token":"first","refresh_token":"shared"}"#)
        let http = client(Self.summary)
        let provider = provider(http: http, keychain: keychain)
        let snapshot = await provider.refresh()
        let displayed = try XCTUnwrap(snapshot.antigravityBankedResets)
        let router = AntigravityBankedResetClaimRouter(providers: [provider], refreshAfterClaim: { _ in })
        let action = try XCTUnwrap(router.claimAction(for: "antigravity", state: displayed))
        var inventory: AntigravityBankedResetState?
        router.onInventory = { inventory = $0 }
        keychain.value = #"{"access_token":"next","refresh_token":"shared"}"#

        let result = await action("r1")

        XCTAssertEqual(result, .success)
        XCTAssertEqual(inventory?.origin, displayed.origin)
        XCTAssertEqual(inventory?.availableCount, 1)
        XCTAssertEqual(http.requests.last?.headers["Authorization"], "Bearer next")
    }

    func testCloudRetriesWithSameResetIDUseSeparateRequestIDsForDifferentLogins() async throws {
        let keychain = FakeKeychain("first")
        let http = client(Self.summary, claimStatus: 500)
        let provider = provider(http: http, keychain: keychain)
        let router = AntigravityBankedResetClaimRouter(providers: [provider], refreshAfterClaim: { _ in })
        for login in ["first", "second", "first"] {
            keychain.value = login
            let snapshot = await provider.refresh()
            let displayed = try XCTUnwrap(snapshot.antigravityBankedResets)
            let action = try XCTUnwrap(router.claimAction(for: "antigravity", state: displayed))
            let result = await action("r1")
            XCTAssertEqual(result, .failed)
        }
        let ids = try requestIDs(http)
        XCTAssertEqual(ids.count, 3)
        XCTAssertEqual(Set(ids).count, 2)
        XCTAssertEqual(ids.first, ids.last)
    }

    func testUnconfirmedSubmissionStaysOnOriginalServerAndDoesNotDeductTwice() async throws {
        let keychain = FakeKeychain("first")
        let first = client(Self.summary, claimStatus: 500)
        let refreshed = expectation(description: "재시도 성공 후 잔량 확인")
        let router = AntigravityBankedResetClaimRouter(
            providers: [provider(http: first, keychain: keychain)],
            refreshAfterClaim: { _ in refreshed.fulfill() }
        )
        let resets = try XCTUnwrap(AntigravityBankedResetParser.parse(Data(Self.summary.utf8)))
        let state = AntigravityBankedResetState(resets: resets, origin: origin)
        let action = try XCTUnwrap(router.claimAction(for: "antigravity", state: state))
        router.onInventory = { _ in XCTFail("재시도 응답만으로 잔량을 확정할 수 없음") }
        let failed = await action("r1")
        XCTAssertEqual(failed, .failed)

        let retry = client(#"{"groups":[],"bankedResets":[{"resetId":"r1","claimable":true,"remainingCount":1}]}"#)
        router.reconfigure(providers: [provider(http: retry, keychain: keychain)])
        let other = AntigravityBankedResetOrigin.cloudCode(
            base: "https://daily-cloudcode-pa.googleapis.com",
            loginKey: try XCTUnwrap(AntigravityKeychainToken(accessToken: "first").bankedResetLoginKey)
        )
        let switched = try XCTUnwrap(
            router.claimAction(for: "antigravity", state: .init(resets: resets, origin: other))
        )
        let blocked = await switched("r1")
        XCTAssertEqual(blocked, .failed)
        XCTAssertTrue(retry.requests.isEmpty)
        let outcome = await action("r1")
        XCTAssertEqual(outcome, .success)
        await fulfillment(of: [refreshed], timeout: 2)
        let ids = try requestIDs(first) + requestIDs(retry)
        XCTAssertEqual(ids.count, 2)
        XCTAssertEqual(ids.first, ids.last)
    }

    func testUnconfirmedClaimBlocksSwitchingBetweenCloudAppAndCLI() async throws {
        let dated = Self.summary.replacingOccurrences(
            of: #""claimable":true"#,
            with: #""claimable":true,"expireTime":"2099-01-01T00:00:00Z""#
        )
        let reduced = dated.replacingOccurrences(of: #""remainingCount":2"#, with: #""remainingCount":1"#)
        let undated = Self.summary.replacingOccurrences(of: #""remainingCount":2"#, with: #""remainingCount":1"#)
        let sources: [AntigravityLanguageServerSource?] = [nil, .app, .cli]
        let keychain = FakeKeychain("first")
        for source in sources {
            let first = client(dated, claimStatus: 500)
            let original = provider(http: first, keychain: keychain, source: source)
            let snapshot = await original.refresh()
            let state = try XCTUnwrap(snapshot.antigravityBankedResets)
            let expected = source.map(AntigravityBankedResetOrigin.Scope.languageServer) ?? origin.scope
            XCTAssertEqual(state.origin.scope, expected)
            let router = AntigravityBankedResetClaimRouter(providers: [original], refreshAfterClaim: { _ in })
            let action = try XCTUnwrap(router.claimAction(for: "antigravity", state: state))
            let failed = await action("r1")
            XCTAssertEqual(failed, .failed)
            XCTAssertEqual(try requestIDs(first).count, 1)

            for other in sources where other != source {
                for summary in [reduced, undated] {
                    let switched = client(summary)
                    let runtime = provider(http: switched, keychain: keychain, source: other)
                    router.reconfigure(providers: [runtime])
                    let latest = await runtime.refresh()
                    let next = try XCTUnwrap(latest.antigravityBankedResets)
                    XCTAssertNotEqual(next.origin.scope, state.origin.scope)
                    XCTAssertEqual(next.availableCount, 1)
                    let retry = try XCTUnwrap(router.claimAction(for: "antigravity", state: next))
                    let before = switched.requests.count
                    let blocked = await retry("r1")
                    XCTAssertEqual(blocked, .failed)
                    XCTAssertEqual(switched.requests.count, before)
                }
            }

            let restored = client(reduced)
            router.reconfigure(providers: [provider(http: restored, keychain: keychain, source: source)])
            let success = await action("r1")
            XCTAssertEqual(success, .success)
            XCTAssertEqual(try requestIDs(restored), try requestIDs(first))
        }
    }

    func testUnconfirmedClaimKeepsRequestIDWhenPrecheckTemporarilyRejectsIt() async throws {
        for (summary, expected) in [
            (#"{"groups":[]}"#, ResetClaimOutcome.noCredit),
            (
                #"{"groups":[],"bankedResets":[{"resetId":"r1","ineligibleReason":"USAGE_BELOW_THRESHOLD"}]}"#,
                .nothingToReset
            ),
        ] {
            let first = client(Self.summary, claimStatus: 500)
            let keychain = FakeKeychain("first")
            let runtime = provider(http: first, keychain: keychain)
            let router = AntigravityBankedResetClaimRouter(providers: [runtime], refreshAfterClaim: { _ in })
            let snapshot = await runtime.refresh()
            let state = try XCTUnwrap(snapshot.antigravityBankedResets)
            let action = try XCTUnwrap(router.claimAction(for: "antigravity", state: state))
            let failed = await action("r1")
            XCTAssertEqual(failed, .failed)
            let unavailable = client(summary)
            router.reconfigure(providers: [provider(http: unavailable, keychain: keychain)])
            let rejected = await action("r1")
            XCTAssertEqual(rejected, expected)
            XCTAssertTrue(try requestIDs(unavailable).isEmpty)
            let restored = client(Self.summary)
            router.reconfigure(providers: [provider(http: restored, keychain: keychain)])
            let success = await action("r1")
            XCTAssertEqual(success, .success)
            XCTAssertEqual(try requestIDs(restored), try requestIDs(first))
        }
    }

    func testUnconfirmedClaimDoesNotReuseRequestIDForNewExpiry() async throws {
        let keychain = FakeKeychain("first")
        let router = AntigravityBankedResetClaimRouter(providers: [], refreshAfterClaim: { _ in })
        var ids: [String] = []
        for year in [2098, 2099, 2098] {
            let summary = Self.summary.replacingOccurrences(
                of: #""claimable":true"#,
                with: #""claimable":true,"expireTime":"\#(year)-01-01T00:00:00Z""#
            )
            let http = client(summary, claimStatus: 500)
            let runtime = provider(http: http, keychain: keychain)
            router.reconfigure(providers: [runtime])
            let snapshot = await runtime.refresh()
            let state = try XCTUnwrap(snapshot.antigravityBankedResets)
            let action = try XCTUnwrap(router.claimAction(for: "antigravity", state: state))
            let result = await action("r1")
            XCTAssertEqual(result, .failed)
            ids += try requestIDs(http)
        }
        XCTAssertEqual(ids.count, 3)
        XCTAssertEqual(Set(ids).count, 2)
        XCTAssertEqual(ids.first, ids.last)
    }

    private func requestIDs(_ http: RoutingHTTPClient) throws -> [String] {
        try http.requests.filter {
            $0.url.path == AntigravityUsageClient.claimBankedResetPath
                || $0.url.path.hasSuffix("/ClaimBankedQuotaReset")
        }.map { request in
            let payload = try JSONDecoder().decode([String: String].self, from: XCTUnwrap(request.body))
            return try XCTUnwrap(payload["requestId"])
        }
    }

    func testCloudLoginChangeDuringClaimDiscardsOldAccountInventory() async throws {
        for status in [200, 500] {
            let (outcome, inventory) = try await claim(
                Self.summary,
                changeLoginAt: AntigravityUsageClient.claimBankedResetPath,
                claimStatus: status
            )
            XCTAssertEqual(outcome, status == 200 ? .success : .failed)
            XCTAssertNil(inventory)
        }
    }

    func testRefreshRechecksCloudLoginAfterHistoryScanAndKeepsLiveQuotaObservation() async {
        let keychain = FakeKeychain("first")
        for replacement in ["second", nil] {
            keychain.value = "first"
            let snapshot = await provider(http: client(Self.summary), keychain: keychain) {
                keychain.value = replacement
            }.refresh()
            XCTAssertNil(snapshot.antigravityBankedResets)
            XCTAssertNil(snapshot.line(label: "Banked Resets"))
            XCTAssertNotNil(snapshot.liveQuotaObservedAt)
            XCTAssertNotNil(snapshot.line(label: AntigravityMetric.sessionLabel))
        }
    }

    func testAccessTokenRotationForSameCloudLoginKeepsInventory() async {
        let keychain = FakeKeychain(#"{"access_token":"first","refresh_token":"shared"}"#)
        let snapshot = await provider(http: client(Self.summary), keychain: keychain) {
            keychain.value = #"{"access_token":"next","refresh_token":"shared"}"#
        }.refresh()
        XCTAssertEqual(snapshot.antigravityBankedResets?.availableCount, 2)
    }

    private func claim(
        _ precheck: String,
        changeLoginAt: String? = nil,
        claimStatus: Int = 200
    ) async throws -> (ResetClaimOutcome, AntigravityBankedResetState?) {
        let keychain = FakeKeychain("first")
        let http = client(precheck, claimStatus: claimStatus) { path in
            if path == changeLoginAt { keychain.value = "second" }
        }
        let router = AntigravityBankedResetClaimRouter(
            providers: [provider(http: http, keychain: keychain)],
            refreshAfterClaim: { _ in }
        )
        let displayed = try XCTUnwrap(AntigravityBankedResetParser.parse(Data(Self.summary.utf8)))
        let action = try XCTUnwrap(
            router.claimAction(for: "antigravity", state: .init(resets: displayed, origin: origin))
        )
        var inventory: AntigravityBankedResetState?
        var invalidated = false
        router.onInventory = { inventory = $0 }
        router.onLoginChanged = { changed in
            XCTAssertEqual(changed, self.origin)
            invalidated = true
        }
        let outcome = await action("r1")
        XCTAssertEqual(invalidated, changeLoginAt != nil)
        let requests = http.requests.filter { $0.url.path == AntigravityUsageClient.claimBankedResetPath }
        XCTAssertEqual(requests.count, outcome == .success || claimStatus == 500 ? 1 : 0)
        return (outcome, inventory)
    }

    private func client(
        _ body: String,
        claimStatus: Int = 200,
        onRequest: @escaping @Sendable (String) -> Void = { _ in }
    ) -> RoutingHTTPClient {
        RoutingHTTPClient { request in
            onRequest(request.url.path)
            let service = "/\(AntigravityUsageClient.lsService)"
            switch request.url.path {
            case AntigravityUsageClient.quotaSummaryPath, "\(service)/RetrieveUserQuotaSummary":
                return HTTPResponse(statusCode: 200, headers: [:], body: Data(body.utf8))
            case AntigravityUsageClient.claimBankedResetPath, "\(service)/ClaimBankedQuotaReset":
                return HTTPResponse(statusCode: claimStatus, headers: [:], body: Data("{}".utf8))
            default:
                return HTTPResponse(statusCode: 404, headers: [:], body: Data())
            }
        }
    }

    private func provider(
        now: @escaping @Sendable () -> Date = Date.init,
        http: RoutingHTTPClient,
        keychain: FakeKeychain,
        source: AntigravityLanguageServerSource? = nil,
        scan: @escaping @Sendable () -> Void = {}
    ) -> AntigravityProvider {
        let runner: ProcessRunning =
            if let source {
                BankedResetLSProcessRunner(source: source)
            } else {
                BankedResetNoProcessRunner()
            }
        return AntigravityProvider(
            authStore: AntigravityAuthStore(keychain: keychain, files: FakeFiles(), now: now),
            usageClient: AntigravityUsageClient(lsHTTP: http, http: http),
            discovery: LanguageServerDiscovery(processRunner: runner),
            usageScan: { _, _ in
                scan()
                return nil
            },
            pricing: { .empty }
        )
    }
}
