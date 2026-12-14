import Foundation

@MainActor
final class CodexProvider: ProviderRuntime {
    /// 기본 카드의 identity. 추가 계정 카드는 `@` suffix id와 계정 기반 display name만 주입, runtime은 동일. (`ClaudeProvider.makeProvider` mirror.)
    static func makeProvider(id: String = "codex", displayName: String = "Codex") -> Provider {
        Provider(
            id: id,
            displayName: displayName,
            icon: .providerMark("codex"),
            links: [
                .init(label: "Status", url: "https://status.openai.com/"),
                .init(label: "Dashboard", url: "https://chatgpt.com/codex/settings/usage"),
            ]
        )
    }

    let provider: Provider
    let authStore: CodexAuthStore
    let usageClient: CodexUsageClient
    let logUsageScanner: CodexLogUsageScanner
    let includeSharedUsage: Bool
    let now: @Sendable () -> Date
    let pricing: @Sendable () async -> ModelPricing
    /// 미완료 재로그인의 관리 계정은 회전만 보류하며 유효 토큰 조회는 유지.
    let allowsCredentialRefresh: () throws -> Bool

    init(
        provider: Provider = CodexProvider.makeProvider(),
        authStore: CodexAuthStore = CodexAuthStore(),
        usageClient: CodexUsageClient = CodexUsageClient(),
        logUsageScanner: CodexLogUsageScanner = CodexLogUsageScanner(),
        includeSharedUsage: Bool = true,
        now: @escaping @Sendable () -> Date = Date.init,
        pricing: @escaping @Sendable () async -> ModelPricing = { await ModelPricingStore.shared.current() },
        allowsCredentialRefresh: @escaping () throws -> Bool = { true }
    ) {
        self.provider = provider
        self.authStore = authStore
        self.usageClient = usageClient
        self.logUsageScanner = logUsageScanner
        self.includeSharedUsage = includeSharedUsage
        self.now = now
        self.pricing = pricing
        self.allowsCredentialRefresh = allowsCredentialRefresh
    }

    var widgetDescriptors: [WidgetDescriptor] {
        [
            .percent(id: "\(provider.id).session", provider: provider, title: "Session")
                .exportingLimit("session", unit: "percent"),
            .percent(id: "\(provider.id).weekly", provider: provider, title: "Weekly")
                .supportingSoftLimit(.weekly)
                .exportingLimit("weekly", unit: "percent"),
            .percent(id: "\(provider.id).monthly", provider: provider, title: "Monthly")
                .supportingSoftLimit(.monthly)
                .exportingLimit("monthly", unit: "percent"),
            .boundedCount(
                id: "\(provider.id).individualCredits",
                provider: provider,
                title: "Individual Credits",
                limit: 1,
                suffix: "credits"
            )
            .exportingLimit("individualCredits", unit: "credits"),
            .usageTrend(provider: provider)
                .exportingHistory(
                    scope: .machineLocal,
                    estimatedCost: true,
                    sourceNote: includeSharedUsage
                        ? "From your Codex logs and local tools (estimated)"
                        : "From your Codex logs (estimated)"
                ),
            .forecast(id: "\(provider.id).resetWatch", provider: provider, title: "Reset Watch"),
            .values(
                id: "\(provider.id).rateLimitResets",
                provider: provider,
                title: "Rate Limit Resets",
                metricLabel: "Rate Limit Resets",
                traySuffix: "resets",
                showsResetExpiries: true
            )
            .exportingLimit(
                "rateLimitResets",
                kind: .balance,
                unit: "resets",
                source: .value(kind: .count, label: "available")
            ),
            // 기본 계정 한도와 별도로 보고되는 Spark 모델 한도.
            .percent(id: "\(provider.id).spark", provider: provider, title: "Spark")
                .exportingLimit("spark", unit: "percent"),
            .percent(id: "\(provider.id).sparkWeekly", provider: provider, title: "Spark Weekly")
                .supportingSoftLimit(.weekly)
                .exportingLimit("sparkWeekly", unit: "percent"),
            .percent(id: "\(provider.id).sparkMonthly", provider: provider, title: "Spark Monthly")
                .supportingSoftLimit(.monthly)
                .exportingLimit("sparkMonthly", unit: "percent"),
            .combined(id: "\(provider.id).credits", provider: provider, title: "Extra Usage", metricLabel: "Credits")
                .exportingLimit(
                    "credits",
                    kind: .balance,
                    unit: "credits",
                    source: .value(kind: .count, label: "credits")
                )
                .exportingLimit("creditValue", kind: .balance, unit: "usd", source: .value(kind: .dollars)),
        ] + WidgetDescriptor.spendTiles(provider: provider)
    }

