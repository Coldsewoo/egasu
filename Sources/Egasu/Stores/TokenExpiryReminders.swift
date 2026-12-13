import Foundation
import Observation

/// 수동 재로그인이 필요한 인증의 사전 안내. 사용량 조회 실패와 분리.
struct TokenExpiryNotice: Equatable {
    let label: String
    let message: String
    fileprivate let dismissalKey: String
    fileprivate let expiresAt: Date
}

@MainActor
@Observable
final class TokenExpiryReminders {
    private static let storageKey = "openusage.tokenExpiryDismissals.v1"
    private let defaults: UserDefaults
    private var dismissed: [String: Date]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        dismissed = defaults.dictionary(forKey: Self.storageKey) as? [String: Date] ?? [:]
    }

    func notice(
        for snapshot: ProviderSnapshot,
        profileID: String?,
        now: Date
    ) -> TokenExpiryNotice? {
        guard let expiry = snapshot.credentialExpiry, snapshot.authenticationIssue == nil,
            snapshot.refreshFailure == nil, let observed = snapshot.liveQuotaObservedAt, observed <= now
        else { return nil }
        let remaining = expiry.timeIntervalSince(now)
        guard remaining > 0, remaining <= 48 * 3600 else { return nil }

        // 공유 홈과 저장 카드 사이를 옮겨도 같은 등록 계정의 단계별 닫기 유지.
        let family = ProviderAccountID.family(of: snapshot.providerID)
        let account =
            profileID.map { AccountUsageCardPlanner.cardID(family: family, profileID: $0) }
            ?? snapshot.providerID
        let key = account + (remaining <= 12 * 3600 ? ".12" : ".48")
        guard dismissed[key] != expiry else { return nil }
        let duration =
            remaining >= 3600
            ? L10n.metrics("%lldh", Int(ceil(remaining / 3600)))
            : L10n.metrics("%lldm", Int(ceil(remaining / 60)))
        let message = L10n.dashboard("%@ token expires in %@.", snapshot.displayName, duration)
        return TokenExpiryNotice(
            label: L10n.dashboard("Token expires in %@", duration),
            message: profileID == nil
                ? message + " " + L10n.dashboard("Sign in again using the %@ CLI.", snapshot.displayName)
                : message,
            dismissalKey: key,
            expiresAt: expiry
        )
    }

    func dismiss(_ notice: TokenExpiryNotice, now: Date = Date()) {
        dismissed = dismissed.filter { $0.value > now }
        dismissed[notice.dismissalKey] = notice.expiresAt
        defaults.set(dismissed, forKey: Self.storageKey)
    }
}
