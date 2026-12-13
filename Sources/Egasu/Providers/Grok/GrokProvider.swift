import Foundation

@MainActor
final class GrokProvider: ProviderRuntime {
    let provider = Provider(
        id: "grok",
        displayName: "Grok",
        icon: .providerMark("grok"),
        links: [
            .init(label: "Usage", url: "https://grok.com/?_s=usage")
        ]
    )

    let authStore: GrokAuthStore
    let usageClient: GrokUsageClient
    let logUsageScanner: GrokLogUsageScanner
    let sharedUsage: UsageCollectionCoordinator
    let now: @Sendable () -> Date
    let pricing: @Sendable () async -> ModelPricing

    init(
        authStore: GrokAuthStore = GrokAuthStore(),
        usageClient: GrokUsageClient = GrokUsageClient(),
        logUsageScanner: GrokLogUsageScanner = GrokLogUsageScanner(),
        sharedUsage: UsageCollectionCoordinator = .shared,
        now: @escaping @Sendable () -> Date = Date.init,
        pricing: @escaping @Sendable () async -> ModelPricing = { ModelPricingStore.shared.current() }
    ) {
        self.authStore = authStore
        self.usageClient = usageClient
        self.logUsageScanner = logUsageScanner
        self.sharedUsage = sharedUsage
        self.now = now
        self.pricing = pricing
    }

    var widgetDescriptors: [WidgetDescriptor] {
        [
            .percent(id: "grok.weekly", provider: provider, title: "Weekly", metricLabel: "Weekly limit")
                .supportingSoftLimit(.weekly, allowsDSTOffset: true)
                .exportingLimit("weekly", unit: "percent"),
            .percent(id: "grok.monthly", provider: provider, title: "Monthly", metricLabel: "Monthly limit")
                .supportingSoftLimit(.monthly, allowsDSTOffset: true)
                .exportingLimit("monthly", unit: "percent"),
            .badge(id: "grok.payAsYouGo", provider: provider, title: "Extra Usage", metricLabel: "Pay as you go"),
            .usageTrend(provider: provider)
                .exportingHistory(
                    scope: .machineLocal,
                    estimatedCost: true,
                    sourceNote: "From your Grok usage files, logs, and local tools (estimated)"
                ),
            // Grok CLI 원장·로그 기반 local spend tile (GrokLogUsageScanner 참고)
        ] + WidgetDescriptor.spendTiles(provider: provider)
    }

    func hasLocalCredentials() async -> Bool {
        // `refresh()`와 동일한 경로·구독 인증 필터 사용.
        await loadOffMainActor { [authStore] in
            ((try? authStore.loadAuthCandidates()) ?? []).isEmpty == false
        }
    }

    func refresh() async -> ProviderSnapshot {
        do {
            return try await loadAndProbe()
        } catch {
            return ProviderSnapshot.error(provider: provider, error: error)
        }
    }

    private func loadAndProbe() async throws -> ProviderSnapshot {
        let candidates = try await loadOffMainActor { [authStore] in try authStore.loadAuthCandidates() }
        var expiredCandidateFailure: GrokAuthError?

        for var state in candidates {
            if authStore.needsRefresh(entry: state.entry, token: state.token) {
                switch try await refreshAccessToken(state: &state) {
                case .success(let refreshed):
                    return try await probe(state: &state, accessToken: refreshed)
                case .failure(let error):
                    // 유효한 토큰은 계속 사용. 모든 후보가 만료되면 실제 갱신 실패 원인을 우선 전달.
                    if authStore.isExpired(entry: state.entry, token: state.token) {
                        if expiredCandidateFailure == nil || expiredCandidateFailure == .expired {
                            expiredCandidateFailure = error
                        }
                        continue
                    }
                }
            }
            return try await probe(state: &state, accessToken: state.token)
        }

        if let expiredCandidateFailure { throw expiredCandidateFailure }
        throw GrokAuthError.invalidAuth
    }