    func hasLocalCredentials() async -> Bool {
        if case .accountSnapshot(let profileID) = authStore.scope {
            // 등록 계정은 Keychain 접근 상태가 불확실해도 감지 대상 유지. 실제 조회에서 접근 실패 안내.
            return await loadOffMainActor { [authStore] in
                authStore.keychain.genericPasswordExists(
                    service: AccountCredentialVault.service(family: "codex", profileID: profileID)
                ) != false
            }
        }
        // `refresh()`와 동일한 source 순서(auth.json 후보 → keychain), usable access token만 인정 — API-key-only auth.json은 usage API 사용 불가.
        let fileCandidates = await loadOffMainActor { [authStore] in authStore.loadAuthCandidates() }
        if fileCandidates.contains(where: \.hasUsableAccessToken) {
            return true
        }
        let keychain = await loadOffMainActor { [authStore] in authStore.loadKeychainAuth() }
        return keychain?.hasUsableAccessToken == true
    }

    private var refreshIsDegraded = false
    private var sharedCredentialWarning: String?
    private var sharedCredentialWarningPresentation: LocalizedMessage?
    private let operationGate = CodexProviderOperationGate()
    private(set) var usageTimerObservations: [UsageTimerObservation] = []
    var weeklyTimerObservation: UsageTimerObservation? {
        usageTimerObservations.first { $0.timerID == "codex.default.weekly" }
    }
    private var weeklyTimerCredentialSelection: CodexWeeklyTimerCredentialSelection?

    /// 조회와 타이머 준비를 직렬화해 토큰 교체와 실행용 관측이 서로 덮어쓰지 않도록 보호.
    func refresh() async -> ProviderSnapshot {
        guard await operationGate.acquire() else {
            return ProviderSnapshot.error(provider: provider, error: CancellationError())
        }
        defer { operationGate.release() }
        refreshIsDegraded = false
        sharedCredentialWarning = nil
        sharedCredentialWarningPresentation = nil
        usageTimerObservations = []
        weeklyTimerCredentialSelection = nil
        do {
            return try await withAuthCandidates { try await self.probe(authState: $0) }
        } catch {
            usageTimerObservations = []
            return ProviderSnapshot.error(provider: provider, error: error)
        }
    }

    /// 직전 조회의 인증 출처가 있으면 재검증하고, 지정 계정의 최신 한도로 실행 세션 구성.
    func prepareWeeklyTimerSession(
        expectedAccountKey: String,
        timerID: String = "codex.default.weekly"
    ) async throws -> CodexWeeklyTimerSession {
        guard await operationGate.acquire() else { throw CancellationError() }
        defer { operationGate.release() }
        try UsageTimerReadContext.check()
        usageTimerObservations = []
        do {
            if let selection = weeklyTimerCredentialSelection {
                guard selection.accountKey == expectedAccountKey else {
                    throw CodexWeeklyTimerProviderError.accountChanged
                }
                try await validatePrecedingSources(selection)
                guard let state = try await reloadLiveAuth(source: selection.source) else {
                    throw CodexWeeklyTimerProviderError.credentialsChanged
                }
                return try await prepareWeeklyTimerSession(
                    state: state,
                    expectedAccountKey: expectedAccountKey,
                    timerID: timerID
                )
            }
            return try await withAuthCandidates {
                try await self.prepareWeeklyTimerSession(
                    state: $0,
                    expectedAccountKey: expectedAccountKey,
                    timerID: timerID
                )
            }
        } catch {
            usageTimerObservations = []
            throw error
        }
    }

    func verifyWeeklyTimer(expectedAccountKey: String) async throws -> UsageTimerObservation {
        try await prepareWeeklyTimerSession(expectedAccountKey: expectedAccountKey).observation
    }

