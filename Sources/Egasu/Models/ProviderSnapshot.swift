import Foundation

enum QuotaRecoveryScope: Hashable, Sendable {
    case account, team, unverified
}

/// 프로바이더 조회 한 번의 정규화 결과와 관측 시각.
struct ProviderSnapshot: Hashable, Sendable, Codable {
    let providerID: String
    /// 조회 시점의 프로바이더 이름. 계정 이름은 신뢰된 로컬 CLI 복사본에만 적용하고 캐시·iCloud에서 제외.
    /// 앱 카드와 브라우저 HTTP 응답은 계정과 무관한 고정 프로바이더 제목 사용.
    var displayName: String
    var plan: String?
    var lines: [MetricLine]
    /// 카드의 키별 사용액과 분리된 계정 전체 기간 합계 — 지원 provider만 사용.
    var totalSpendLines: [MetricLine]?
    /// 전용 기간 통계의 기준 시각 — 한도 조회 시각과 별도 보존.
    var totalSpendRefreshedAt: Date? = nil
    var refreshedAt: Date
    /// 이 Mac에서 수집한 일별 사용 이력. 다른 기기의 이력은 표시 단계에서만 결합하고 캐시에서 제외.
    var usageHistory: ProviderUsageHistory?
    /// 성공 snapshot에 실리는 non-blocking 알림 (예: scope 부족 시 재로그인 안내).
    /// refresh는 성공 상태 — provider header의 amber triangle로 표출, snapshot과 함께 cache, 해소 시 다음 refresh에서 제거.
    var warning: String?
    /// 오류 snapshot 전용 telemetry 분류 bucket (non-PII).
    /// 성공 시 항상 nil, 오류 snapshot은 cache되지 않아 미영속.
    var errorCategory: ErrorCategory?
    var authenticationIssue: ProviderAuthenticationIssue?
    /// 사용자가 다시 로그인해야 하는 인증의 만료 시각. 자동 갱신 대상과 디스크 캐시·공유 출력에서 제외.
    var credentialExpiry: Date?
    /// 조회 중 확인된 인증 변경. 현재 요청의 한도 무효화에만 사용.
    private(set) var invalidatesQuotaIdentity = false
    var errorPresentation: LocalizedMessage? = nil
    var warningPresentation: [LocalizedMessage]?
    var metricPresentations: [String: LocalizedMessage]?
    /// 성공한 응답에 포함된 부분 실패 여부 — 이전 cache의 누락 필드는 nil.
    var isDegraded: Bool?
    /// 응답에서 일부 구독 한도를 읽지 못한 기간. 독립적인 로컬 사용 이력 오류는 제외.
    var incompleteQuotaWindows: Set<SoftLimitWindow>?
    /// 일부 조회만 실패했을 때 원본 오류에서 얻은 분류. 현재 갱신의 진단에만 사용.
    var reportedPartialFailure: ErrorCategory?
    /// 실제 quota 응답 시각 — 내부 last-good 재사용 시 제거, nil이면 자동 취소 판정 제외.
    var liveQuotaObservedAt: Date?
    /// 현재 quota 응답에서 확인한 계정. 디스크 캐시·공유 출력에서 제외.
    var liveQuotaAccountKey: String?
    /// 계정 단독 한도가 아닌 행의 집계 범위. 현재 응답의 회복 판정에만 사용.
    var quotaRecoveryScopes: [String: QuotaRecoveryScope] = [:]
    /// 마지막 정상 한도 조회 시각 — 캐시 재사용 중에도 보존하며 자동 전환용 관측과 구분.
    var quotaObservedAt: Date?
    /// 검증한 Codex 기본 한도와 등록 신원. 표시용 대체값·디스크 캐시와 분리.
    var codexSwitchQuota: AccountSwitchQuota?
    var codexSwitchIdentity: String?
    var legacyClaudeSwitchIdentity: LegacyClaudeRecommendationIdentity?
    var usageRetryAfter: Date?

