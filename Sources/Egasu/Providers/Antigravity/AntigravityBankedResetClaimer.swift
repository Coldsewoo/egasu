import Foundation

/// 표시한 요약의 출처 하나로만 초기화권 사용.
/// 사용 직전에 같은 출처에서 대상을 재확인. Cloud Code는 조회 당시 로그인과도 대조.
struct AntigravityBankedResetClaimer: Sendable {
    struct ClaimResult: Sendable {
        let outcome: ResetClaimOutcome
        var resets: [AntigravityBankedReset]?
        var loginChanged = false
        var submissionUnconfirmed = false

        static let failed = ClaimResult(outcome: .failed)
    }

    let usageClient: AntigravityUsageClient
    let discovery: LanguageServerDiscovery
    let authStore: AntigravityAuthStore

    /// 같은 `requestID`로만 재시도 — 서버가 중복 요청을 한 번으로 처리하도록 유지.
    func claim(
        _ displayed: AntigravityBankedReset,
        requestID: String,
        origin: AntigravityBankedResetOrigin
    ) async -> ClaimResult {
        let result: ClaimResult
        switch origin {
        case .languageServer(let source):
            result = await claimViaLanguageServer(source, displayed: displayed, requestID: requestID)
        case .cloudCode(let base, let loginKey):
            result = await claimViaCloudCode(base: base, loginKey: loginKey, displayed: displayed, requestID: requestID)
        }
        let outcome = result.outcome
        AppDiagnostics.record(
            .resetClaim,
            result: outcome == .failed ? .failure : .success,
            category: outcome == .success ? nil : (outcome == .failed ? .other : .notAvailable),
            providerID: "antigravity"
        )
        return result
    }

    /// 재조회한 목록으로 판정 — nil이면 사용 요청 진행.
    static func precheck(
        _ resets: [AntigravityBankedReset]?,
        resetID: String,
        now: Date = Date()
    ) -> ResetClaimOutcome? {
        // proto3 JSON은 빈 목록을 생략 — 키가 없으면 남은 초기화권 없음.
        guard let reset = resets?.first(where: { $0.resetID == resetID }), !reset.isExpired(at: now)
        else { return .noCredit }
        if reset.claimable { return nil }
        return reset.ineligibleReason == .usageBelowThreshold ? .nothingToReset : .noCredit
    }

    /// 표시한 목록과 수량이 달라질 수 있어 사용 직전의 정상 응답에만 결과 반영.
    private func checkedClaim(
        _ body: Data,
        displayed: AntigravityBankedReset,
        loginKey: Data? = nil,
        submit: () async -> Bool
    ) async -> ClaimResult {
        guard var resets = AntigravityBankedResetParser.parse(body, requireCompleteInventory: true) else {
            return .failed
        }
        if let loginKey, !(await authStore.matchesBankedResetLogin(loginKey)) {
            return ClaimResult(outcome: .failed, loginChanged: true)
        }
        guard !Task.isCancelled else { return .failed }
        // 사전 조회 중 화면에서 선택한 권이 만료되면 같은 ID의 다른 권을 대신 사용하지 않음.
        let now = authStore.now()
        guard !displayed.isExpired(at: now) else { return ClaimResult(outcome: .noCredit, resets: resets) }
        if let outcome = Self.precheck(resets, resetID: displayed.resetID, now: now) {
            return ClaimResult(outcome: outcome, resets: resets)
        }
        guard let index = resets.firstIndex(where: { $0.matchesClaimTarget(displayed) }) else {
            return ClaimResult(outcome: .noCredit, resets: resets)
        }
        let succeeded = await submit()
        if let loginKey, !(await authStore.matchesBankedResetLogin(loginKey)) {
            return ClaimResult(
                outcome: succeeded ? .success : .failed,
                loginChanged: true,
                submissionUnconfirmed: !succeeded
            )
        }
        guard succeeded else { return ClaimResult(outcome: .failed, submissionUnconfirmed: true) }
        if resets[index].availableCount > 1 {
            resets[index].remainingCount -= 1
        } else {
            resets.remove(at: index)
        }
        return ClaimResult(outcome: .success, resets: resets)
    }

    // MARK: - Language server

