import Foundation

@MainActor
final class ClaudeProvider: ProviderRuntime {
    /// 기본 카드의 identity — 추가 계정 카드는 `@` suffix id와 계정 유래 이름만 다른 동일 runtime.
    static func makeProvider(id: String = "claude", displayName: String = "Claude") -> Provider {
        Provider(
            id: id,
            displayName: displayName,
            icon: .providerMark("claude"),
            links: [
                .init(label: "Status", url: "https://status.claude.com/"),
                .init(label: "Dashboard", url: "https://claude.ai/settings/usage"),
            ]
        )
    }

    let provider: Provider

    let authStore: ClaudeAuthStore
    let usageClient: ClaudeUsageClient
    let logUsageScanner: ClaudeLogUsageScanner
    let includeSharedUsage: Bool
    let now: @Sendable () -> Date
    let pricing: @Sendable () async -> ModelPricing

    let usageStateStore: ClaudeUsageStateStore

    init(
        provider: Provider = ClaudeProvider.makeProvider(),
        authStore: ClaudeAuthStore = ClaudeAuthStore(),
        usageClient: ClaudeUsageClient = ClaudeUsageClient(),
        usageStateStore: ClaudeUsageStateStore = ClaudeUsageStateStore(),
        logUsageScanner: ClaudeLogUsageScanner = ClaudeLogUsageScanner(),
        includeSharedUsage: Bool = true,
        now: @escaping @Sendable () -> Date = Date.init,
        pricing: @escaping @Sendable () async -> ModelPricing = { await ModelPricingStore.shared.current() }
    ) {
        self.provider = provider
        self.authStore = authStore
        self.usageClient = usageClient
        self.usageStateStore = usageStateStore
        self.logUsageScanner = logUsageScanner
        self.includeSharedUsage = includeSharedUsage
        self.now = now
        self.pricing = pricing
    }

    var widgetDescriptors: [WidgetDescriptor] {
        [
            .percent(
                id: "\(provider.id).session",
                provider: provider,
                title: "Session",
                sessionStartSignal: .missingResetDate
            )
            .exportingLimit("session", unit: "percent"),
            .percent(id: "\(provider.id).weekly", provider: provider, title: "Weekly")
                .supportingSoftLimit(.weekly)
                .exportingLimit("weekly", unit: "percent"),
            .percent(id: "\(provider.id).fable", provider: provider, title: "Fable")
                .supportingSoftLimit(.weekly)
                .exportingLimit("fable", unit: "percent"),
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
            .usageTrend(provider: provider)
                .exportingHistory(
                    scope: .machineLocal,
                    estimatedCost: true,
                    sourceNote: includeSharedUsage
                        ? "From your Claude usage history and local tools (estimated)"
                        : "From your Claude usage history (estimated)"
                ),
            .boundedDollars(
                id: "\(provider.id).extra",
                provider: provider,
                title: "Extra Usage",
                metricLabel: "Extra usage spent",
                limit: 100,
                valueWord: "spent"
            )
            .exportingLimit("extraUsage", unit: "usd", source: .progressOrValue(kind: .dollars)),
            .percent(id: "\(provider.id).sonnet", provider: provider, title: "Sonnet")
                .supportingSoftLimit(.weekly)
                .exportingLimit("sonnet", unit: "percent"),
        ] + WidgetDescriptor.spendTiles(provider: provider)
    }

    func hasLocalCredentials() async -> Bool {
        // 개별 계정 카드는 파일·Keychain 항목의 존재만 확인해 자동 감지 중 권한 창 방지.
        if authStore.scope != .standard {
            return await loadOffMainActor { [authStore] in authStore.hasCredentialFootprint() }
        }
        // Desktop 인증의 접근 승인 대기도 로그인 흔적으로 인정. 권한 요청은 수동 조회에서 수행.
        let load = await loadOffMainActor { [authStore] in authStore.loadCredentialSet() }
        if load.candidates.contains(where: \.hasUsableAccessToken) { return true }
        return load.desktopStatus == .permissionRequired || load.desktopStatus == .stale
    }

    var usageTimerObservations: [UsageTimerObservation] = []
    var usageTimerCredentialState: ClaudeCredentialState?
    var refreshIsDegraded = false

    func refresh() async -> ProviderSnapshot {
        usageTimerObservations = []
        usageTimerCredentialState = nil
        refreshIsDegraded = false
        return await refresh(
            credentialReloadsRemaining: 1,
            forceDesktopFallback: false,
            previousFallbackError: nil,
            requestedAt: now()
        )
    }

