import XCTest

@testable import Egasu

@MainActor
final class CodexAutoResetTests: XCTestCase {
    @MainActor private final class Fixture {
        let suite = "EgasuTests.AutoReset.\(UUID())"
        lazy var defaults = UserDefaults(suiteName: suite)!
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        var enabled = true
        var auth: CodexAuthState
        let binding: CodexResetClaimBinding
        let key: String
        var credits: [CodexResetCredit]
        var statusCode = 200
        var outcome = "reset"
        var loseFirstResponse = false
        var keepReplayedCredit = false
        var reads: [Bool] = []
        var refreshes = 0
        var beforeRecheck: (() -> Void)?
        var afterList: (() -> Void)?
        var afterWait: (() -> Void)?
        var waits = 0
        var posts = 0
        lazy var auto = makeAuto()
        lazy var http = RoutingHTTPClient { [unowned self] request in
            try await self.respond(to: request)
        }
        lazy var service = CodexResetClaimService(
            usageClient: CodexUsageClient(http: http),
            credentialLoader: { @MainActor [unowned self] _, interactive in
                reads.append(interactive)
                if reads.count == 2 { beforeRecheck?() }
                return auth
            },
            now: { [unowned self] in now },
            refreshAfterClaim: { @MainActor [unowned self] _ in refreshes += 1 }
        )

        init(seconds: TimeInterval = 300) throws {
            auth = Self.login(subject: "alice")
            binding = try XCTUnwrap(CodexResetClaimBinding(authState: auth))
            key = try XCTUnwrap(binding.verifiedAccountKey)
            credits = [.init(id: "expiring", expiry: now.addingTimeInterval(seconds))]
        }

        static func login(subject: String) -> CodexAuthState {
            let payload = Data(#"{"sub":"\#(subject)"}"#.utf8).base64EncodedString()
            let tokens = CodexTokens(accessToken: "e30.\(payload).fixture", accountID: "workspace")
            return CodexAuthState(auth: CodexAuth(tokens: tokens), source: .keychain)
        }

        func makeAuto() -> CodexAutoReset {
            CodexAutoReset(
                defaults: defaults,
                now: { [unowned self] in now },
                isCardEnabled: { [unowned self] _ in enabled }
            )
        }

        func snapshot(card: String = "codex") -> ProviderSnapshot {
            var snapshot = ProviderSnapshot(providerID: card, displayName: "Codex", lines: [])
            snapshot.liveQuotaObservedAt = now
            snapshot.codexResetClaimBinding = binding
            snapshot.liveQuotaAccountKey = key
            snapshot.codexSwitchIdentity = "workspace"
            snapshot.codexResetCredits = credits
            return snapshot
        }

        func enable() {
            auto.receive(snapshot())
            auto.setEnabled(true, for: key)
        }

        @discardableResult
        func check() async -> TimeInterval? {
            await auto.check(
                service: { _, _ in self.service },
                wait: { duration in
                    XCTAssertEqual(duration, .seconds(15))
                    self.waits += 1
                    self.now.addTimeInterval(15)
                    self.afterWait?()
                }
            )
        }

        func respond(to request: HTTPRequest) throws -> HTTPResponse {
            switch request.method {
            case "GET":
                XCTAssertEqual(request.url, CodexUsageClient.resetCreditsURL)
                let list = credits.map {
                    ["id": $0.id, "expires_at": $0.expiry.timeIntervalSince1970, "status": "available"] as [String: Any]
                }
                let data = try JSONSerialization.data(withJSONObject: ["available_count": list.count, "credits": list])
                afterList?()
                return HTTPResponse(statusCode: 200, headers: [:], body: data)
            default:
                XCTAssertEqual(request.method, "POST")
                XCTAssertEqual(request.url, CodexUsageClient.consumeResetCreditURL)
                posts += 1
                if loseFirstResponse, posts == 1 { throw URLError(.timedOut) }
                if outcome == "already_redeemed", !keepReplayedCredit { credits = [] }
                let data = try JSONSerialization.data(withJSONObject: ["code": outcome])
                return HTTPResponse(statusCode: statusCode, headers: [:], body: data)
            }
        }
    }