    /// 전송 직전 인증 출처·계정·토큰 유효 기간을 재확인. 준비 이후 로그인 교체 시 실행 차단.
    func validateWeeklyTimerSession(_ session: CodexWeeklyTimerSession) async throws {
        guard await operationGate.acquire() else { throw CancellationError() }
        defer { operationGate.release() }
        if let selection = weeklyTimerCredentialSelection { try await validatePrecedingSources(selection) }
        guard try await reloadLiveAuth(source: session.authState.source) == session.authState else {
            throw CodexWeeklyTimerProviderError.credentialsChanged
        }
        try validateTimerIdentity(session.authState.auth, expectedAccountKey: session.observation.accountKey)
        guard let token = session.authState.auth.tokens?.accessToken,
            let expiresAt = authStore.accessTokenExpiresAt(token),
            expiresAt.timeIntervalSince(now()) > 60
        else { throw CodexAuthError.tokenExpired }
    }

    func persistUpdatedWeeklyTimerAuth(_ auth: CodexAuth, original: CodexAuthState) async throws {
        guard await operationGate.acquire() else { throw CancellationError() }
        defer { operationGate.release() }
        guard let expected = CodexWeeklyTimerIdentity.accountKey(for: original.auth),
            CodexWeeklyTimerIdentity.accountKey(for: auth) == expected
        else {
            throw CodexWeeklyTimerProviderError.accountChanged
        }
        var updated = original
        updated.auth = auth
        try await saveTimerAuth(updated, replacing: original)
    }

    /// 대체 가능한 인증 실패에만 다음 출처 시도. 통신 실패나 다른 계정의 인증은 그대로 오류 전달.
    private func withAuthCandidates<T>(_ operation: (CodexAuthState) async throws -> T) async throws -> T {
        let allowInteraction = ProviderRefreshContext.isManual
        let fileCandidates = try await loadOffMainActor { [authStore] in
            try authStore.loadAuthCandidates(allowInteraction: allowInteraction)
        }
        var lastFallbackError: Error?

        for candidate in fileCandidates {
            do {
                let result = try await operation(candidate)
                rememberWeeklyTimerSelection(source: candidate.source, fileCandidates: fileCandidates)
                return result
            } catch let error as CodexAuthError where error.allowsAuthFallback {
                lastFallbackError = error
                continue
            }
        }

        let isResetClaim = ProviderRefreshContext.isResetClaim
        if let keychainCandidate = try await loadOffMainActor({ [authStore] in
            if isResetClaim { return try authStore.loadKeychainAuth(allowInteraction: false) }
            return authStore.loadKeychainAuth()
        }) {
            let result = try await operation(keychainCandidate)
            rememberWeeklyTimerSelection(source: keychainCandidate.source, fileCandidates: fileCandidates)
            return result
        }

        throw lastFallbackError ?? CodexAuthError.notLoggedIn
    }

    private func prepareWeeklyTimerSession(
        state: CodexAuthState,
        expectedAccountKey: String,
        timerID: String
    ) async throws -> CodexWeeklyTimerSession {
        let quota = try await fetchQuota(authState: state, expectedAccountKey: expectedAccountKey)
        guard let observation = usageTimerObservations.first(where: { $0.timerID == timerID }) else {
            throw CodexWeeklyTimerProviderError.weeklyQuotaUnavailable
        }
        guard let token = quota.authState.auth.tokens?.accessToken,
            let expiresAt = authStore.accessTokenExpiresAt(token),
            expiresAt.timeIntervalSince(now()) > 60
        else { throw CodexAuthError.tokenExpired }
        return CodexWeeklyTimerSession(observation: observation, authState: quota.authState, authStore: authStore)
    }

    private func rememberWeeklyTimerSelection(source: CodexAuthState.Source, fileCandidates: [CodexAuthState]) {
        guard let observation = usageTimerObservations.first else { return }
        let preceding = authStore.authPaths().map { CodexAuthState.Source.file(path: $0) }.prefix { $0 != source }
        weeklyTimerCredentialSelection = CodexWeeklyTimerCredentialSelection(
            accountKey: observation.accountKey,
            source: source,
            precedingSources: preceding.map { source in
                .init(
                    source: source,
                    generation: fileCandidates.first { $0.source == source }
                        .flatMap { CodexWeeklyTimerIdentity.generationFingerprint(for: $0.auth) }
                )
            }
        )
    }