    /// 조회 중 로그인 교체 시 인증을 한 번 다시 읽어 이전 계정의 결과가 표시·저장되지 않도록 보호.
    private func refresh(
        credentialReloadsRemaining: Int,
        forceDesktopFallback: Bool,
        previousFallbackError: ClaudeAuthError?,
        restrictedFallbackGeneration: ClaudeCredentialGeneration? = nil,
        requestedAt: Date
    ) async -> ProviderSnapshot {
        let allowDesktopInteraction = ProviderRefreshContext.isManual
        let credentialLoad = await loadOffMainActor { [authStore] in
            authStore.loadCredentialSet(
                allowDesktopInteraction: allowDesktopInteraction,
                forceDesktopFallback: forceDesktopFallback,
                allowAccountInteraction: allowDesktopInteraction
            )
        }
        if let error = credentialLoad.credentialError {
            return ProviderSnapshot.error(provider: provider, error: error)
        }
        let usable = credentialLoad.candidates.filter(\.hasUsableAccessToken)
        let candidates: [ClaudeCredentialState]
        if let expected = restrictedFallbackGeneration {
            // Desktop 후보 추가와 별개로 CLI 로그인이 교체되면 일반 출처 우선순위부터 재확인.
            if credentialLoad.generation.candidates.filter({ $0.source != .desktop }) != expected.candidates {
                guard credentialReloadsRemaining > 0 else {
                    return .error(provider: provider, error: ClaudeAuthError.credentialsChanged)
                }
                refreshIsDegraded = false
                return await refresh(
                    credentialReloadsRemaining: credentialReloadsRemaining - 1,
                    forceDesktopFallback: false,
                    previousFallbackError: nil,
                    requestedAt: requestedAt
                )
            }
            // 같은 홈 계정을 확인할 수 있는 Desktop만 사용하고, 실패 시 권한 안내와 로컬 기록 유지.
            let homeIdentity = credentialLoad.generation.candidates.first { $0.source != .desktop }?.accountIdentityKey
            candidates = usable.filter { state in
                if state.source != .desktop { return authStore.liveUsageAvailability(state) == .missingProfileScope }
                guard let homeIdentity else { return false }
                guard let desktopIdentity = state.accountIdentityKey else { return true }
                return desktopIdentity == homeIdentity || desktopIdentity.hasPrefix(homeIdentity + "|")
            }
        } else {
            candidates = usable.filter { !forceDesktopFallback || $0.source == .desktop }
        }
        if forceDesktopFallback && restrictedFallbackGeneration == nil {
            switch credentialLoad.desktopStatus {
            case .permissionRequired:
                return ProviderSnapshot.error(provider: provider, error: ClaudeAuthError.desktopPermissionRequired)
            case .stale, .invalid, .notFound:
                if let previousFallbackError {
                    return ProviderSnapshot.error(provider: provider, error: previousFallbackError)
                }
            case .notChecked, .available:
                break
            }
        }
        let hasLiveUsageCandidate = candidates.contains {
            authStore.liveUsageAvailability($0) == .available
        }
        let desktopFallbackWarning: ClaudeAuthError? =
            if !hasLiveUsageCandidate {
                switch credentialLoad.desktopStatus {
                case .permissionRequired:
                    .desktopPermissionRequired
                case .stale:
                    .desktopTokenExpired
                case .invalid:
                    .desktopCredentialsUnavailable
                case .notChecked, .notFound, .available:
                    nil
                }
            } else {
                nil
            }
        guard !candidates.isEmpty else {
            switch credentialLoad.desktopStatus {
            case .permissionRequired:
                return ProviderSnapshot.error(provider: provider, error: ClaudeAuthError.desktopPermissionRequired)
            case .stale:
                return ProviderSnapshot.error(provider: provider, error: ClaudeAuthError.desktopTokenExpired)
            case .invalid:
                return ProviderSnapshot.error(provider: provider, error: ClaudeAuthError.desktopCredentialsUnavailable)
            case .notChecked, .notFound, .available:
                break
            }
            AppLog.info(LogTag.auth("claude"), "no access token, not logged in")
            return ProviderSnapshot.error(provider: provider, error: ClaudeAuthError.notLoggedIn)
        }

        // source별 진단을 info 레벨로(토큰 없는 라벨) — 기본 로그만으로 "token expired" 진단 가능(#738).
        let sources = candidates.map { $0.diagnosticsLabel(now: now()) }.joined(separator: ", ")
        AppLog.info(
            LogTag.plugin("claude"),
            "refresh start (\(candidates.count) source\(candidates.count == 1 ? "" : "s"): \(sources))"
        )
        let start = Date()
        // 인증 만료에만 다음 로그인 후보 시도. 요청 제한·통신 실패는 현재 출처의 오류로 전달.
        var lastFallbackError: ClaudeAuthError?
        var rejectedGrant: ClaudeUsageStateStore.AuthenticationFailure?
        var credentialGeneration = credentialLoad.generation
        for state in candidates {
            // 한도 조회가 불가능한 후보를 반환하기 전에 허용된 Desktop 로그인 확인.
            if !forceDesktopFallback,
                lastFallbackError != nil,
                credentialLoad.desktopStatus == .notChecked,
                authStore.liveUsageAvailability(state) != .available
            {
                return await refresh(
                    credentialReloadsRemaining: credentialReloadsRemaining,
                    forceDesktopFallback: true,
                    previousFallbackError: lastFallbackError,
                    restrictedFallbackGeneration: authStore.liveUsageAvailability(state) == .missingProfileScope
                        ? credentialGeneration : nil,
                    requestedAt: requestedAt
                )
            }
            do {
                let snapshot = try await probe(
                    state: state,
                    credentialGeneration: &credentialGeneration,
                    rejectedGrant: &rejectedGrant,
                    fallbackWarning: desktopFallbackWarning,
                    canReloadCredentials: credentialReloadsRemaining > 0,
                    requestedAt: requestedAt
                )
                AppLog.info(LogTag.plugin("claude"), "refresh end (\(Int(Date().timeIntervalSince(start) * 1000))ms)")
                return snapshot
            } catch ClaudeAuthError.credentialsChanged where credentialReloadsRemaining > 0 {
                AppLog.info(LogTag.auth("claude"), "credential source changed during refresh; reloading current login")
                // 로그인 교체로 폐기한 시도의 저장 실패를 새 결과에 전파하지 않음.
                refreshIsDegraded = false
                return await refresh(
                    credentialReloadsRemaining: credentialReloadsRemaining - 1,
                    forceDesktopFallback: forceDesktopFallback && restrictedFallbackGeneration == nil,
                    previousFallbackError: restrictedFallbackGeneration == nil ? previousFallbackError : nil,
                    requestedAt: requestedAt
                )
            } catch ClaudeUsageStateStore.StoreError.identityUnavailable
                where restrictedFallbackGeneration != nil && state.source == .desktop
            {
                continue
            } catch let error as ClaudeAuthError where error.allowsAuthFallback {
                AppLog.info(
                    LogTag.auth("claude"),
                    "\(state.source.label) authentication failed; falling back to next source if any"
                )
                lastFallbackError = error
                continue
            } catch {
                return ProviderSnapshot.error(provider: provider, error: error)
            }
        }
        if !forceDesktopFallback,
            lastFallbackError != nil,
            credentialLoad.desktopStatus == .notChecked
        {
            AppLog.info(LogTag.auth("claude"), "stored Claude login failed; trying Claude Desktop")
            return await refresh(
                credentialReloadsRemaining: credentialReloadsRemaining,
                forceDesktopFallback: true,
                previousFallbackError: lastFallbackError,
                requestedAt: requestedAt
            )
        }
        return ProviderSnapshot.error(
            provider: provider,
            error: lastFallbackError ?? ClaudeAuthError.notLoggedIn
        )
    }