    private func probe(state: inout GrokAuthState, accessToken: String) async throws -> ProviderSnapshot {
        // weekly shared-pool meter와 pay-as-you-go badge는 Grok CLI가 직접 호출하는 billing `?format=credits` endpoint에서 취득
        // provider의 primary remote fetch — 실패 시 다른 usage 호출과 동일하게 provider 실패 처리
        let creditsResponse = try await fetchCreditsConfigWithRetry(accessToken: accessToken, state: &state)
        var mapped = try GrokUsageMapper.mapCreditsConfig(creditsResponse)
        var observedAt = hasSoftLimitQuota(in: mapped.lines) ? now() : nil

        let plan = await fetchPlanName(accessToken: state.token)

        // Grok CLI 로그를 직접 읽어 shared pricing store로 가격 산정 — `scan` await로 읽기+parse는 main actor 밖에서 수행
        var usageHistory: ProviderUsageHistory?
        var warning: String?
        var warningPresentation: [LocalizedMessage] = []
        let currentPricing = await pricing()
        let nativeScan = await logUsageScanner.scan(daysBack: 30, now: now(), pricing: currentPricing)
        let sharedScan = await sharedUsage.scan(providerID: provider.id, now: now(), pricing: currentPricing)
        if !Task.isCancelled, let scan = DailyUsageAccumulator.merged([nativeScan, sharedScan]) {
            let sourceNote =
                sharedScan == nil
                ? "From your Grok usage files and logs (estimated)"
                : "From your Grok usage files, logs, and local tools (estimated)"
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
                    modelSourceNote: sourceNote
                )
                SpendTileMapper.appendUsageTrend(
                    scan.series,
                    to: &mapped.lines,
                    now: now(),
                    note: sourceNote
                )
            }
        }

        if observedAt != nil {
            let expectedPath = state.authPath
            let expectedEntryKey = state.entryKey
            let expectedRevision = state.entryRevision
            let current = try await loadOffMainActor { [authStore] in try authStore.loadAuthCandidates() }
            try Task.checkCancellation()
            guard
                current.contains(where: {
                    $0.authPath == expectedPath && $0.entryKey == expectedEntryKey
                        && $0.entryRevision == expectedRevision
                })
            else { throw GrokAuthError.credentialsChanged }
            // 구독 로그인이 여럿이면 조회에 성공해도 현재 CLI 탭의 계정을 확인할 수 없음.
            if current.count != 1 { observedAt = nil }
        }

        var snapshot = ProviderSnapshot.make(
            provider: provider,
            plan: plan,
            lines: mapped.lines,
            refreshedAt: now(),
            usageHistory: usageHistory,
            warning: warning,
            warningPresentation: warningPresentation.isEmpty ? nil : warningPresentation,
            metricPresentations: mapped.metricPresentations,
            liveQuotaObservedAt: observedAt
        )
        // 파일의 expires_at에는 갱신용 1시간 추정치도 저장되므로 단일 OIDC 로그인의 JWT 만료 시각만 안내.
        if observedAt != nil, state.entry.authMode == "oidc", authStore.refreshToken(for: state.entry) == nil {
            snapshot.credentialExpiry = authStore.tokenExpiresAt(state.token)
        }
        return snapshot
    }

    private func fetchCreditsConfigWithRetry(
        accessToken: String,
        state: inout GrokAuthState
    ) async throws
        -> HTTPResponse
    {
        var working = state
        defer { state = working }
        return try await ProviderAuthRetry.fetch(
            provider: "grok",
            token: accessToken,
            attempt: { try await self.usageClient.fetchCreditsConfig(accessToken: $0) },
            refreshAccessToken: {
                try await self.refreshAccessToken(state: &working).get()
            },
            connectionFailed: GrokUsageError.connectionFailed,
            authExpired: GrokAuthError.expired
        )
    }

    /// 갱신 거절과 일시적 실패는 후보 선택에 전달하고, 로그인 변경과 취소는 즉시 전파.
    private func refreshAccessToken(state: inout GrokAuthState) async throws -> Result<String, GrokAuthError> {
        guard let refreshToken = authStore.refreshToken(for: state.entry) else { return .failure(.expired) }
        try Task.checkCancellation()
        try TokenRotationShutdownGuard.begin()
        defer { TokenRotationShutdownGuard.end() }
        let clientID = authStore.clientID(entryKey: state.entryKey, entry: state.entry)

        let response: HTTPResponse
        do {
            response = try await Task { [usageClient] in
                try await usageClient.refreshToken(refreshToken, clientID: clientID)
            }.value
        } catch {
            try ProviderAuthRetry.rethrowCancellation(error)
            AppDiagnostics.record(
                .credentialRefresh,
                result: .failure,
                category: .network,
                providerID: provider.id,
                error: error,
                localContext: "token refresh request failed"
            )
            return .failure(.refreshConnectionFailed)
        }

        guard (200..<300).contains(response.statusCode) else {
            let invalidGrant =
                response.statusCode == 400
                && ProviderParse.jsonObject(response.body)?["error"] as? String == "invalid_grant"
            let error: GrokAuthError =
                ProviderAuthRetry.isAuthFailure(response) || invalidGrant
                ? .expired : .refreshRequestFailed(response.statusCode)
            AppDiagnostics.failure(
                .credentialRefresh,
                error: error,
                providerID: provider.id,
                localContext: "token refresh returned HTTP \(response.statusCode)"
            )
            return .failure(error)
        }
        guard let decoded = usageClient.decodeRefreshResponse(response),
            !decoded.accessToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            AppDiagnostics.failure(
                .credentialRefresh,
                error: GrokAuthError.refreshResponseInvalid,
                providerID: provider.id,
                localContext: "token refresh response contained no usable access token"
            )
            return .failure(.refreshResponseInvalid)
        }
        AppDiagnostics.record(.credentialRefresh, result: .success, providerID: provider.id)

        let accessToken = decoded.accessToken.trimmingCharacters(in: .whitespacesAndNewlines)
        state.token = accessToken
        state.entry.key = accessToken
        if let refreshToken = decoded.refreshToken?.trimmingCharacters(in: .whitespacesAndNewlines),
            !refreshToken.isEmpty
        {
            state.entry.refreshToken = refreshToken
        }
        if let idToken = decoded.idToken?.trimmingCharacters(in: .whitespacesAndNewlines), !idToken.isEmpty {
            state.entry.idToken = idToken
        }

        let expiresAt = refreshExpiryDate(response: decoded, accessToken: accessToken)
        state.entry.expiresAt = EgasuISO8601.string(from: expiresAt)
        // 동일한 로그인에만 갱신 결과를 저장. 쓰기만 실패하면 새 토큰을 이번 조회에 사용.
        do {
            state = try authStore.save(state)
            AppDiagnostics.record(.credentialSave, result: .success, providerID: provider.id)
        } catch GrokAuthError.credentialsChanged {
            AppDiagnostics.record(.credentialSave, result: .bindingChanged, providerID: provider.id)
            AppLog.info(LogTag.auth("grok"), "sign-in changed during token refresh; discarding refreshed credentials")
            throw GrokAuthError.credentialsChanged
        } catch GrokAuthError.credentialReadFailed {
            throw GrokAuthError.credentialReadFailed
        } catch {
            try ProviderAuthRetry.rethrowCancellation(error)
            AppDiagnostics.record(
                .credentialSave,
                result: .degraded,
                providerID: provider.id,
                error: error,
                localContext: "could not persist rotated credentials; using the token for this session"
            )
        }
        return .success(accessToken)
    }

    private func refreshExpiryDate(response: GrokRefreshResponse, accessToken: String) -> Date {
        if let expiresIn = response.expiresIn, expiresIn.isFinite, expiresIn > 0 {
            return now().addingTimeInterval(expiresIn)
        }
        if let tokenExpiry = authStore.tokenExpiresAt(accessToken) {
            return tokenExpiry
        }
        return now().addingTimeInterval(60 * 60)
    }

    private func fetchPlanName(accessToken: String) async -> String? {
        do {
            return GrokUsageMapper.planName(from: try await usageClient.fetchSettings(accessToken: accessToken))
        } catch {
            if !(error is CancellationError), (error as? URLError)?.code != .cancelled {
                AppLog.warn(LogTag.plugin("grok"), "optional plan request failed \(AppLog.errorDetails(error))")
            }
            return nil
        }
    }
}
