import XCTest

@testable import Egasu

@MainActor
final class CodexAutoResetAccountTests: XCTestCase {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private struct Account {
        let card: String
        let workspace: String
        let token: String
        let binding: CodexResetClaimBinding
        let key: String
        let provider: CodexProvider
        let snapshot: ProviderSnapshot
        let http: RoutingHTTPClient
    }

    private func scheduler() -> CodexAutoReset {
        let suite = "EgasuTests.AutoResetAccounts.\(UUID())"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        return CodexAutoReset(
            defaults: UserDefaults(suiteName: suite)!,
            now: { Self.now },
            isCardEnabled: { _ in true }
        )
    }

    private func token(subject: String, workspace: String, user: String, topLevel: String? = nil) throws -> String {
        var payload: [String: Any] = [
            "sub": subject,
            "https://api.openai.com/auth": ["chatgpt_account_id": workspace, "chatgpt_user_id": user],
        ]
        payload["chatgpt_account_id"] = topLevel
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        return "header.\(data.base64EncodedString()).signature"
    }

    private func account(
        subject: String,
        workspace: String,
        profileID: String? = nil,
        response: String = "reset"
    ) throws -> Account {
        let now = Self.now
        let token = try token(subject: subject, workspace: workspace, user: subject)
        let auth = CodexAuth(tokens: CodexTokens(accessToken: token, accountID: workspace))
        let json = String(decoding: try JSONEncoder().encode(auth), as: UTF8.self)
        let keychain = ServiceKeychain(values: [CodexAuthStore.keychainService: "unrelated"])
        let card: String
        let scope: CodexCredentialScope
        let source: CodexAuthState.Source
        if let profileID {
            card = AccountUsageCardPlanner.cardID(family: "codex", profileID: profileID)
            scope = .accountSnapshot(profileID: profileID)
            source = .accountSnapshot(profileID: profileID)
            let profile = AccountProfile(
                id: profileID,
                family: "codex",
                label: profileID,
                identityKey: workspace,
                createdAt: now
            )
            try AccountCredentialVault(keychain: keychain).save(
                .init(credential: json, claudeOAuthAccount: nil),
                profile: profile
            )
        } else {
            card = "codex"
            scope = .home(path: "/fixture/shared")
            source = .file(path: "/fixture/shared/auth.json")
        }
        let binding = try XCTUnwrap(CodexResetClaimBinding(authState: .init(auth: auth, source: source)))
        let key = try XCTUnwrap(binding.verifiedAccountKey)
        let expiry = now.addingTimeInterval(120)
        let credit = "credit-\(card)"
        let http = RoutingHTTPClient { request in
            let body: [String: Any]
            if request.method == "GET" {
                body = [
                    "available_count": 1,
                    "credits": [
                        [
                            "id": credit, "status": "available", "is_supported_by_plan": true,
                            "expires_at": expiry.timeIntervalSince1970,
                        ] as [String: Any]
                    ],
                ]
            } else {
                body = ["code": response]
            }
            return HTTPResponse(statusCode: 200, headers: [:], body: try JSONSerialization.data(withJSONObject: body))
        }
        let provider = CodexProvider(
            provider: CodexProvider.makeProvider(id: card),
            authStore: CodexAuthStore(
                environment: FakeEnvironment([:]),
                files: FakeFiles(["/fixture/shared/auth.json": profileID == nil ? json : "unrelated"]),
                keychain: keychain,
                scope: scope,
                now: { now }
            ),
            usageClient: CodexUsageClient(http: http)
        )
        var snapshot = ProviderSnapshot(providerID: card, displayName: "Codex", lines: [])
        snapshot.liveQuotaObservedAt = now
        snapshot.liveQuotaAccountKey = key
        snapshot.codexResetClaimBinding = binding
        snapshot.codexSwitchIdentity = workspace
        snapshot.codexResetCredits = [.init(id: credit, expiry: expiry)]
        return Account(
            card: card,
            workspace: workspace,
            token: token,
            binding: binding,
            key: key,
            provider: provider,
            snapshot: snapshot,
            http: http
        )
    }

    private func assertRequests(for account: Account) throws {
        let requests = account.http.requests
        XCTAssertEqual(requests.map(\.method), ["GET", "POST"])
        for request in requests {
            XCTAssertEqual(request.headers["Authorization"], "Bearer \(account.token)")
            XCTAssertEqual(request.headers["ChatGPT-Account-Id"], account.workspace)
        }
        let body = try XCTUnwrap(requests.last?.body)
        XCTAssertEqual(ProviderParse.jsonObject(body)?["credit_id"] as? String, "credit-\(account.card)")
    }