    var freshnessDate: Date { quotaObservedAt ?? refreshedAt }
    /// 실제 성공 응답의 인증 연결. 디스크 캐시·공유 출력에서 제외하여 재실행 후 fresh 조회 전 소비 금지.
    var codexResetClaimBinding: CodexResetClaimBinding?
    /// 자동 사용 직전 재검증할 원본 ID와 만료 시각. 디스크 캐시·공유 출력에서 제외.
    var codexResetCredits: [CodexResetCredit] = []
    /// 현재 Claude 응답의 종류별 초기화권. 조회 불가와 보유량 0개를 구분하고 저장하지 않음.
    var claudeResetCredits: [ClaudeResetCredit]?
    /// 현재 응답의 Antigravity 초기화권과 출처. 디스크 캐시·공유 출력에서 제외하여 재실행 후 fresh 조회 전 사용 금지.
    var antigravityBankedResets: AntigravityBankedResetState?
    /// 화면 한도와 별도로 확인한 실행용 관측 시각. 현재 갱신에서만 사용.
    var usageTimerObservedAt: Date? = nil
    /// 조회에 사용한 계정 식별 키 — 캐시 귀속 정보에만 저장하고 공유 응답에서 제외.
    var producedByIdentityKey: String? = nil

    private enum CodingKeys: String, CodingKey {
        case providerID, displayName, plan, lines, totalSpendLines, totalSpendRefreshedAt, refreshedAt, usageHistory,
            warning
        case errorCategory, authenticationIssue, isDegraded, incompleteQuotaWindows, liveQuotaObservedAt
        case quotaObservedAt, usageRetryAfter, warningPresentation, metricPresentations
    }

    init(
        providerID: String,
        displayName: String,
        plan: String? = nil,
        lines: [MetricLine],
        totalSpendLines: [MetricLine]? = nil,
        refreshedAt: Date = Date(),
        usageHistory: ProviderUsageHistory? = nil,
        warning: String? = nil,
        errorCategory: ErrorCategory? = nil,
        authenticationIssue: ProviderAuthenticationIssue? = nil,
        errorPresentation: LocalizedMessage? = nil,
        warningPresentation: [LocalizedMessage]? = nil,
        metricPresentations: [String: LocalizedMessage]? = nil,
        isDegraded: Bool? = nil,
        incompleteQuotaWindows: Set<SoftLimitWindow>? = nil,
        liveQuotaObservedAt: Date? = nil,
        liveQuotaAccountKey: String? = nil,
        quotaObservedAt: Date? = nil,
        usageRetryAfter: Date? = nil,
        codexResetClaimBinding: CodexResetClaimBinding? = nil
    ) {
        self.providerID = providerID
        self.displayName = displayName
        self.plan = plan
        self.lines = lines
        self.totalSpendLines = totalSpendLines
        self.refreshedAt = refreshedAt
        self.usageHistory = usageHistory
        self.warning = warning
        self.errorCategory = errorCategory
        self.authenticationIssue = authenticationIssue
        self.errorPresentation = errorPresentation
        self.warningPresentation = warningPresentation ?? warning.map { [LocalizedMessage($0)] }
        self.metricPresentations = metricPresentations
        self.isDegraded = isDegraded
        self.incompleteQuotaWindows = incompleteQuotaWindows
        self.liveQuotaObservedAt = liveQuotaObservedAt
        self.liveQuotaAccountKey = liveQuotaAccountKey
        self.quotaObservedAt = quotaObservedAt
        self.usageRetryAfter = usageRetryAfter
        self.codexResetClaimBinding = codexResetClaimBinding
    }

    var localizedWarning: String? {
        guard let warning else { return nil }
        return warningPresentation?.map(\.localized).joined(separator: " ") ?? warning
    }

    /// 부분 조회의 원인은 응답 상태로 판정. 사용자에게 표시하는 경고 문구는 진단 분류에서 제외.
    var partialRefreshErrorCategory: ErrorCategory? {
        if let reportedPartialFailure { return reportedPartialFailure }
        if usageRetryAfter != nil && liveQuotaObservedAt == nil { return .rateLimited }
        if incompleteQuotaWindows?.isEmpty == false { return .decoding }
        return nil
    }

