import Foundation

/// Claude·Antigravity의 실제 보유 목록으로만 예약. 저장된 지표나 다른 Mac의 이력은 사용하지 않음.
@MainActor
final class ProviderCreditExpiryReminders {
    static let prefix = "egasu.provider-credit-expiry."

    private let settings: NotificationSettingsStore
    private let scheduler: ScheduledReminders
    private let isEnabled: (String) -> Bool
    private let now: () -> Date

    private struct Inventory {
        let observedAt: Date
        let expiries: [Date]
    }

    private var claudeCards: [String: (account: String, name: () -> String)] = [:]
    private var claudeInventory: [String: Inventory] = [:]
    private var banked: AntigravityBankedResetState?
    private var claimedAt: Date?

    init(
        settings: NotificationSettingsStore,
        scheduler: ScheduledReminders = ScheduledReminders(prefix: ProviderCreditExpiryReminders.prefix),
        now: @escaping () -> Date = Date.init,
        isEnabled: @escaping (String) -> Bool
    ) {
        self.settings = settings
        self.scheduler = scheduler
        self.now = now
        self.isEnabled = isEnabled
        settings.onProviderCreditExpiryChange = { [weak self] in self?.reconcile() }
        reconcile()
    }

    func invalidate(_ ids: Set<String>?) {
        // nil은 활성 목록 변경. 다시 켜더라도 새 조회 전까지 이전 로그인으로 예약하지 않음.
        claudeCards = claudeCards.filter { isEnabled($0.key) && ids?.contains($0.key) != true }
        if !isEnabled("antigravity") || ids?.contains("antigravity") == true {
            banked = nil
            claimedAt = nil
        }
        reconcile()
    }

    func invalidateBankedLogin(_ origin: AntigravityBankedResetOrigin) {
        guard banked?.origin.scope == origin.scope else { return }
        invalidate(["antigravity"])
    }

    func receivedSnapshot(_ snapshot: ProviderSnapshot, catalogIdentity: String?, accountName: (() -> String?)? = nil) {
        let card = snapshot.providerID
        let family = ProviderAccountID.family(of: card)
        guard family == "claude" || card == "antigravity" else { return }
        guard isEnabled(card) else { return invalidate([card]) }
        if snapshot.authenticationIssue != nil {
            // 언어 서버에서 확인한 보유량은 타이머용 Cloud Code 인증과 독립.
            guard card == "antigravity", snapshot.liveQuotaObservedAt != nil,
                case .languageServer = snapshot.antigravityBankedResets?.origin
            else { return invalidate([card]) }
        }
        guard let observedAt = snapshot.liveQuotaObservedAt else { return }

        if card == "antigravity" {
            let incoming = snapshot.antigravityBankedResets
            // 다른 로그인이나 언어 서버의 조회에는 이전 사용 시각을 적용하지 않음.
            if let claimedAt, snapshot.refreshedAt < claimedAt,
                incoming == nil || incoming?.origin.scope == banked?.origin.scope
            {
                return
            }
            banked = incoming
            claimedAt = nil
        } else {
            guard let account = snapshot.liveQuotaAccountKey,
                QuotaResetReminders.accountIdentity(for: snapshot, catalogIdentity: catalogIdentity) == account
            else { return invalidate([card]) }
            let name = catalogIdentity == nil ? nil : accountName
            let fallback = snapshot.displayName
            claudeCards[card] = (account, { name?() ?? fallback })
            // 같은 계정·조직의 여러 카드 중 최신 정상 목록을 공유. 미제공과 실제 0개를 구분.
            if let credits = snapshot.claudeResetCredits,
                claudeInventory[account].map({ $0.observedAt <= observedAt }) ?? true
            {
                claudeInventory[account] = Inventory(
                    observedAt: observedAt,
                    expiries: credits.compactMap(\.expiresAt)
                )
            }
        }
        reconcile()
    }

    /// 사용 직전 같은 출처에서 확인한 목록에 확정된 사용 결과를 반영.
    func updateAfterClaim(_ state: AntigravityBankedResetState) {
        guard banked?.origin == state.origin, isEnabled("antigravity") else { return }
        banked = state
        claimedAt = now()
        reconcile()
    }

    private func reconcile() {
        var desired: [ScheduledReminder] = []
        var names: [String: String] = [:]
        for card in claudeCards.keys.sorted().reversed() {
            if let details = claudeCards[card] { names[details.account] = details.name() }
        }
        claudeInventory = claudeInventory.filter { names[$0.key] != nil }
        if settings.claudeCreditExpiry {
            for (account, inventory) in claudeInventory {
                guard let name = names[account] else { continue }
                desired += reminders(
                    inventory.expiries,
                    key: "claude.\(account)",
                    title: L10n.settings("Claude Reset Credit Expiry"),
                    subtitle: name
                )
            }
        }
        if settings.antigravityCreditExpiry, let banked {
            // 언어 서버 응답에는 로그인 신원이 없어 다른 출처의 계정명을 붙이지 않음.
            desired += reminders(
                banked.resets.compactMap { $0.availableCount > 0 ? $0.expiresAt : nil },
                key: "antigravity",
                title: L10n.settings("Antigravity Banked Reset Expiry"),
                subtitle: "Antigravity"
            )
        }
        scheduler.reconcile(desired)
    }

    private func reminders(_ dates: [Date], key: String, title: String, subtitle: String) -> [ScheduledReminder] {
        let current = now()
        var reminders: [ScheduledReminder] = []
        for second in Set(dates.map { floor($0.timeIntervalSince1970) }) {
            for hours in [24, 12] {
                let fire = Date(timeIntervalSince1970: second - Double(hours * 3600))
                guard fire > current else { continue }
                reminders.append(
                    ScheduledReminder(
                        id: "\(Self.prefix)\(key).\(Int(second)).\(hours)",
                        date: fire,
                        title: title,
                        subtitle: subtitle,
                        body: L10n.settings("One or more unused resets expire in %lld hours.", hours)
                    )
                )
            }
        }
        return reminders
    }
}