    private func fixture(seconds: TimeInterval = 300) throws -> Fixture {
        let f = try Fixture(seconds: seconds)
        let suite = f.suite
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        return f
    }

    private func router(
        for f: Fixture,
        onRefresh: @escaping @MainActor () -> Void = {}
    ) throws -> (CodexResetClaimRouter, CodexResetClaimBinding) {
        let path = "/fixture/codex/auth.json"
        let state = CodexAuthState(auth: f.auth.auth, source: .file(path: path))
        let binding = try XCTUnwrap(CodexResetClaimBinding(authState: state))
        let json = String(decoding: try JSONEncoder().encode(state.auth), as: UTF8.self)
        let provider = CodexProvider(
            authStore: CodexAuthStore(
                environment: FakeEnvironment([:]),
                files: FakeFiles([path: json]),
                keychain: FakeKeychain(),
                scope: .home(path: "/fixture/codex"),
                now: { [now = f.now] in now }
            ),
            usageClient: CodexUsageClient(http: f.http)
        )
        let router = CodexResetClaimRouter(providers: [provider]) { @MainActor card, account in
            XCTAssertEqual(card, "codex")
            XCTAssertEqual(account, binding)
            onRefresh()
        }
        router.autoReset = f.auto
        return (router, binding)
    }

    func testFreshUsageStartsSchedulerAndAuthenticationInvalidationRevokesIt() async throws {
        let f = try fixture(seconds: 600)
        let refreshed = expectation(description: "사용한 계정 재조회")
        let (router, binding) = try router(for: f) { refreshed.fulfill() }
        var snapshot = f.snapshot()
        snapshot.codexResetClaimBinding = binding
        snapshot.codexSwitchIdentity = "workspace"
        let provider = Provider(id: "codex", displayName: "Codex", icon: .providerMark("codex"))
        let runtime = TestProviderRuntime(provider: provider, descriptors: [], snapshot: snapshot)
        let store = WidgetDataStore(
            registry: WidgetRegistry.from([runtime]),
            providers: [runtime],
            cache: ProviderSnapshotCache(userDefaults: f.defaults, persistsWrites: false, now: { f.now }),
            defaults: f.defaults,
            now: { f.now },
            providerIdentityKeys: ["codex": "workspace"]
        )
        store.codexAutoReset = f.auto
        let loop = Task { await f.auto.run(router: router) }
        defer { loop.cancel() }
        await Task.yield()
        _ = await store.refresh(providerID: "codex", force: true)
        XCTAssertEqual(f.auto.accountKey(for: "codex"), f.key)
        f.auto.setEnabled(true, for: f.key)
        await Task.yield()
        XCTAssertTrue(f.http.requests.isEmpty)
        f.now.addTimeInterval(420)
        NotificationCenter.default.post(name: .NSSystemClockDidChange, object: nil)
        await fulfillment(of: [refreshed], timeout: 3)
        XCTAssertEqual(f.posts, 1)
        store.invalidateAuthentication(for: "codex")
        XCTAssertNil(f.auto.accountKey(for: "codex"))
        loop.cancel()
        await loop.value
    }

    func testManualSubmissionWinsEvenIfAutomaticRequestIsWaitingOnQueue() async throws {
        let f = try fixture()
        let (router, binding) = try router(for: f)
        var snapshot = f.snapshot()
        snapshot.codexResetClaimBinding = binding
        f.auto.receive(snapshot)
        f.auto.setEnabled(true, for: f.key)
        let manual = try XCTUnwrap(router.claimAction(for: "codex", binding: binding))
        let expiry = f.credits[0].expiry
        var pending: Task<TimeInterval?, Never>?
        f.afterList = { [unowned f] in
            pending = Task { await f.auto.check(service: router.automaticService(for:binding:)) }
        }
        let result = await manual(expiry, UUID().uuidString)
        XCTAssertEqual(result, .success)
        _ = await pending?.value
        _ = await f.auto.check(service: router.automaticService(for:binding:))
        XCTAssertEqual(f.http.requests.map(\.method), ["GET", "POST"])
        f.afterList = nil
    }