    /// 모든 행이 오류일 때만 전체 조회 실패로 판정.
    var refreshFailure: ProviderRefreshFailure? {
        guard !lines.isEmpty, lines.allSatisfy(\.isError) else { return nil }
        let message: String
        if case .badge(_, let text, _, _) = lines[0] {
            message = text
        } else {
            message = "Refresh failed"
        }
        return ProviderRefreshFailure(
            message: [message, warning].compactMap { $0 }.joined(separator: " "),
            category: errorCategory ?? .other,
            authenticationIssue: authenticationIssue,
            presentation: errorPresentation ?? warning.map { _ in .verbatim(message) },
            warningPresentations: warningPresentation ?? warning.map { [.verbatim($0)] } ?? []
        )
    }

    func line(label: String) -> MetricLine? {
        lines.first { $0.label == label }
    }

    mutating func invalidateQuotaIdentity() {
        invalidatesQuotaIdentity = true
        liveQuotaAccountKey = nil
        legacyClaudeSwitchIdentity = nil
    }

    /// `error(provider:message:)`의 성공 경로 대응 — provider에서 `providerID`/`displayName` 파생.
    /// `refreshedAt` 필수 — 각 호출이 자신의 `now()` 전달.
    static func make(
        provider: Provider,
        plan: String?,
        lines: [MetricLine],
        totalSpendLines: [MetricLine]? = nil,
        refreshedAt: Date,
        usageHistory: ProviderUsageHistory? = nil,
        warning: String? = nil,
        warningPresentation: [LocalizedMessage]? = nil,
        metricPresentations: [String: LocalizedMessage]? = nil,
        authenticationIssue: ProviderAuthenticationIssue? = nil,
        isDegraded: Bool? = nil,
        incompleteQuotaWindows: Set<SoftLimitWindow>? = nil,
        liveQuotaObservedAt: Date? = nil,
        liveQuotaAccountKey: String? = nil,
        quotaObservedAt: Date? = nil,
        usageRetryAfter: Date? = nil,
        codexResetClaimBinding: CodexResetClaimBinding? = nil
    ) -> ProviderSnapshot {
        ProviderSnapshot(
            providerID: provider.id,
            displayName: provider.displayName,
            plan: plan,
            lines: lines,
            totalSpendLines: totalSpendLines,
            refreshedAt: refreshedAt,
            usageHistory: usageHistory,
            warning: warning,
            authenticationIssue: authenticationIssue,
            warningPresentation: warningPresentation,
            metricPresentations: metricPresentations,
            isDegraded: isDegraded,
            incompleteQuotaWindows: incompleteQuotaWindows,
            liveQuotaObservedAt: liveQuotaObservedAt,
            liveQuotaAccountKey: liveQuotaAccountKey,
            quotaObservedAt: quotaObservedAt,
            usageRetryAfter: usageRetryAfter,
            codexResetClaimBinding: codexResetClaimBinding
        )
    }

    /// 사용자 표시 문구와 진단용 오류 분류를 분리해 실패 응답 생성.
    static func error(provider: Provider, error: Error) -> ProviderSnapshot {
        var snapshot = Self.error(
            provider: provider,
            message: error.localizedDescription,
            category: ErrorCategory.classify(error),
            authenticationIssue: ProviderAuthenticationIssue(error: error),
            presentation: UserFacingErrors.presentation(error)
        )
        if (error as? CodexAuthError) == .credentialsChanged || (error as? ClaudeAuthError) == .credentialsChanged {
            snapshot.invalidateQuotaIdentity()
        }
        return snapshot
    }

    static func error(
        provider: Provider,
        message: String,
        category: ErrorCategory? = nil,
        authenticationIssue: ProviderAuthenticationIssue? = nil,
        presentation: LocalizedMessage? = nil
    ) -> ProviderSnapshot {
        ProviderSnapshot(
            providerID: provider.id,
            displayName: provider.displayName,
            lines: [.badge(label: MetricLine.errorBadgeLabel, text: message, colorHex: "#EF4444")],
            errorCategory: category,
            authenticationIssue: authenticationIssue,
            errorPresentation: presentation
        )
    }
}
