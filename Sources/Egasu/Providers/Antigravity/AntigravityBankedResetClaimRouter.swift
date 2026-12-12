import SwiftUI

/// Antigravity 카드마다 해당 provider의 인증·클라이언트로만 초기화권 사용.
@MainActor
final class AntigravityBankedResetClaimRouter {
    private struct ResetKey: Hashable {
        let cardID: String
        let origin: AntigravityBankedResetOrigin
        let resetID: String
        let expiresAt: Date?

        /// 언어 서버는 로그인을 식별할 수 없어 다른 출처의 같은 초기화권과 구분 불가.
        func blocks(_ other: ResetKey) -> Bool {
            guard cardID == other.cardID, resetID == other.resetID, origin != other.origin else { return false }
            if let expiresAt, let otherExpiry = other.expiresAt, expiresAt != otherExpiry { return false }
            if case .cloudCode(_, let login) = origin, case .cloudCode(_, let otherLogin) = other.origin {
                return login == otherLogin
            }
            return true
        }
    }

    private var claimersByCard: [String: AntigravityBankedResetClaimer] = [:]
    /// 서버 처리 여부가 불명확한 사용 요청은 같은 출처와 요청 ID로만 재시도.
    private var pending: [ResetKey: String] = [:]
    private var activeCards: Set<String> = []
    var onInventory: ((AntigravityBankedResetState) -> Void)?
    var onLoginChanged: ((AntigravityBankedResetOrigin) -> Void)?
    private let refreshAfterClaim: (String) async -> Void
    private let makeRequestID: () -> String

    init(
        providers: [AntigravityProvider],
        refreshAfterClaim: @escaping (String) async -> Void,
        makeRequestID: @escaping () -> String = { UUID().uuidString }
    ) {
        self.refreshAfterClaim = refreshAfterClaim
        self.makeRequestID = makeRequestID
        reconfigure(providers: providers)
    }

    /// 현재 카탈로그로 교체 — 이탈한 카드는 사용 불가.
    func reconfigure(providers: [AntigravityProvider]) {
        claimersByCard = Dictionary(
            providers.map { provider in
                (
                    provider.provider.id,
                    AntigravityBankedResetClaimer(
                        usageClient: provider.usageClient,
                        discovery: provider.discovery,
                        authStore: provider.authStore
                    )
                )
            },
            uniquingKeysWith: { _, last in last }
        )
    }

    /// 카드의 전체 보유 목록을 갱신하므로 같은 카드의 사용 요청은 한 번에 하나만 허용.
    func claimAction(
        for cardID: String,
        state: AntigravityBankedResetState
    ) -> ((String) async -> ResetClaimOutcome)? {
        guard claimersByCard[cardID] != nil else { return nil }
        return { [weak self] resetID in
            guard let self, let claimer = self.claimersByCard[cardID],
                let displayed = state.resets.first(where: { $0.resetID == resetID && $0.claimable }),
                self.activeCards.insert(cardID).inserted
            else { return .failed }
            defer { self.activeCards.remove(cardID) }
            let now = claimer.authStore.now()
            guard !displayed.isExpired(at: now) else { return .noCredit }
            self.pending = self.pending.filter { ($0.key.expiresAt ?? .distantFuture) > now }
            let key = ResetKey(cardID: cardID, origin: state.origin, resetID: resetID, expiresAt: displayed.expiresAt)
            if self.pending.keys.contains(where: { $0.blocks(key) }) {
                AppLog.warn(LogTag.plugin("antigravity"), "banked reset retry stopped: origin changed")
                return .failed
            }
            let retry = self.pending[key]
            let requestID = retry ?? self.makeRequestID()
            let result = await claimer.claim(displayed, requestID: requestID, origin: state.origin)
            let outcome = result.outcome
            // 사전 조회에서 일시적으로 사용할 수 없어도 이전 요청의 처리 여부는 미확정.
            if result.submissionUnconfirmed {
                self.pending[key] = requestID
            } else if outcome == .success {
                self.pending[key] = nil
            }
            if result.loginChanged {
                self.onLoginChanged?(state.origin)
            } else if let resets = result.resets, retry == nil || outcome != .success {
                // 재시도 성공은 이전 요청의 응답일 수 있어 재조회 전까지 추가 차감하지 않음.
                self.onInventory?(.init(resets: resets, origin: state.origin))
            }
            if result.loginChanged || outcome == .success || result.resets != nil {
                let refreshAfterClaim = self.refreshAfterClaim
                Task { await refreshAfterClaim(cardID) }
            }
            return outcome
        }
    }
}

/// `nil`(미리보기·공유 렌더)이면 초기화권 상세는 읽기 전용.
private struct AntigravityBankedResetClaimRouterKey: EnvironmentKey {
    static let defaultValue: AntigravityBankedResetClaimRouter? = nil
}

extension EnvironmentValues {
    var antigravityBankedResetClaim: AntigravityBankedResetClaimRouter? {
        get { self[AntigravityBankedResetClaimRouterKey.self] }
        set { self[AntigravityBankedResetClaimRouterKey.self] = newValue }
    }
}
