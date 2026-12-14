import Foundation

/// 표시한 사용량의 인증 출처·주체를 고정. 신원 미해석 토큰은 같은 인증 사본에만 소비 허용.
struct CodexResetClaimBinding: Hashable, Sendable {
    let source: CodexAuthState.Source
    private let accountID: String?
    private let identity: Identity

    private enum Identity: Hashable, Sendable {
        case account(String, userID: String?)
        case credential(Data)
    }

    init?(authState: CodexAuthState) {
        guard let identity = Self.identity(for: authState.auth) else { return nil }
        source = authState.source
        accountID = authState.auth.tokens?.accountID
        self.identity = identity
    }

    private static func identity(for auth: CodexAuth) -> Identity? {
        guard let tokens = auth.tokens, tokens.accessToken?.isEmpty == false else { return nil }
        let payloads = [tokens.accessToken, tokens.idToken].compactMap { $0.flatMap(ProviderParse.jwtPayload) }
        let subjects = payloads.compactMap {
            ($0["sub"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        }
        let claims = payloads.compactMap { $0["https://api.openai.com/auth"] as? [String: Any] }
        let users = claims.flatMap { [$0["chatgpt_user_id"], $0["user_id"]] }.compactMap {
            ($0 as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        }
        let workspaces = (claims + payloads).compactMap { $0["chatgpt_account_id"] as? String }
        let accounts = (workspaces + [tokens.accountID].compactMap { $0 }).compactMap {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty?.lowercased()
        }
        guard Set(subjects).count <= 1, Set(accounts).count <= 1, Set(users).count <= 1 else { return nil }
        // ID 토큰은 충돌 검사에만 사용. 액세스 토큰이 증명하지 못한 주체로 토큰 교체를 허용하지 않음.
        var accessIdentity = auth
        accessIdentity.tokens?.idToken = nil
        if let account = CodexWeeklyTimerIdentity.accountKey(for: accessIdentity) {
            return .account(account, userID: users.first)
        } else if let fingerprint = CodexWeeklyTimerIdentity.generationFingerprint(for: auth) {
            return .credential(fingerprint)
        } else {
            return nil
        }
    }

    /// 액세스 토큰에서 검증한 계정만 사용. 자격 증명 사본의 지문은 계정 간 비교에서 제외.
    var verifiedAccountKey: String? {
        guard case .account(let key, _) = identity else { return nil }
        return key
    }

    /// 자동 사용은 요청 헤더로 워크스페이스를 명시할 수 있을 때만 허용.
    var automaticWorkspaceID: String? {
        guard verifiedAccountKey != nil, let accountID, !accountID.isEmpty,
            accountID.utf8.allSatisfy({ (33...126).contains($0) })
        else { return nil }
        return accountID.lowercased()
    }

    /// 저장 원문도 조회와 같은 사용자·워크스페이스 규칙으로 대조.
    static func verifiedAccountKey(for credential: String) -> String? {
        guard let auth = CodexAuthStore.parseAuth(credential), case .account(let key, _) = identity(for: auth) else {
            return nil
        }
        return key
    }

    func matches(_ authState: CodexAuthState) -> Bool {
        Self(authState: authState) == self
    }
}