    private func validatePrecedingSources(_ selection: CodexWeeklyTimerCredentialSelection) async throws {
        for previous in selection.precedingSources {
            let current = try await reloadLiveAuth(source: previous.source)
            guard
                current.flatMap({ CodexWeeklyTimerIdentity.generationFingerprint(for: $0.auth) }) == previous.generation
            else {
                throw CodexWeeklyTimerProviderError.credentialsChanged
            }
        }
    }

    private func fetchQuota(
        authState initialState: CodexAuthState,
        expectedAccountKey: String? = nil
    ) async throws -> (response: HTTPResponse, authState: CodexAuthState, observedAt: Date) {
        var authState = initialState
        try validateTimerIdentity(authState.auth, expectedAccountKey: expectedAccountKey)
        guard var accessToken = authState.auth.tokens?.accessToken, !accessToken.isEmpty else {
            if authState.auth.apiKey?.isEmpty == false {
                throw CodexAuthError.usageAPIKey
            }
            throw CodexAuthError.notLoggedIn
        }

        if authStore.needsRefresh(authState.auth) {
            // `codex` CLI가 디스크의 token을 이미 회전시켰을 수 있음 — live credential을 먼저 재판독해 최신 access token 채택 (stale 사본 refresh 시 `refresh_token_reused`, issue #516).
            guard let live = try await reloadLiveAuth(source: authState.source),
                let liveToken = live.auth.tokens?.accessToken, !liveToken.isEmpty
            else { throw CodexAuthError.credentialsChanged }
            try validateTimerIdentity(live.auth, expectedAccountKey: expectedAccountKey)
            authState = live
            accessToken = liveToken
        }

        if authStore.needsRefresh(authState.auth),
            let refreshToken = authState.auth.tokens?.refreshToken,
            !refreshToken.isEmpty, try allowsCredentialRefresh()
        {
            let refreshed = try await refreshAccessToken(
                authState: &authState,
                refreshToken: refreshToken,
                expectedAccountKey: expectedAccountKey
            )
            accessToken = refreshed
        }

        let response = try await fetchUsageWithRetry(
            accessToken: accessToken,
            authState: &authState,
            expectedAccountKey: expectedAccountKey
        )
        let quotaObservedAt = now()
        _ = try CodexUsageMapper.mapUsageResponse(response, now: quotaObservedAt)
        try validateTimerIdentity(authState.auth, expectedAccountKey: expectedAccountKey)
        if expectedAccountKey != nil, try await reloadLiveAuth(source: authState.source) != authState {
            throw CodexWeeklyTimerProviderError.credentialsChanged
        }
        if let accountKey = CodexWeeklyTimerIdentity.accountKey(for: authState.auth) {
            usageTimerObservations = CodexUsageMapper.timerObservations(
                response: response,
                accountKey: accountKey,
                observedAt: quotaObservedAt
            )
        }
        return (response, authState, quotaObservedAt)
    }

