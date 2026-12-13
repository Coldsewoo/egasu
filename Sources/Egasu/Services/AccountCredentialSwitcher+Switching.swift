import Foundation

extension AccountCredentialSwitcher {
    // MARK: - Switch transaction

    /// 이전 계정의 갱신된 인증을 보존하고 대상 계정의 인증을 적용.
    /// 선택 계정은 이 함수의 검증이 끝난 뒤 호출자가 저장.
    /// Codex 추천의 출발 콜백에는 사용자·워크스페이스 키 전달.
    @discardableResult
    func switchAuthentication(
        to selected: AccountProfile,
        from current: AccountProfile?,
        verifiedClaudeDeparture: VerifiedClaudeExternalAuthentication? = nil,
        expectedTarget: AccountCredentialVault.Entry? = nil,
        expectedClaudeState: AccountSwitchJournal.SharedState? = nil,
        validateCodexDeparture: ((String?) throws -> Void)? = nil,
        validateTarget: ((AccountCredentialVault.Entry) throws -> Void)? = nil
    ) throws -> CodexSwitchChange? {
        guard AccountProfilesStore.isSupportedFamily(selected.family) else {
            throw Error.unsupportedFamily(selected.family)
        }
        // 활성 profile 재선택 시 쓰기 1건도 발생 금지.
        guard current?.id != selected.id else { return nil }
        AccountCredentialMutationLock.acquire(family: selected.family)
        defer { AccountCredentialMutationLock.release(family: selected.family) }
        if selected.family == "claude" { try AccountCredentialMutationLock.requireIdleClaudeRotation() }

        let target: AccountCredentialVault.Entry
        do {
            guard let snapshot = try loadSnapshot(for: selected, allowInteraction: true) else {
                throw Error.missingSnapshot(selected.label)
            }
            target = snapshot
        } catch AccountCredentialVaultError.missingEntry {
            throw Error.missingSnapshot(selected.label)
        }
        if let expectedTarget, target != expectedTarget { throw ClaudeAuthError.credentialsChanged }
        guard identity(of: target, family: selected.family)?.identityKey == selected.identityKey else {
            throw Error.snapshotIdentityMismatch(selected.label)
        }

        if let verifiedClaudeDeparture, let current, current.family == "claude" {
            guard try loadSnapshot(for: current, allowInteraction: true) == verifiedClaudeDeparture.baseline else {
                throw ClaudeAuthError.credentialsChanged
            }
        }
        // 활성 credential은 적용 후 rotate됐을 수 있음 — 현재 profile과 일치할 때만 보존.
        let initialClaudeState = selected.family == "claude" ? try readClaudeSwitchState() : nil
        if let expectedClaudeState, expectedClaudeState != initialClaudeState {
            throw ClaudeAuthError.credentialsChanged
        }
        if let verifiedClaudeDeparture, verifiedClaudeDeparture.sourceID != initialClaudeState?.sourceID {
            throw ClaudeAuthError.credentialsChanged
        }
        let active: AccountCredentialVault.Entry?
        if let initialClaudeState {
            active = sharedClaudeAuthentication(in: initialClaudeState)
        } else {
            // API 키 전용 파일도 전환 실패 시 원문을 그대로 복원.
            active = try readSharedCodexFile()
        }
        if selected.family == "claude", let verifiedClaudeDeparture, active != verifiedClaudeDeparture.observed {
            throw ClaudeAuthError.credentialsChanged
        }
        let checksCodexDeparture = selected.family == "codex" && validateCodexDeparture != nil
        var expectedCodexSnapshot =
            try checksCodexDeparture
            ? current.flatMap { try loadSnapshot(for: $0, allowInteraction: true) } : nil
        func validateCodexSwitch() throws {
            let saved =
                try checksCodexDeparture
                ? current.flatMap { try loadSnapshot(for: $0, allowInteraction: true) } : nil
            if let validateTarget {
                guard let latestTarget = try loadSnapshot(for: selected, allowInteraction: true), latestTarget == target
                else {
                    throw CodexAuthError.credentialsChanged
                }
                try validateTarget(latestTarget)
            }
            let latest = try readSharedCodexFile()
            guard latest == active else { throw CodexAuthError.credentialsChanged }
            if let validateCodexDeparture {
                guard saved == expectedCodexSnapshot else { throw CodexAuthError.credentialsChanged }
                guard
                    let accountKey = latest.flatMap({ CodexResetClaimBinding.verifiedAccountKey(for: $0.credential) }),
                    saved.flatMap({ CodexResetClaimBinding.verifiedAccountKey(for: $0.credential) }) == accountKey
                else { throw AccountSwitchRecommendation.NoLongerAvailable() }
                try validateCodexDeparture(accountKey)
            }
        }
        if let current, current.family == selected.family, let active {
            let activeIdentity = identity(of: active, family: current.family)?.identityKey
            var preserved: AccountCredentialVault.Entry?
            if current.family == "claude" {
                if let verifiedClaudeDeparture {
                    if verifiedClaudeDeparture.identityKey == current.identityKey {
                        preserved = verifiedClaudeDeparture.snapshot
                    } else if !current.identityKey.contains("|"), activeIdentity == current.identityKey,
                        String(verifiedClaudeDeparture.identityKey.prefix { $0 != "|" }) == current.identityKey
                    {
                        preserved = verifiedClaudeDeparture.observed
                    }
                } else if activeIdentity == current.identityKey {
                    let saved = try loadSnapshot(for: current, allowInteraction: true)
                    guard saved == active else { throw ClaudeAuthError.credentialsChanged }
                    preserved = active
                }
            } else if activeIdentity == current.identityKey {
                preserved = active
                if current.family == "codex",
                    let snapshot = try checksCodexDeparture
                        ? expectedCodexSnapshot : loadSnapshot(for: current, allowInteraction: true),
                    identity(of: snapshot, family: current.family)?.identityKey == current.identityKey
                {
                    if let savedKey = CodexResetClaimBinding.verifiedAccountKey(for: snapshot.credential),
                        let activeKey = CodexResetClaimBinding.verifiedAccountKey(for: active.credential),
                        savedKey != activeKey
                    {
                        // 워크스페이스가 같아도 다른 사용자의 CLI 로그인은 출발 계정에 저장하지 않음.
                        preserved = nil
                    } else if snapshot.codexStaleSharedCredentialFingerprints?.contains(
                        CodexAuthStore.credentialFingerprint(active.credential)
                    ) == true {
                        preserved = snapshot
                    }
                }
            }
            if let preserved {
                if checksCodexDeparture || (selected.family == "codex" && validateTarget != nil) {
                    try validateCodexSwitch()
                }
                if let initialClaudeState, try readClaudeSwitchState() != initialClaudeState {
                    throw ClaudeAuthError.credentialsChanged
                }
                try saveSnapshot(preserved, for: current)
                try writeWorkspaceAuthentication(preserved, for: current)
                if checksCodexDeparture { expectedCodexSnapshot = preserved }
            }
        }

        if let expectedTarget {
            guard try loadSnapshot(for: selected, allowInteraction: true) == expectedTarget else {
                throw ClaudeAuthError.credentialsChanged
            }
            if let verifiedClaudeDeparture,
                try readSharedAuthentication(family: "claude") != verifiedClaudeDeparture.observed
            {
                throw ClaudeAuthError.credentialsChanged
            }
        }
        let change: CodexSwitchChange?
        if selected.family == "codex" {
            try validateCodexSwitch()
            change = try CodexSwitchChange.apply(
                to: sharedCodexFile,
                replacing: active?.credential,
                with: target.credential
            )
        } else {
            try applySharedAuthentication(target, family: selected.family, expectedClaudeState: initialClaudeState)
            change = nil
        }
        do {
            let applied = try readSharedAuthentication(family: selected.family)
            guard let applied,
                change == nil || applied.credential.utf8.elementsEqual(target.credential.utf8),
                identity(of: applied, family: selected.family)?.identityKey == selected.identityKey
            else {
                throw Error.switchVerificationFailed(selected.label)
            }
            if selected.family == "codex", target.codexStaleSharedCredentialFingerprints != nil {
                var synchronized = target
                synchronized.codexStaleSharedCredentialFingerprints = nil
                try saveSnapshot(synchronized, for: selected)
            }
            return change
        } catch {
            change?.rollback()
            throw error
        }
    }