    private func claimViaLanguageServer(
        _ source: AntigravityLanguageServerSource,
        displayed: AntigravityBankedReset,
        requestID: String
    ) async -> ClaimResult {
        let discovery = self.discovery
        let options = source.options
        guard let discovered = await loadOffMainActor({ discovery.discover(options) }) else {
            AppLog.warn(
                LogTag.plugin("antigravity"),
                "banked reset claim stopped: language server is no longer running"
            )
            return .failed
        }
        for endpoint in AntigravityUsageClient.lsEndpoints(discovered) {
            guard
                let summary = await usageClient.callLS(
                    scheme: endpoint.scheme,
                    port: endpoint.port,
                    csrf: discovered.csrf,
                    method: "RetrieveUserQuotaSummary"
                ),
                (200..<300).contains(summary.statusCode),
                AntigravityUsageMapper.parseQuotaSummary(summary.body, logWarnings: false) != nil
            else { continue }
            return await checkedClaim(summary.body, displayed: displayed) {
                // 확인한 endpoint에만 요청. 실패해도 다른 endpoint로 넘기지 않음.
                guard
                    let response = await usageClient.claimBankedResetLS(
                        scheme: endpoint.scheme,
                        port: endpoint.port,
                        csrf: discovered.csrf,
                        resetID: displayed.resetID,
                        requestID: requestID
                    )
                else { return false }
                guard (200..<300).contains(response.statusCode) else {
                    AppLog.warn(LogTag.plugin("antigravity"), "ClaimBankedQuotaReset HTTP \(response.statusCode)")
                    return false
                }
                return true
            }
        }
        AppLog.warn(LogTag.plugin("antigravity"), "banked reset claim stopped: quota summary unavailable")
        return .failed
    }

    // MARK: - Cloud Code

    private func claimViaCloudCode(
        base: String,
        loginKey: Data,
        displayed: AntigravityBankedReset,
        requestID: String
    ) async -> ClaimResult {
        let authStore = self.authStore
        guard let keychainToken = try? await loadOffMainActor({ try authStore.loadKeychainToken() }),
            keychainToken.bankedResetLoginKey == loginKey
        else {
            AppLog.warn(LogTag.plugin("antigravity"), "banked reset claim stopped: could not verify displayed sign-in")
            return ClaimResult(outcome: .failed, loginChanged: true)
        }
        var tokens: [String] = []
        if let access = keychainToken.accessToken, authStore.isUsable(expiry: keychainToken.expiry) {
            tokens.append(access)
        }
        if let cached = await loadOffMainActor({ authStore.loadCachedToken(matching: keychainToken) }),
            !tokens.contains(cached)
        {
            tokens.append(cached)
        }
        for token in tokens {
            if let result = await attempt(
                base: base,
                token: token,
                loginKey: loginKey,
                displayed: displayed,
                requestID: requestID
            ) {
                return result
            }
        }
        // 모든 토큰이 거부되었거나 없을 때만 갱신. 거부된 요청은 실행되지 않으므로 같은 요청 ID로 재시도 가능.
        guard let refreshToken = keychainToken.refreshToken,
            case .refreshed(let accessToken, let expiresIn) = await usageClient.refreshGoogleToken(refreshToken)
        else {
            AppLog.warn(LogTag.plugin("antigravity"), "banked reset claim stopped: credentials were rejected")
            return .failed
        }
        await loadOffMainActor {
            authStore.cacheToken(accessToken, expiresIn: expiresIn, sourceRefreshToken: refreshToken)
        }
        return await attempt(
            base: base,
            token: accessToken,
            loginKey: loginKey,
            displayed: displayed,
            requestID: requestID
        ) ?? .failed
    }

    /// nil은 요약 조회가 인증 오류로 거부됨 — 사용 요청은 보내지 않은 상태.
    private func attempt(
        base: String,
        token: String,
        loginKey: Data,
        displayed: AntigravityBankedReset,
        requestID: String
    ) async -> ClaimResult? {
        switch await usageClient.cloudCode(
            base: base,
            path: AntigravityUsageClient.quotaSummaryPath,
            token: token,
            payload: Data("{}".utf8)
        ) {
        case .authFailed:
            return nil
        case .unavailable:
            return .failed
        case .ok(let body):
            guard AntigravityUsageMapper.parseQuotaSummary(body, logWarnings: false) != nil else { return .failed }
            return await checkedClaim(body, displayed: displayed, loginKey: loginKey) {
                let payload = AntigravityUsageClient.bankedResetClaimBody(
                    resetID: displayed.resetID,
                    requestID: requestID
                )
                switch await usageClient.cloudCode(
                    base: base,
                    path: AntigravityUsageClient.claimBankedResetPath,
                    token: token,
                    payload: payload
                ) {
                case .ok: return true
                case .authFailed, .unavailable: return false
                }
            }
        }
    }
}

extension AntigravityAuthStore {
    func matchesBankedResetLogin(_ expected: Data) async -> Bool {
        guard let current = try? await loadOffMainActor({ try self.loadKeychainToken() }) else { return false }
        return current.bankedResetLoginKey == expected
    }
}