    private func probe(authState initialState: CodexAuthState) async throws -> ProviderSnapshot {
        let quota = try await fetchQuota(authState: initialState)
        let authState = quota.authState
        let response = quota.response
        // usage fetch의 refresh-and-retry 중 access token 회전 가능 — live token 재판독.
        guard let currentToken = authState.auth.tokens?.accessToken else { throw CodexAuthError.notLoggedIn }
        let resetCredits = await fetchResetCreditsBestEffort(
            accessToken: currentToken,
            accountID: authState.auth.tokens?.accountID
        )
        var mapped = try CodexUsageMapper.mapUsageResponse(
            response,
            resetCredits: resetCredits,
            resetCreditsObservedAt: now(),
            now: quota.observedAt
        )

        // Codex 원장과 공유 도구 사용량 병합. 두 스캔 모두 전용 액터에서 실행.
        let pricing = await pricing()
        let nativeScan = await logUsageScanner.scan(
            now: now(),
            pricing: pricing,
            includeSharedHomes: includeSharedUsage
        )
        let sharedScan =
            includeSharedUsage
            ? await UsageCollectionCoordinator.shared.scan(providerID: provider.id, now: now(), pricing: pricing)
            : nil
        var usageHistory: ProviderUsageHistory?
        var warning: String?
        var warningPresentation: [LocalizedMessage] = []
        // 두 스캔 사이에 취소되면 부분 결과로 마지막 정상 이력을 교체하지 않음.
        if !Task.isCancelled, let scan = DailyUsageAccumulator.merged([nativeScan, sharedScan]) {
            let note =
                sharedScan == nil
                ? "From your Codex logs (estimated)"
                : "From your Codex logs and local tools (estimated)"
            warning = scan.readWarning
            warningPresentation = scan.readWarning.map { [.init($0)] } ?? []
            usageHistory = scan.usageHistory
            if usageHistory != nil {
                SpendTileMapper.appendTokenUsage(
                    scan.series,
                    to: &mapped.lines,
                    now: now(),
                    unknownModelsByDay: scan.unknownModelsByDay,
                    modelUsage: scan.modelUsage,
                    modelSourceNote: note
                )
                SpendTileMapper.appendUsageTrend(scan.series, to: &mapped.lines, now: now(), note: note)
            }
        }

        MetricLine.appendNoDataIfNeeded(&mapped.lines)
        let binding = CodexResetClaimBinding(authState: authState)
        guard let live = try await reloadLiveAuth(source: authState.source) else {
            throw CodexAuthError.credentialsChanged
        }
        try authStore.validateAccountIdentity(live.auth)
        if let accountKey = binding?.verifiedAccountKey {
            let liveBinding = CodexResetClaimBinding(authState: live)
            // 자체 갱신으로 신원을 처음 확인하고 저장만 실패하면 바뀌지 않은 원본만 허용.
            guard let liveBinding,
                liveBinding.verifiedAccountKey == accountKey
                    || (liveBinding.verifiedAccountKey == nil
                        && live.auth == authState.sourceText.flatMap(CodexAuthStore.parseAuth))
            else {
                throw CodexAuthError.credentialsChanged
            }
        } else if live.auth != authState.auth {
            guard binding != nil, live.auth == authState.sourceText.flatMap(CodexAuthStore.parseAuth) else {
                throw CodexAuthError.credentialsChanged
            }
        }
        var snapshot = ProviderSnapshot.make(
            provider: provider,
            plan: mapped.plan,
            lines: mapped.lines,
            refreshedAt: now(),
            usageHistory: usageHistory,
            warning: [warning, sharedCredentialWarning].compactMap { $0 }.joined(separator: " ").nilIfEmpty,
            warningPresentation: warningPresentation + [sharedCredentialWarningPresentation].compactMap { $0 },
            isDegraded: refreshIsDegraded ? true : nil,
            incompleteQuotaWindows: mapped.incompleteQuotaWindows.isEmpty ? nil : mapped.incompleteQuotaWindows,
            liveQuotaObservedAt: quota.observedAt,
            liveQuotaAccountKey: binding?.verifiedAccountKey,
            codexResetClaimBinding: binding
        )
        snapshot.codexResetCredits = mapped.resetCredits
        snapshot.codexSwitchQuota = mapped.switchQuota
        snapshot.codexSwitchIdentity = DefaultAccountObserver.codexIdentity(for: authState.auth)?.identityKey
        if live == authState, let expiry = authStore.manualSignInExpiry(for: live), expiry > quota.observedAt {
            snapshot.credentialExpiry = expiry
        }
        return snapshot
    }

    /// On-demand reset-credit 잔액(및 per-credit expiry) 조회 — best-effort, refresh 전체를 실패시키지 않음.
    /// 실패는 log 후 `nil`, mapper가 usage body에 내장된 count로 fallback — endpoint가 죽어도 Session/Weekly/Credits 유지.
    private func fetchResetCreditsBestEffort(accessToken: String, accountID: String?) async -> HTTPResponse? {
        do {
            let response = try await usageClient.fetchResetCredits(accessToken: accessToken, accountID: accountID)
            if (200..<300).contains(response.statusCode) {
                guard CodexUsageMapper.resetCreditsPayload(response) != nil else {
                    refreshIsDegraded = true
                    AppDiagnostics.record(
                        .resetCreditFetch,
                        result: .degraded,
                        category: .decoding,
                        providerID: provider.id
                    )
                    return nil
                }
                AppDiagnostics.record(.resetCreditFetch, result: .success, providerID: provider.id)
            } else {
                refreshIsDegraded = true
                AppDiagnostics.record(
                    .resetCreditFetch,
                    result: .degraded,
                    category: .http(response.statusCode),
                    providerID: provider.id
                )
            }
            return response
        } catch {
            refreshIsDegraded = true
            AppDiagnostics.record(
                .resetCreditFetch,
                result: .degraded,
                providerID: provider.id,
                error: error,
                localContext: "reset-credit fetch failed; using usage-body count"
            )
            return nil
        }
    }