    private var sharedCodexFile: URL {
        URL(fileURLWithPath: sharedHomePath(family: "codex")).appendingPathComponent("auth.json")
    }

    func readSharedCodexFile() throws -> AccountCredentialVault.Entry? {
        try LocalTextFileAccessor().readTextIfPresent(sharedCodexFile.path).map {
            .init(credential: $0, claudeOAuthAccount: nil)
        }
    }
}

/// 일반 전환과 중단된 로그인 복구에서 이번에 적용한 인증과 설정만 복원.
struct CodexSwitchChange {
    private let sharedFile: URL
    private let path: URL
    private let previous: String?
    private let target: String
    private let configuration: CodexCredentialStoreChange?

    static func apply(to file: URL, replacing previous: String?, with target: String) throws -> Self {
        let change = Self(
            sharedFile: file,
            path: file.resolvingSymlinksInPath(),
            previous: previous,
            target: target,
            configuration: try CodexCredentialStoreChange.apply(in: file.deletingLastPathComponent().path)
        )
        do {
            guard file.resolvingSymlinksInPath() == change.path else { throw CodexAuthError.credentialsChanged }
            try change.replaceLogin(previous, with: target)
            return change
        } catch {
            change.rollback(loginApplied: false)
            throw error
        }
    }

    func rollback(loginApplied: Bool = true) {
        do {
            let files = LocalTextFileAccessor()
            let before = previous.map { Data($0.utf8) }
            let current = try files.readDataIfPresent(path.path)
            if current != before {
                let applied = Data(target.utf8)
                guard loginApplied, current == applied else { throw CodexAuthError.credentialsChanged }
                try replaceLogin(target, with: previous)
            }
            // CLI가 심볼릭 링크를 새 로그인 파일로 교체했을 수도 있어 실제 공유 경로에서 확인.
            guard try files.readDataIfPresent(sharedFile.path) == before else {
                throw CodexAuthError.credentialsChanged
            }
            configuration?.rollback()
        } catch {
            AppDiagnostics.failure(
                .accountRollback,
                error: error,
                providerID: "codex",
                localContext: "restore shared login"
            )
        }
    }