    func testOptingInAfterManualUseCannotSpendAnotherCreditWithTheSameExpiry() async throws {
        let f = try fixture(seconds: 120)
        let (router, binding) = try router(for: f)
        let manual = try XCTUnwrap(router.claimAction(for: "codex", binding: binding))
        let expiry = f.credits[0].expiry
        let result = await manual(expiry, UUID().uuidString)
        XCTAssertEqual(result, .success)
        f.credits = [.init(id: "other", expiry: expiry)]
        f.auto = f.makeAuto()
        f.enable()
        await f.check()
        XCTAssertEqual(f.http.requests.map(\.method), ["GET", "POST"])
    }

    func testDisablingDuringRetryAndRepeatedServerErrorsStopAtTheAttemptLimit() async throws {
        for disable in [true, false] {
            let f = try fixture()
            f.enable()
            f.statusCode = 503
            if disable {
                f.afterWait = { [unowned f] in f.auto.setEnabled(false, for: f.key) }
            }
            await f.check()
            await f.check()
            XCTAssertEqual(f.waits, 1)
            XCTAssertEqual(f.posts, disable ? 1 : 2)
            XCTAssertEqual(f.auto.result(for: f.key), .failed)
        }
    }

    func testOnlyDedicatedIdentifiedCreditsCanBeScheduledAndIDsStayOutOfCache() throws {
        let f = try fixture()
        let body = #"""
            {"available_count": 3,"credits":[
                {"id":"target-secret","status":"available","expires_at":1800000300},
                {"id":"spent","status":"consumed","expires_at":1800000100},
                {"id":"unknown","status":"available"},
                {"id":"","status":"available","expires_at":1800000100}
            ]}
            """#
        let response = HTTPResponse(statusCode: 200, headers: [:], body: Data(body.utf8))
        let mapped = try CodexUsageMapper.mapUsageResponse(response, resetCredits: response, now: f.now)
        XCTAssertEqual(mapped.resetCredits, [.init(id: "target-secret", expiry: f.now.addingTimeInterval(300))])
        var snapshot = f.snapshot()
        snapshot.codexResetCredits = mapped.resetCredits
        let cached = try JSONEncoder().encode(snapshot)
        XCTAssertFalse(String(decoding: cached, as: UTF8.self).contains("target-secret"))
        let restored = try JSONDecoder().decode(ProviderSnapshot.self, from: cached)
        XCTAssertTrue(restored.codexResetCredits.isEmpty)
        f.auto.receive(restored)
        XCTAssertNil(f.auto.accountKey(for: "codex"))
        let embedded = try XCTUnwrap(ProviderParse.jsonObject(response.body))
        let fallback = CodexUsageMapper.readResetCredits(
            body: ["rate_limit_reset_credits": embedded],
            resetCredits: nil
        )
        XCTAssertEqual(fallback?.targets, [])
        for count in [0, 1, 4] {
            var invalid = embedded
            invalid["available_count"] = count
            let data = try JSONSerialization.data(withJSONObject: invalid)
            let result = CodexUsageMapper.readResetCredits(
                body: [:],
                resetCredits: HTTPResponse(statusCode: 200, headers: [:], body: data),
                now: f.now
            )
            XCTAssertEqual(result?.targets, [])
        }
    }

    func testDefaultOffThenSchedulesAtExactlyFiveMinutesAndRechecksWithoutApproval() async throws {
        let f = try fixture(seconds: 301)
        f.auto.receive(f.snapshot())
        let off = await f.check()
        XCTAssertNil(off)
        XCTAssertFalse(f.auto.isEnabled(for: f.key))
        f.auto.setEnabled(true, for: f.key)
        let delay = await f.check()
        XCTAssertEqual(delay, 1)
        XCTAssertTrue(f.http.requests.isEmpty)
        f.now.addTimeInterval(1)
        await f.check()
        XCTAssertEqual(f.http.requests.map(\.method), ["GET", "POST"])
        XCTAssertEqual(f.reads, [false, false, false])
        XCTAssertEqual(f.refreshes, 1)
        XCTAssertEqual(f.auto.result(for: f.key), .success)
        XCTAssertTrue(f.makeAuto().isEnabled(for: f.key))
        f.auto.setEnabled(false, for: f.key)
        XCTAssertFalse(f.makeAuto().isEnabled(for: f.key))
    }

    func testWakeInsideWindowAndExpiryBeforeOrDuringRecheck() async throws {
        for remaining in [0, -1, 1] {
            let f = try fixture(seconds: Double(remaining))
            f.enable()
            await f.check()
            XCTAssertEqual(f.posts, remaining > 0 ? 1 : 0)
        }
        let f = try fixture(seconds: 60)
        f.enable()
        f.beforeRecheck = { [unowned f] in f.now.addTimeInterval(60) }
        await f.check()
        XCTAssertEqual(f.posts, 0)
    }

    func testDuplicateCardsAndRelaunchCannotSpendAnotherCreditWithSameExpiry() async throws {
        let f = try fixture()
        let expiry = f.credits[0].expiry
        f.credits.append(.init(id: "another", expiry: expiry))
        f.credits.append(.init(id: "later", expiry: expiry.addingTimeInterval(3600)))
        f.enable()
        f.auto.receive(f.snapshot(card: "codex@other"))
        await f.check()
        let post = try XCTUnwrap(f.http.requests.last?.body)
        XCTAssertEqual(ProviderParse.jsonObject(post)?["credit_id"] as? String, "another")
        f.credits.remove(at: 1)
        f.auto.receive(f.snapshot())
        let delay = await f.check()
        XCTAssertEqual(delay, 3600)
        f.auto = f.makeAuto()
        f.auto.receive(f.snapshot())
        let relaunched = await f.check()
        XCTAssertEqual(relaunched, 3600)
        XCTAssertEqual(f.posts, 1)
    }

    func testMissingOrReplacedCreditNeverFallsThroughToAnotherOne() async throws {
        for replacement in ["different", "expiring"] {
            let f = try fixture()
            f.enable()
            let expiry = f.credits[0].expiry
            f.credits = [.init(id: replacement, expiry: expiry.addingTimeInterval(replacement == "expiring" ? 0.1 : 0))]
            await f.check()
            await f.check()
            XCTAssertEqual(f.posts, 0)
            XCTAssertEqual(f.auto.result(for: f.key), .noCredit)
        }
    }

    func testAccountReplacementDisableAndInvalidationStopQueuedClaims() async throws {
        for change in 0...4 {
            let f = try fixture()
            f.enable()
            f.afterList = { [unowned f] in
                switch change {
                case 0: f.auth = Fixture.login(subject: "bob")
                case 1: f.auto.setEnabled(false, for: f.key)
                case 2: f.auto.invalidate(["codex"])
                case 3: f.enabled = false
                default: f.auto.willSubmit(f.binding, expiry: f.credits[0].expiry)
                }
            }
            await f.check()
            XCTAssertEqual(f.posts, 0)
        }
    }

    func testOptInDoesNotFollowCardToAnotherUserInSharedWorkspace() async throws {
        let f = try fixture()
        f.enable()
        var other = f.snapshot()
        let binding = try XCTUnwrap(CodexResetClaimBinding(authState: Fixture.login(subject: "bob")))
        other.liveQuotaAccountKey = binding.verifiedAccountKey
        other.codexResetClaimBinding = binding
        f.auto.receive(other)
        XCTAssertFalse(f.auto.isEnabled(for: try XCTUnwrap(binding.verifiedAccountKey)))
        await f.check()
        XCTAssertTrue(f.http.requests.isEmpty)
    }

    func testNothingToResetAndRejectionDoNotLoop() async throws {
        for status in [200, 403, 429] {
            let f = try fixture()
            f.outcome = "nothing_to_reset"
            f.statusCode = status
            f.enable()
            await f.check()
            f.auto.receive(f.snapshot())
            await f.check()
            XCTAssertEqual(f.posts, 1)
            XCTAssertEqual(f.waits, 0)
            XCTAssertEqual(f.auto.result(for: f.key), status == 200 ? .nothingToReset : .failed)
        }
    }

    func testLostResponseRetriesOnlyTheOriginalRequestOnceBeforeExpiry() async throws {
        let f = try fixture()
        f.enable()
        f.loseFirstResponse = true
        f.outcome = "already_redeemed"
        await f.check()
        await f.check()
        let posts = f.http.requests.filter { $0.method == "POST" }
        XCTAssertEqual(posts.count, 2)
        XCTAssertEqual(f.http.requests.map(\.method), ["GET", "POST", "GET", "POST", "GET"])
        XCTAssertEqual(posts.first?.body, posts.last?.body)
        XCTAssertEqual(f.waits, 1)
        XCTAssertEqual(f.auto.result(for: f.key), .success)
        let late = try fixture(seconds: 17)
        late.enable()
        late.statusCode = 503
        late.afterWait = { [unowned late] in late.now.addTimeInterval(3) }
        await late.check()
        XCTAssertEqual(late.posts, 1)
        XCTAssertEqual(late.waits, 1)
    }

    func testUnconfirmedUseBlocksOtherExpiriesAcrossRelaunchUntilExplicitReenable() async throws {
        let f = try fixture(seconds: 100)
        f.credits.append(.init(id: "spare", expiry: f.now.addingTimeInterval(170)))
        f.loseFirstResponse = true
        f.afterWait = { [unowned f] in f.credits.removeFirst() }
        f.enable()
        await f.check()
        XCTAssertEqual(f.http.requests.map(\.method), ["GET", "POST", "GET"])
        XCTAssertEqual(f.auto.result(for: f.key), .failed)
        XCTAssertTrue(f.auto.isPaused(for: f.key))
        f.auto = f.makeAuto()
        f.auto.receive(f.snapshot())
        await f.check()
        XCTAssertTrue(f.auto.isPaused(for: f.key))
        XCTAssertEqual(f.posts, 1)
        f.auto.setEnabled(false, for: f.key)
        f.auto.setEnabled(true, for: f.key)
        await f.check()
        XCTAssertEqual(f.posts, 2)
        XCTAssertFalse(f.auto.isPaused(for: f.key))
        XCTAssertEqual(f.auto.result(for: f.key), .success)
    }

    func testReplayStillListedDoesNotConfirmUseOrSpendAnotherCredit() async throws {
        let f = try fixture(seconds: 90)
        f.credits.append(.init(id: "second", expiry: f.now.addingTimeInterval(100)))
        f.keepReplayedCredit = true
        f.outcome = "already_redeemed"
        f.enable()
        await f.check()
        await f.check()
        XCTAssertEqual(f.http.requests.map(\.method), ["GET", "POST", "GET"])
        XCTAssertTrue(f.auto.isPaused(for: f.key))
        XCTAssertEqual(f.auto.result(for: f.key), .failed)
    }

    func testChangingAccountOrSourceBeforeReplaySendsNoFurtherRequests() async throws {
        for moveSource in [false, true] {
            let f = try fixture()
            f.loseFirstResponse = true
            f.afterWait = { [unowned f] in
                if moveSource {
                    f.auth.source = .accountSnapshot(profileID: "other")
                } else {
                    f.auth = Fixture.login(subject: "bob")
                }
            }
            f.enable()
            await f.check()
            XCTAssertEqual(f.http.requests.map(\.method), ["GET", "POST"])
            XCTAssertTrue(f.auto.isPaused(for: f.key))
        }
    }

    func testUnsupportedOrUnverifiedStatusIsSkippedAtSchedulingAndRecheck() throws {
        let f = try fixture()
        let credit = f.credits[0]
        for flag in [false, "no", NSNull(), 1, nil] as [Any?] {
            var row: [String: Any] = ["id": credit.id, "expires_at": credit.expiry.timeIntervalSince1970]
            if let flag {
                row["status"] = "available"
                row["is_supported_by_plan"] = flag
            }
            let body: [String: Any] = ["available_count": 1, "credits": [row]]
            let response = HTTPResponse(
                statusCode: 200,
                headers: [:],
                body: try JSONSerialization.data(withJSONObject: body)
            )
            let reading = CodexUsageMapper.readResetCredits(body: [:], resetCredits: response, now: f.now)
            XCTAssertEqual(reading?.targets, [])
            XCTAssertEqual(
                CodexResetClaimService.creditSelection(
                    in: body,
                    expiringAt: credit.expiry,
                    now: f.now,
                    creditID: credit.id
                ),
                .unknown
            )
        }
    }
}