    private func fetchUsageWithRetry(
        accessToken: String,
        authState: inout CodexAuthState,
        expectedAccountKey: String? = nil
    ) async throws -> HTTPResponse {
        var working = authState
        defer { authState = working }
        return try await ProviderAuthRetry.fetch(
            provider: "codex",
            token: accessToken,
            attempt: { token in
                try UsageTimerReadContext.check()
                return try await self.usageClient.fetchUsage(
                    accessToken: token,
                    accountID: working.auth.tokens?.accountID
                )
            },
            refreshAccessToken: {
                try UsageTimerReadContext.check()
                guard let live = try await self.reloadLiveAuth(source: working.source),
                    let liveToken = live.auth.tokens?.accessToken, !liveToken.isEmpty
                else { throw CodexAuthError.credentialsChanged }

                // 저장이 실패하면 메모리 인증만 갱신되므로 마지막 저장 원문의 인증도 비교.
                let storedAuth = working.sourceText.flatMap(CodexAuthStore.parseAuth)
                if live != working, live.auth != storedAuth {
                    try self.validateTimerIdentity(live.auth, expectedAccountKey: expectedAccountKey)
                    guard liveToken != accessToken,
                        let accountKey = CodexResetClaimBinding(authState: working)?.verifiedAccountKey,
                        CodexResetClaimBinding(authState: live)?.verifiedAccountKey == accountKey
                    else { throw CodexAuthError.credentialsChanged }
                    working = live
                    return liveToken
                }

                working.sourceText = live.sourceText
                guard let refreshToken = working.auth.tokens?.refreshToken, !refreshToken.isEmpty else {
                    throw CodexAuthError.tokenExpired
                }
                do {
                    return try await self.refreshAccessToken(
                        authState: &working,
                        refreshToken: refreshToken,
                        expectedAccountKey: expectedAccountKey
                    )
                } catch let error as CodexWeeklyTimerProviderError {
                    throw error
                } catch let error as CodexAuthError {
                    throw error
                } catch let error as CodexCredentialSourceReadError {
                    throw error
                } catch {
                    try ProviderAuthRetry.rethrowCancellation(error)
                    throw CodexUsageError.connectionFailed
                }
            },
            connectionFailed: CodexUsageError.connectionFailed,
            authExpired: CodexAuthError.tokenExpired
        )
    }

    /// 원래 source(같은 파일 또는 keychain entry)에서 credential 재판독 — `codex` CLI가 out-of-band로 회전시킨 token을 자체 refresh 전에 수용.
    /// 그 source 하나만 읽고 후보 경로 재스캔 없음 — `codex`가 `CODEX_HOME`의 단일 `auth.json`만 읽는 방식과 일치.
    private func reloadLiveAuth(source: CodexAuthState.Source) async throws -> CodexAuthState? {
        let allowInteraction = ProviderRefreshContext.isManual
        let isResetClaim = ProviderRefreshContext.isResetClaim
        return try await loadOffMainActor { [authStore] in
            switch source {
            case .file(let path):
                return try authStore.readAuth(at: path)
            case .keychain:
                if isResetClaim { return try authStore.loadKeychainAuth(allowInteraction: false) }
                return try authStore.readKeychainAuth()
            case .accountSnapshot(let profileID):
                return try authStore.loadAccountSnapshot(profileID: profileID, allowInteraction: allowInteraction)
            }
        }
    }