    func testNamedProfileMustMatchTheLiveUserAndWorkspaceBeforeConsent() throws {
        let saved = try account(subject: "alice", workspace: "team")
        let profile = AccountProfile(
            id: "selected",
            family: "codex",
            label: "Alice",
            identityKey: saved.workspace,
            createdAt: Self.now
        )
        let keychain = ServiceKeychain()
        let auth = CodexAuth(tokens: CodexTokens(accessToken: saved.token, accountID: saved.workspace))
        let credential = String(decoding: try JSONEncoder().encode(auth), as: UTF8.self)
        try AccountCredentialVault(keychain: keychain).save(
            .init(credential: credential, claudeOAuthAccount: nil),
            profile: profile
        )
        let state = AccountSignInProbe(keychain: keychain).state(for: profile, isSelected: true)
        let auto = scheduler()
        auto.receive(saved.snapshot)
        XCTAssertEqual(auto.accountKey(for: saved.card, profile: profile, signInState: state), saved.key)
        XCTAssertNil(auto.accountKey(for: saved.card, profile: profile, signInState: .needsSignIn))
        XCTAssertNil(auto.accountKey(for: saved.card, profile: profile))

        let registered = try account(subject: "alice", workspace: "team", profileID: profile.id)
        auto.receive(registered.snapshot)
        XCTAssertEqual(auto.accountKey(for: registered.card, profile: profile, signInState: state), saved.key)
        let otherProfile = try account(subject: "alice", workspace: "team", profileID: "different")
        auto.receive(otherProfile.snapshot)
        XCTAssertNil(auto.accountKey(for: otherProfile.card, profile: profile, signInState: state))

        for other in [
            try account(subject: "bob", workspace: "team"),
            try account(subject: "alice", workspace: "personal"),
        ] {
            var snapshot = other.snapshot
            let tokens = CodexTokens(accessToken: other.token, accountID: other.workspace)
            snapshot.codexResetClaimBinding = CodexResetClaimBinding(
                authState: .init(auth: CodexAuth(tokens: tokens), source: .keychain)
            )
            auto.receive(snapshot)
            XCTAssertEqual(auto.accountKey(for: other.card), other.key)
            XCTAssertNil(auto.accountKey(for: other.card, profile: profile, signInState: state))
        }
    }

    func testSameExpiryUsesOnlyOptedInUsersAndWorkspacesWhileFirstRefreshIsWaiting() async throws {
        let shared = try account(subject: "alice", workspace: "team")
        let saved = try account(subject: "bob", workspace: "team", profileID: "other-user")
        let off = try account(subject: "alice", workspace: "personal", profileID: "other-workspace")
        let all = [shared, saved, off]
        let auto = scheduler()
        let firstStarted = expectation(description: "공유 홈 계정 후속 조회")
        let secondFinished = expectation(description: "다른 사용자도 처리")
        let (stream, resume) = AsyncStream.makeStream(of: Void.self)
        let router = CodexResetClaimRouter(
            providers: all.map(\.provider),
            identityKeys: Dictionary(uniqueKeysWithValues: all.map { ($0.card, $0.workspace) })
        ) { card, binding in
            if card == shared.card {
                XCTAssertEqual(binding, shared.binding)
                firstStarted.fulfill()
                for await _ in stream { break }
            } else {
                XCTAssertEqual(card, saved.card)
                XCTAssertEqual(binding, saved.binding)
                secondFinished.fulfill()
            }
        }
        router.autoReset = auto
        for item in all { auto.receive(item.snapshot) }
        auto.setEnabled(true, for: shared.key)
        let task = Task { await auto.run(router: router) }
        defer {
            resume.finish()
            task.cancel()
        }
        await fulfillment(of: [firstStarted], timeout: 3)
        XCTAssertTrue(auto.isClaiming(shared.binding))
        XCTAssertFalse(auto.isClaiming(saved.binding))
        XCTAssertTrue(saved.http.requests.isEmpty)
        auto.setEnabled(true, for: saved.key)
        await fulfillment(of: [secondFinished], timeout: 3)
        resume.finish()
        task.cancel()
        await task.value
        try assertRequests(for: shared)
        try assertRequests(for: saved)
        XCTAssertTrue(off.http.requests.isEmpty)
        XCTAssertFalse(auto.isEnabled(for: off.key))
    }