    private func replaceLogin(_ expected: String?, with updated: String?) throws {
        let files = LocalTextFileAccessor()
        let before = expected.map { Data($0.utf8) }
        guard try files.readDataIfPresent(path.path) == before else { throw CodexAuthError.credentialsChanged }
        let directory = path.deletingLastPathComponent()
        if before == nil {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        }
        let temporary = directory.appendingPathComponent(
            "auth.json.\(UUID().uuidString).egasu-recovery"
        )
        func logCleanupFailure(_ error: any Error) {
            AppDiagnostics.failure(
                updated == target ? .accountSwitch : .accountRollback,
                error: error,
                providerID: "codex",
                localContext: "remove displaced Codex login"
            )
        }
        if let updated {
            try files.writeText(temporary.path, updated)
            var exchanged = false
            defer { if !exchanged { try? files.remove(temporary.path) } }
            guard let before else {
                // 파일이 없던 자리에 CLI가 먼저 저장했으면 덮어쓰지 않음.
                guard renamex_np(temporary.path, path.path, UInt32(RENAME_EXCL)) == 0 else {
                    if errno == EEXIST { throw CodexAuthError.credentialsChanged }
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
                exchanged = true
                return
            }
            try LocalTextFileAccessor.exchangeFiles(temporary, with: path)
            exchanged = true
            guard
                try LocalTextFileAccessor.verifyExchangedFile(
                    at: temporary,
                    target: path,
                    expected: before,
                    updated: Data(updated.utf8),
                    onCleanupFailure: logCleanupFailure
                )
            else { throw CodexAuthError.credentialsChanged }
        } else if let before {
            // 읽은 뒤 CLI가 교체한 파일을 지우지 않도록 실제 옮긴 파일의 원문 확인.
            try FileManager.default.moveItem(at: path, to: temporary)
            guard (try? LocalTextFileAccessor.readRegularFile(temporary)) == before else {
                try FileManager.default.moveItem(at: temporary, to: path)
                throw CodexAuthError.credentialsChanged
            }
            do {
                try files.remove(temporary.path)
            } catch {
                logCleanupFailure(error)
            }
        }
    }
}