    private func refreshAccessToken(
        authState: inout CodexAuthState,
        refreshToken: String,
        expectedAccountKey: String? = nil
    ) async throws -> String {
        try UsageTimerReadContext.check()
        guard try allowsCredentialRefresh() else { throw CodexAuthError.credentialsChanged }
        let original = authState
        try Task.checkCancellation()
        try TokenRotationShutdownGuard.begin()
        defer { TokenRotationShutdownGuard.end() }

        let response: CodexRefreshResponse
        do {
            // 조회가 취소되어도 이미 보낸 갱신 요청의 응답을 받아 원래 인증 저장소에 반영.
            response = try await Task { [usageClient] in
                try await usageClient.refreshToken(refreshToken)
            }.value
        } catch {
            AppDiagnostics.failure(
                .credentialRefresh,
                error: error,
                providerID: provider.id,
                localContext: "token refresh request failed"
            )
            throw error
        }
        AppDiagnostics.record(.credentialRefresh, result: .success, providerID: provider.id)
        authState.auth.tokens?.accessToken = response.accessToken
        if let refreshToken = response.refreshToken {
            authState.auth.tokens?.refreshToken = refreshToken
        }
        if let idToken = response.idToken {
            authState.auth.tokens?.idToken = idToken
        }
        authState.auth.lastRefresh = EgasuISO8601.string(from: now())
        try validateTimerIdentity(authState.auth, expectedAccountKey: expectedAccountKey)
        if expectedAccountKey != nil {
            authState = try await saveTimerAuth(authState, replacing: original)
            return response.accessToken
        }
        // 원본 검증 실패는 중단 — 실제 쓰기 실패만 로그 후 갱신 token을 이번 세션에서 일시 사용.
        let allowInteraction = ProviderRefreshContext.isManual
        do {
            authState = try await loadOffMainActor { [authStore, authState] in
                try authStore.save(authState, allowInteraction: allowInteraction)
            }
            AppDiagnostics.record(.credentialSave, result: .success, providerID: provider.id)
        } catch let error as CodexSharedCredentialSynchronizationError {
            authState = error.savedState
            refreshIsDegraded = true
            sharedCredentialWarning = error.localizedDescription
            sharedCredentialWarningPresentation = UserFacingErrors.presentation(error)
            AppDiagnostics.record(
                .credentialSave,
                result: .degraded,
                providerID: provider.id,
                error: error.underlyingError,
                localContext: "rotated snapshot saved but shared sign-in synchronization failed"
            )
        } catch CodexAuthError.credentialsChanged {
            AppDiagnostics.failure(
                .credentialSave,
                error: CodexAuthError.credentialsChanged,
                providerID: provider.id,
                localContext: "sign-in changed during token refresh; stopping shared-source writeback"
            )
            throw CodexAuthError.credentialsChanged
        } catch let error as CodexCredentialSourceReadError {
            AppDiagnostics.failure(
                .credentialSave,
                error: error.underlyingError,
                providerID: provider.id,
                localContext: "could not verify sign-in before saving rotated credentials"
            )
            throw error
        } catch {
            refreshIsDegraded = true
            AppDiagnostics.record(
                .credentialSave,
                result: .degraded,
                providerID: provider.id,
                error: error,
                localContext: "failed to persist rotated credentials; using the refreshed token for this session only"
            )
        }
        return response.accessToken
    }

    private func validateTimerIdentity(_ auth: CodexAuth, expectedAccountKey: String?) throws {
        try authStore.validateAccountIdentity(auth)
        if let expectedAccountKey, CodexWeeklyTimerIdentity.accountKey(for: auth) != expectedAccountKey {
            throw CodexWeeklyTimerProviderError.accountChanged
        }
    }

    @discardableResult
    private func saveTimerAuth(
        _ updated: CodexAuthState,
        replacing original: CodexAuthState
    ) async throws -> CodexAuthState {
        let allowInteraction = ProviderRefreshContext.isManual
        do {
            let saved = try await loadOffMainActor { [authStore] in
                var state = updated
                state.sourceText = original.sourceText
                do {
                    return try authStore.save(state, allowInteraction: allowInteraction)
                } catch CodexAuthError.credentialsChanged {
                    throw CodexWeeklyTimerProviderError.credentialsChanged
                }
            }
            AppDiagnostics.record(.credentialSave, result: .success, providerID: provider.id)
            return saved
        } catch {
            AppDiagnostics.failure(
                .credentialSave,
                error: error,
                providerID: provider.id,
                localContext: "weekly timer credential generation changed or could not be saved"
            )
            throw error
        }
    }
}