    func testUncertainResultAndUnavailableRouteDoNotBlockOtherWorkspace() async throws {
        let first = try account(subject: "alice", workspace: "team", response: "unknown")
        let second = try account(subject: "alice", workspace: "personal", profileID: "saved")
        let stale = try account(subject: "bob", workspace: "other", profileID: "absent")
        let auto = scheduler()
        let router = CodexResetClaimRouter(
            providers: [first.provider, second.provider],
            identityKeys: [first.card: first.workspace, second.card: second.workspace],
            refreshAfterClaim: { _, _ in }
        )
        for item in [first, second, stale] {
            auto.receive(item.snapshot)
            auto.setEnabled(true, for: item.key)
        }
        for _ in 0..<3 { _ = await auto.check(service: router.automaticService(for:binding:)) }
        try assertRequests(for: first)
        try assertRequests(for: second)
        XCTAssertTrue(auto.isPaused(for: first.key))
        XCTAssertFalse(auto.isPaused(for: second.key))
        XCTAssertEqual(auto.result(for: second.key), .success)
        XCTAssertTrue(stale.http.requests.isEmpty)
    }

    func testCatalogProfileAndWorkspaceMustMatchBeforeReadingCredentials() async throws {
        let saved = try account(subject: "alice", workspace: "team", profileID: "saved")
        let other = try account(subject: "alice", workspace: "team", profileID: "other")
        let auto = scheduler()
        let router = CodexResetClaimRouter(
            providers: [saved.provider],
            identityKeys: [saved.card: "different"],
            refreshAfterClaim: { _, _ in }
        )
        auto.receive(saved.snapshot)
        auto.setEnabled(true, for: saved.key)
        _ = await auto.check(service: router.automaticService(for:binding:))
        XCTAssertTrue(saved.http.requests.isEmpty)
        router.reconfigure(providers: [saved.provider], identityKeys: [saved.card: "team"])
        XCTAssertNil(router.automaticService(for: saved.card, binding: other.binding))
        _ = await auto.check(service: router.automaticService(for:binding:))
        try assertRequests(for: saved)
    }

    func testCatalogRefreshWhileQueuedRechecksSameProfileWithNewService() async throws {
        let saved = try account(subject: "alice", workspace: "team", profileID: "saved")
        let auto = scheduler()
        let identities = [saved.card: saved.workspace]
        let router = CodexResetClaimRouter(
            providers: [saved.provider],
            identityKeys: identities,
            refreshAfterClaim: { _, _ in }
        )
        auto.receive(saved.snapshot)
        auto.setEnabled(true, for: saved.key)
        _ = await auto.check(
            service: router.automaticService(for:binding:),
            launch: { operation in
                router.reconfigure(providers: [saved.provider], identityKeys: identities)
                await operation()
            }
        )
        XCTAssertTrue(saved.http.requests.isEmpty)
        XCTAssertFalse(auto.isPaused(for: saved.key))
        _ = await auto.check(service: router.automaticService(for:binding:))
        try assertRequests(for: saved)
    }

    func testInventoryArrivalTimeExcludesExpiredCreditWithoutDroppingUsableTarget() throws {
        let body = #"""
            {"available_count":1,"credits":[
                {"id":"expired","expires_at":1800000001,"status":"available"},
                {"id":"active","expires_at":1800000100,"status":"available"}
            ]}
            """#
        let response = HTTPResponse(statusCode: 200, headers: [:], body: Data(body.utf8))
        let usage = try CodexUsageMapper.mapUsageResponse(
            response,
            resetCredits: response,
            resetCreditsObservedAt: Self.now.addingTimeInterval(2),
            now: Self.now
        )
        XCTAssertEqual(usage.resetCredits, [.init(id: "active", expiry: Self.now.addingTimeInterval(100))])
    }

    func testNoAutomaticUseWithMissingHeaderConflictingTokenClaimsOrWrongCardWorkspace() throws {
        let account = try account(subject: "alice", workspace: "team")
        let auto = scheduler()
        var snapshot = account.snapshot
        snapshot.codexSwitchIdentity = "personal"
        auto.receive(snapshot)
        XCTAssertNil(auto.accountKey(for: account.card))
        for header in [nil, "", " team", "team\n"] as [String?] {
            let auth = CodexAuth(tokens: CodexTokens(accessToken: account.token, accountID: header))
            let binding = try XCTUnwrap(CodexResetClaimBinding(authState: .init(auth: auth, source: .keychain)))
            XCTAssertNil(binding.automaticWorkspaceID)
            snapshot = account.snapshot
            snapshot.codexResetClaimBinding = binding
            auto.receive(snapshot)
            XCTAssertNil(auto.accountKey(for: account.card))
        }
        let otherUser = try token(subject: "alice", workspace: "team", user: "bob")
        let otherWorkspace = try token(subject: "alice", workspace: "team", user: "alice", topLevel: "personal")
        for idToken in [otherUser, otherWorkspace] {
            let tokens = CodexTokens(accessToken: account.token, idToken: idToken, accountID: "team")
            XCTAssertNil(CodexResetClaimBinding(authState: .init(auth: CodexAuth(tokens: tokens), source: .keychain)))
        }
    }
}
