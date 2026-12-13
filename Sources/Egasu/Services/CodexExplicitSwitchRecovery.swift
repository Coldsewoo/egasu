import Foundation

/// 명시적 Codex 전환은 저장본을 검증하고 공유 로그인 전환 뒤 중단 거래 확정.
@MainActor
enum CodexExplicitSwitchRecovery {
    struct Plan {
        let transaction: AccountIdentityReplacement
        let profile: AccountProfile
        let snapshot: AccountCredentialVault.Entry?
        let hasReplacement: Bool

        var resolvedProfile: AccountProfile {
            var resolved = profile
            resolved.identityKey = hasReplacement ? transaction.replacementIdentityKey : transaction.previousIdentityKey
            return resolved
        }
    }

    static func prepare(in store: AccountProfilesStore, using switcher: AccountCredentialSwitcher) throws -> Plan? {
        guard let transaction = try store.pendingIdentityReplacement(),
            let profile = store.profile(id: transaction.profileID), profile.family == "codex"
        else { return nil }
        let snapshot = try switcher.loadSnapshot(for: profile, allowInteraction: true)
        let identity = snapshot.flatMap { switcher.identity(of: $0, family: "codex")?.identityKey }
        let hasReplacement = try transaction.hasSavedCodexReplacement(snapshot, identity: identity)
        if let snapshot { try switcher.writeWorkspaceAuthentication(snapshot, for: profile) }
        return Plan(transaction: transaction, profile: profile, snapshot: snapshot, hasReplacement: hasReplacement)
    }

    static func apply(
        _ plan: Plan,
        to selected: AccountProfile,
        in store: AccountProfilesStore,
        using switcher: AccountCredentialSwitcher
    ) throws {
        let target = plan.profile.id == selected.id ? plan.resolvedProfile : selected
        let preferred = store.preferredProfile(family: "codex")
        let previous = plan.profile.id == preferred?.id ? nil : preferred
        let change = try switcher.switchAuthentication(
            to: target,
            from: previous,
            validateTarget: { entry in
                if target.id == plan.profile.id, entry != plan.snapshot { throw CodexAuthError.credentialsChanged }
            }
        )
        try commitSelection(target, in: store, change: change) {
            try complete(plan, in: store, using: switcher)
        }
    }

    static func commitSelection(
        _ target: AccountProfile,
        in store: AccountProfilesStore,
        change: CodexSwitchChange?,
        completeRecovery: () throws -> Void = {}
    ) throws {
        let preferred = store.preferredProfile(family: "codex")
        do {
            try store.commitPreferredSelection(family: "codex", profileID: target.id)
            try completeRecovery()
        } catch {
            change?.rollback()
            if let preferred, preferred.id != target.id,
                store.preferredProfileID(family: "codex") == target.id
            {
                do {
                    try store.commitPreferredSelection(family: "codex", profileID: preferred.id)
                } catch {
                    AppDiagnostics.failure(
                        .accountRollback,
                        error: error,
                        providerID: "codex",
                        localContext: "restore Codex account selection"
                    )
                }
            }
            throw error
        }
    }

    /// 준비 시점과 같은 거래·저장 인증일 때만 계정 신원과 복구 기록 확정.
    static func complete(_ plan: Plan, in store: AccountProfilesStore, using switcher: AccountCredentialSwitcher) throws
    {
        guard try store.pendingIdentityReplacement() == plan.transaction,
            try switcher.loadSnapshot(for: plan.profile, allowInteraction: true)
                .map(AccountIdentityReplacement.CodexGeneration.fingerprint)
                == plan.snapshot.map(AccountIdentityReplacement.CodexGeneration.fingerprint)
        else { throw CodexAuthError.credentialsChanged }
        if plan.hasReplacement {
            _ = try store.commitIdentityReplacement(plan.transaction)
        } else {
            if plan.profile.identityKey != plan.transaction.previousIdentityKey {
                _ = try store.replaceIdentity(profileID: plan.profile.id, with: plan.transaction.previousIdentityKey)
            }
            try store.cancelIdentityReplacement(plan.transaction)
        }
    }
}