    private func probe(
        state initialState: ClaudeCredentialState,
        credentialGeneration: inout ClaudeCredentialGeneration,
        rejectedGrant: inout ClaudeUsageStateStore.AuthenticationFailure?,
        fallbackWarning: ClaudeAuthError?,
        canReloadCredentials: Bool,
        requestedAt: Date
    ) async throws -> ProviderSnapshot {
        var state = initialState
        var mapped = ClaudeMappedUsage(
            plan: ClaudeUsageMapper.formatPlan(
                subscriptionType: state.oauth.subscriptionType,
                rateLimitTier: state.oauth.rateLimitTier
            ),
            lines: []
        )

        var availability = authStore.liveUsageAvailability(state)
        if availability == .available {
            do {
                mapped = try await fetchLiveUsage(
                    state: &state,
                    credentialGeneration: &credentialGeneration,
                    rejectedGrant: &rejectedGrant,
                    requestedAt: requestedAt
                )
            } catch let change as ProfileScopeRemoved {
                if change.persisted && canReloadCredentials { throw ClaudeAuthError.credentialsChanged }
                availability = .missingProfileScope
            }
        }
        var warning = mapped.warning
        var warningPresentation = mapped.warningPresentation.map { [$0] } ?? []
        var authenticationIssue: ProviderAuthenticationIssue?
        if availability == .missingProfileScope {
            AppLog.warn(LogTag.plugin("claude"), "live usage unavailable: credential lacks the user:profile scope")
            warning = ClaudeUsageMapper.missingProfileScopeWarning
            warningPresentation = [.init(ClaudeUsageMapper.missingProfileScopeWarning)]
            authenticationIssue = .signInNeeded
        }
        if let fallbackWarning, authenticationIssue == nil || fallbackWarning == .desktopPermissionRequired {
            warning = fallbackWarning.localizedDescription
            warningPresentation = [UserFacingErrors.presentation(fallbackWarning)]
        }

        // Claude 원장과 공유 도구 사용량 병합. 두 스캔 모두 전용 액터에서 실행.
        let pricing = await pricing()
        let nativeScan = await logUsageScanner.scan(now: now(), pricing: pricing, sharedRoute: state.sharedLoginRoute)
        let sharedScan =
            includeSharedUsage
            ? await UsageCollectionCoordinator.shared.scan(providerID: provider.id, now: now(), pricing: pricing)
            : nil
        var usageHistory: ProviderUsageHistory?
        // 두 스캔 사이에 취소되면 부분 결과로 마지막 정상 이력을 교체하지 않음.
        if !Task.isCancelled, let scan = DailyUsageAccumulator.merged([nativeScan, sharedScan]) {
            let note =
                sharedScan == nil
                ? "From your Claude usage history (estimated)"
                : "From your Claude usage history and local tools (estimated)"
            warning =
                [warning, scan.readWarning]
                .compactMap { $0 }.joined(separator: " ").nilIfEmpty
            if let readWarning = scan.readWarning { warningPresentation.append(.init(readWarning)) }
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

        // 이력 수집 중 교체된 로그인에는 이전 초기화권과 토큰 만료 시각을 연결하지 않음.
        var credentialExpiry: Date?
        var identityChanged = false
        if let observedAt = mapped.liveQuotaObservedAt {
            do {
                let current = try await currentUsageCredentials(state)
                if current != credentialGeneration {
                    mapped.claudeResetCredits = nil
                    // 같은 계정의 토큰 회전이나 일시적 판독 실패로 기존 예약을 취소하지 않음.
                    if current.candidates.isEmpty {
                        identityChanged = try await loadOffMainActor { [authStore, source = state.source] in
                            try authStore.loginWasRemoved(source)
                        }
                    } else if let identity = current.candidates.first?.accountIdentityKey,
                        let verified = mapped.liveQuotaIdentity
                    {
                        identityChanged = !Self.matchesUsageIdentity(identity, verified: verified)
                    }
                } else if state.source != .desktop, state.source != .environment,
                    credentialGeneration.candidates.count == 1,
                    authStore.scope != .standard || state.sharedLoginRoute != nil || !authStore.allowsDesktopFallback,
                    state.oauth.refreshToken?.nilIfEmpty == nil,
                    let expiry = state.oauth.expiresAt, expiry.isFinite,
                    expiry > observedAt.timeIntervalSince1970 * 1000
                {
                    credentialExpiry = Date(timeIntervalSince1970: expiry / 1000)
                }
            } catch {
                mapped.claudeResetCredits = nil
                AppLog.warn(LogTag.auth("claude"), "could not verify sign-in for reset credits and token expiry")
            }
        }

        // 재시도용 마지막 정상 한도에 보유량이 남지 않도록 저장이 끝난 뒤 실측 행 추가.
        let credits = mapped.liveQuotaObservedAt == nil ? nil : mapped.claudeResetCredits
        if let credits, !credits.isEmpty {
            mapped.lines.append(
                .values(
                    label: "Rate Limit Resets",
                    values: [MetricValue(number: Double(credits.count), kind: .count, label: "available")],
                    expiriesAt: credits.compactMap(\.expiresAt).sorted()
                )
            )
        }
        MetricLine.appendNoDataIfNeeded(&mapped.lines)
        var snapshot = ProviderSnapshot.make(
            provider: provider,
            plan: mapped.plan,
            lines: mapped.lines,
            refreshedAt: now(),
            usageHistory: usageHistory,
            warning: warning,
            warningPresentation: warningPresentation.isEmpty ? nil : warningPresentation,
            authenticationIssue: authenticationIssue,
            isDegraded: refreshIsDegraded ? true : nil,
            incompleteQuotaWindows: mapped.hasIncompleteWeeklyQuota == true ? [.weekly] : nil,
            liveQuotaObservedAt: mapped.liveQuotaObservedAt,
            liveQuotaAccountKey: mapped.liveQuotaAccountKey,
            quotaObservedAt: mapped.quotaObservedAt,
            usageRetryAfter: mapped.retryAfter
        )
        snapshot.legacyClaudeSwitchIdentity = mapped.legacySwitchIdentity
        if identityChanged { snapshot.invalidateQuotaIdentity() }
        snapshot.claudeResetCredits = credits
        snapshot.credentialExpiry = credentialExpiry
        return snapshot
    }

}
