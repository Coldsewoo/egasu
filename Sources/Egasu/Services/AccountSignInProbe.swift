import Foundation

/// 등록 계정의 로컬 인증 준비 상태 확인.
/// 저장 스냅샷의 계정 신원과 인증 형식만 검사하므로 서버의 인증 성공 여부와 별개.
/// 선택된 Claude 계정은 일반 터미널과 같은 공유 홈의 공식 CLI 인증도 같은 신원이어야 함.
struct AccountSignInProbe: Sendable {
    enum State: Equatable, Sendable {
        /// 저장 스냅샷의 신원이 등록 계정과 일치하고 사용 가능한 인증 형식 보유.
        case ready(identityKey: String, label: String?, codexAccountKey: String? = nil)
        /// 등록 계정의 인증으로 확인할 수 있는 로그인 스냅샷 부재.
        case needsSignIn
        /// 승인·잠금 등으로 스냅샷 확인 불가 — 전환 시 승인 창을 허용해 재확인 가능.
        case readFailed(String)
        /// 셸 설정을 확인할 수 없어 Keychain 승인으로는 해결할 수 없는 상태.
        case routeUnavailable(String)

        var isReady: Bool {
            if case .ready = self { return true }
            return false
        }
    }

    var environment: EnvironmentReading
    var keychain: KeychainAccessing
    var homeDirectory: @Sendable () -> URL

    init(
        environment: EnvironmentReading = ProcessEnvironmentReader(),
        keychain: KeychainAccessing = SecurityKeychainAccessor(),
        homeDirectory: @escaping @Sendable () -> URL = { FileManager.default.homeDirectoryForCurrentUser }
    ) {
        self.environment = environment
        self.keychain = keychain
        self.homeDirectory = homeDirectory
    }

    func state(for profile: AccountProfile, isSelected: Bool = false, allowInteraction: Bool = false) -> State {
        let switcher = AccountCredentialSwitcher(
            keychain: keychain,
            environment: environment,
            homeDirectory: homeDirectory()
        )
        let snapshot: AccountCredentialVault.Entry?
        do {
            snapshot = try switcher.loadSnapshot(for: profile, allowInteraction: allowInteraction)
        } catch AccountCredentialVaultError.missingEntry {
            return .needsSignIn
        } catch {
            AppLog.error(
                .auth,
                "account snapshot read failed during readiness probe: category=\(ErrorCategory.classify(error).rawValue)"
            )
            return .readFailed(UserFacingErrors.message(error))
        }
        guard let snapshot,
            let (identityKey, label) = switcher.identity(of: snapshot, family: profile.family),
            identityKey == profile.identityKey
        else {
            return .needsSignIn
        }
        if isSelected, profile.family == "claude" {
            let shared: AccountCredentialVault.Entry?
            do {
                shared = try switcher.readSharedClaudeAuthenticationForReadiness(allowInteraction: allowInteraction)
            } catch {
                AppLog.error(
                    .auth,
                    "shared Claude home read failed during readiness probe: category=\(ErrorCategory.classify(error).rawValue)"
                )
                if error is AccountCredentialSwitcher.Error { return .needsSignIn }
                if error is ClaudeSharedLoginRoute.UnrecognizedSetup {
                    return .routeUnavailable(UserFacingErrors.message(error))
                }
                return .readFailed(UserFacingErrors.message(error))
            }
            guard let shared,
                switcher.identity(of: shared, family: profile.family)?.identityKey == profile.identityKey
            else {
                return .needsSignIn
            }
        }
        let codexAccountKey =
            profile.family == "codex" ? CodexResetClaimBinding.verifiedAccountKey(for: snapshot.credential) : nil
        return .ready(identityKey: identityKey, label: label, codexAccountKey: codexAccountKey)
    }
}
