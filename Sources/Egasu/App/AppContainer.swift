import Foundation
import Observation

/// 메인 액터에서 한 번 설정되는 장수 task의 nonisolated 종료 소유자.
private final class AccountRefreshTaskHolder: @unchecked Sendable {
    var task: Task<Void, Never>?

    deinit {
        task?.cancel()
    }
}

/// 상수 registry와 가변 store를 소유해 SwiftUI environment에 주입하는 composition root.
@MainActor
@Observable
final class AppContainer {
    private(set) var registry: WidgetRegistry
    let layout: LayoutStore
    let dataStore: WidgetDataStore
    /// 공개 provider 상태 페이지를 family 단위로 조회·보관하는 transient store.
    let providerStatus: ProviderStatusStore
    private(set) var isRefreshingAll = false
    /// 머신 로컬 일간 히스토리의 opt-in iCloud 문서 동기화.
    let iCloudSync: ICloudUsageSyncStore
    /// 사용자가 끈 provider의 단일 source of truth. 두 store가 주입 closure로 참조, Customize provider 목록이 변경 주도.
    let enablement: ProviderEnablementStore
    /// Settings에서만 명시적으로 시작하는 Tokscale CLI 동기화 상태.
    let tokscaleSync: TokscaleSyncStore
    let apiKeyProviders: [any APIKeyManaging]
    /// Settings와 알림 평가가 공유하는 조건별 설정.
    let notificationSettings: NotificationSettingsStore
    let softLimitSettings: SoftLimitSettingsStore
    let accountRecommendationSettings: AccountRecommendationSettingsStore
    let softLimitCoordinator: SoftLimitCoordinator
    /// Settings opt-in 토글과 앱 종료 flush가 공유하는 일간 rollup.
    let telemetry: TelemetryRecorder
    let popover: PopoverState
    /// 캡처 중 strip을 wordmark로 교체하도록 status item updater가 참조.
    let privacy: MenuBarPrivacyStore
    /// Codex reset credit claim 라우터. 카드별 자체 auth store·usage client 경유 —
    /// 되돌릴 수 없는 claim이 항상 카드가 표시하는 계정의 credential을 사용하도록 보장.
    let codexResetClaim: CodexResetClaimRouter
    let codexAutoReset: CodexAutoReset
    let antigravityBankedResetClaim: AntigravityBankedResetClaimRouter
    private let usageTimer: UsageTimerRouter
    var usageTimerSetting: UsageTimerSetting { usageTimer.usageTimerSetting }
    /// 런치 패스가 reconcile한 account registry. 계정 이름은 여기서 render 시점에 해석.
    let accounts: ProviderAccountsStore
    /// 관리형 launch-profile registry. 런치 account 패스와 Settings 계정 UI가 공유하는 단일 인스턴스.
    let accountProfiles: AccountProfilesStore
    let tokenExpiryReminders = TokenExpiryReminders()
    let accountSwitch = AccountSwitchCoordinator()
    let claudeShellMigrationIssue: LocalizedMessage?
    let accountCardPresentation: AccountCardPresentationStore
    /// 카드 id → 관리형 profile id 매핑. label 편집과 무관하게 안정 — dashboard가 Settings와 같은 profile 선택 가능.
    private var accountProfileIDsByCardID: [String: String]
    @ObservationIgnored var observedAuthenticationRevisions: [String: Int] = [:]
    /// 현재 provider catalog를 만든 account 입력 — 동일 입력의 재조립은 in-flight refresh를 무효화하지 않음.
    private var accountAssembly: ProviderAccountAssembly
    /// 온디맨드 credential 재탐지(Customize "Reset All")용으로 보관하는 provider runtime 목록.
    private(set) var providers: [ProviderRuntime]
    /// 127.0.0.1:6736의 읽기 전용 로컬 usage API (포트 점유 시 조용히 비활성).
    private let localAPI: LocalUsageServer
    /// 주기 refresh와 shared-home 재인증 reconciliation task 수명.
    private let refreshTask = AccountRefreshTaskHolder()
    private let usageTimerCheckTask = AccountRefreshTaskHolder()
    private let codexAutoResetTask = AccountRefreshTaskHolder()
    private let workQueue: BackgroundWorkQueue
    /// 인증·usage refresh와 분리된 출처별 공개 Reset Watch 조회 주기.
    let resetWatchChannels: [ResetWatchChannel]
    private(set) var nextUsageTimerCheckAt: Date?
    /// Settings·주기·수동 refresh가 같은 외부 Claude 로그인을 동시에 귀속하지 않도록 직렬화.
    private var isReconcilingExternalClaudeAuthentication = false
    @ObservationIgnored private var authenticationReconciliationWaiters: [CheckedContinuation<Void, Never>] = []
    /// 신규 설치 credential 탐지 패스 (`FirstRunSeeder` 참고); 이후 런치에서는 `nil`.
    private let seedTask: Task<Void, Never>?
    /// 신규 provider credential 탐지 패스 (`NewProviderSeeder` 참고); 처음 보는 provider가 없으면 `nil`.
    private let newProviderTask: Task<Void, Never>?
    /// login-shell 캡처 완료 시 `ShellEnvironmentSnapshot` 영속화 — 다음 런치가 자체 캡처 완료 전에도 shell 정보 참조 가능.
    private let shellEnvironmentSnapshotTask: Task<Void, Never>

    /// `isFreshInstall`은 `SettingsMigrator.migrate()` 실행 전 호출자 캡처 필수 — migrator의 schema stamp가
    /// defaults 도메인을 non-empty로 변경. `AppDelegate` 참고.
    init(isFreshInstall: Bool = false, labsAvailable: Bool, claudeShellMigrationIssue: LocalizedMessage? = nil) {
        self.claudeShellMigrationIssue = claudeShellMigrationIssue
        let workQueue = BackgroundWorkQueue.shared
        self.workQueue = workQueue
        // login-shell 환경 off-main 선캡처 — Finder/Dock 런치에서도 shell profile의 provider key 해석 가능.
        LoginShellEnvironment.shared.prewarm()
        // 캡처 완료 시 identity 관련 사실 영속화 — 다음 런치용 (`ShellEnvironmentSnapshot` 참고).
        self.shellEnvironmentSnapshotTask = ShellEnvironmentSnapshotStore(defaults: .standard).startRefreshTask()
        // 런치 account 패스: family별 기본 home의 로그인 계정 확인 + config-dir 스캔(같은 계정 로그 합산·fallback gate용).
        // `accountProfiles`는 패스와 Settings 계정 UI가 한 인스턴스를 공유하도록 패스 이전에 생성.
        let accounts = ProviderAccountsStore()
        let accountProfiles = AccountProfilesStore()
        let accountAssembly = ProviderAccountAssembly.make(
            accountsStore: accounts,
            waitsForLoginShell: true,
            accountProfiles: accountProfiles
        )
        self.accounts = accounts
        self.accountProfiles = accountProfiles
        self.accountCardPresentation = AccountCardPresentationStore()
        self.accountAssembly = accountAssembly
        let initialProfileIDs = Self.accountProfileIDsByCardID(
            assembly: accountAssembly,
            profiles: accountProfiles
        )
        self.accountProfileIDsByCardID = initialProfileIDs

        let providers = ProviderCatalog.make(
            hasUnregisteredClaudeLogins: accountAssembly.hasUnregisteredClaudeLogins,
            defaultClaudeExtraLogRoots: accountAssembly.defaultClaudeExtraLogRoots,
            snapshotCards: accountAssembly.snapshotCards,
            codexSharedAuthHome: accountAssembly.codexSharedAuthHome,
            codexSharedSnapshotProfileID: initialProfileIDs["codex"],
            codexAccountBinding: accountAssembly.codexDefaultAccountBinding,
            claudeManagedSwitchActive: accountAssembly.claudeManagedSwitchActive
        )
        let registry = WidgetRegistry.from(providers)
        let apiKeyProviders = providers.compactMap { $0 as? any APIKeyManaging }
        let enablement = ProviderEnablementStore()
        let notificationSettings = NotificationSettingsStore()
        let softLimitSettings = SoftLimitSettingsStore(labsAvailable: labsAvailable)
        let accountRecommendationSettings = AccountRecommendationSettingsStore(labsAvailable: labsAvailable)
        let layout = LayoutStore(
            registry: registry,
            knownCardIDs: enablement.knownIDs.union(enablement.enabledIDs ?? []),
            profileIDsByCardID: initialProfileIDs,
            isProviderEnabled: { [enablement] in enablement.isEnabled($0) }
        )
        let displaySettings = DisplaySettingsStore()
        self.popover = PopoverState(displaySettings: displaySettings)
        // 이전 메뉴 막대 별표를 Priority 고정으로 1회 이전 — 메뉴 막대는 Priority 모드로 유지.
        if let migrated = layout.migrateMenuBarStars(isHiddenOnCard: Self.hidesMetric(_:onCard:)) {
            displaySettings.menuBarSelection = .priority
            displaySettings.menuBarLimit = MenuBarLimit(count: min(max(migrated, 3), 5))
            AppLog.info(.config, "menu bar stars migrated to \(migrated) Priority pins")
        }
        let snapshotCache = ProviderSnapshotCache()
        let dataStore = WidgetDataStore(
            registry: registry,
            providers: providers,
            cache: snapshotCache,
            isProviderEnabled: { [enablement] in enablement.isEnabled($0) },
            orderedDescriptors: { [layout] in layout.orderedRenderedDescriptors() },
            notificationSettings: { notificationSettings },
            softLimitSettings: { softLimitSettings },
            providerIdentityKeys: accountAssembly.identityKeysByCard,
            familyTotalHistoryCardIDs: accountAssembly.familyTotalHistoryCardIDs,
            displaySettings: displaySettings,
            workQueue: workQueue
        )
        // 익명 opt-in telemetry. 상태는 전용 UserDefaults suite에 격리 — 공유 선택과 install id가 앱 설정 변경과 독립.
        let telemetryStore = TelemetryStore()
        let telemetry = TelemetryRecorder(
            sink: PostHogTelemetrySink(
                enabled: telemetryStore.enabled,
                crashConsentStartedAt: { telemetryStore.consentStartedAt },
                consentID: { telemetryStore.consentID }
            ),
            store: telemetryStore,
            snapshot: { [enablement, layout, dataStore] in
                // 활성 구성만 보고 — 꺼진 provider의 metric 제외로 `enabledProviders`와 일관 유지.
                let providerOn: (String) -> Bool = { metricID in
                    guard let providerID = layout.registry.descriptor(id: metricID)?.providerID else { return false }
                    return enablement.isEnabled(providerID)
                }
                return TelemetryConfigSnapshot.collapsingAccountCards(
                    enabledProviders: dataStore.knownProviderIDs.filter { enablement.isEnabled($0) },
                    enabledMetricIDs: layout.placed.map(\.descriptorID).filter(providerOn),
                    pinnedMetricIDs: layout.priorityPinIDs.filter(providerOn),
                    providerIDForMetric: { layout.registry.descriptor(id: $0)?.providerID }
                )
            }
        )
        self.telemetry = telemetry
        // iCloud identity 초기화 오류도 기존 공유 동의에 따라 수집하도록 먼저 구독.
        telemetry.startDiagnostics()
        let providerStatus = ProviderStatusStore(http: ProviderStatusHTTPClient(), workQueue: workQueue)
        let resetWatchChannels = ResetWatchFeed.allCases.map {
            ResetWatchChannel(
                feed: $0,
                dataStore: dataStore,
                enablement: enablement,
                notificationSettings: notificationSettings,
                workQueue: workQueue
            )
        }
        for channel in resetWatchChannels {
            let onChange: @MainActor () -> Void = { [weak channel] in channel?.notificationSettingDidChange() }
            switch channel.feed {
            case .codex: notificationSettings.onCodexResetWatchChange = onChange
            case .antigravity: notificationSettings.onAntigravityResetWatchChange = onChange
            }
        }
        let iCloudSync = ICloudUsageSyncStore(dataStore: dataStore, workQueue: workQueue)
        // provider 재활성화 뒤 이어지는 wake에서 즉시 fetch되도록 usage/status의 일반 failure gate 제거.
        // `weak`로 순환 참조 차단 (dataStore가 이미 enablement 캡처).
        enablement.onProviderEnabled = { [weak dataStore, weak providerStatus] id in
            dataStore?.clearFailureBackoff(for: id)
            providerStatus?.providerEnabled(id)
        }
        let resetWatchConfigurationChanges = resetWatchChannels.map { channel in
            { @MainActor [weak channel] in channel?.notifications.configurationDidChange() }
        }
        enablement.onChange = { [weak dataStore, weak iCloudSync] in
            dataStore?.providerEnablementDidChange()
            iCloudSync?.scheduleWrite()
            for configurationDidChange in resetWatchConfigurationChanges { configurationDidChange() }
        }
        // 신규 설치는 최소 구성으로 시작 — enabled-provider 목록 seed. 이후 런치에서는 no-op.
        self.seedTask = FirstRunSeeder.seedIfNeeded(
            isFreshInstall: isFreshInstall,
            providers: providers,
            enablement: enablement,
            workQueue: workQueue
        )
        // 업데이트로 추가된 provider도 첫 런치에 동일한 credential 탐지 적용. 처음 보는 provider가 없으면 no-op.
        self.newProviderTask = NewProviderSeeder.reconcileIfNeeded(
            providers: providers,
            enablement: enablement,
            workQueue: workQueue
        )
        self.providers = providers
        self.registry = registry
        self.enablement = enablement
        self.apiKeyProviders = apiKeyProviders
        self.notificationSettings = notificationSettings
        self.softLimitSettings = softLimitSettings
        self.accountRecommendationSettings = accountRecommendationSettings
        let softLimitCoordinator = SoftLimitCoordinator(
            settings: softLimitSettings,
            adapters: [CodexSoftLimitAdapter()],
            isProviderEnabled: { [enablement] in enablement.isEnabled($0) },
            isQuotaInvalidated: { snapshotCache.isQuotaInvalidated(providerID: $0, observedAt: $1) },
            workQueue: workQueue
        )
        self.softLimitCoordinator = softLimitCoordinator
        let usageTimer = UsageTimerRouter(
            providers: providers,
            identityKeys: accountAssembly.identityKeysByCard,
            isProviderEnabled: { [enablement] in enablement.isEnabled($0) },
            report: { [weak dataStore] in dataStore?.setAutomationWarning($1, for: $0) },
            refresh: Self.weeklyTimerFollowUp(dataStore: dataStore, accountSwitch: accountSwitch),
            workQueue: workQueue
        )
        self.usageTimer = usageTimer
        dataStore.isRefreshSuspended = { [weak usageTimer, weak accountSwitch] providerID, trigger in
            usageTimer?.isRunning(providerID: providerID) == true
                || accountSwitch?.blocksRefresh(for: providerID, trigger: trigger) == true
        }
        let codexAutoReset = CodexAutoReset { [enablement, weak accountSwitch] card in
            enablement.isEnabled(card) && accountSwitch?.blocksRefresh(for: card, trigger: .resetClaim) == false
        }
        self.codexAutoReset = codexAutoReset
        dataStore.codexAutoReset = codexAutoReset
        let quotaResetReminders = QuotaResetReminders()
        let creditReminders = ProviderCreditExpiryReminders(settings: notificationSettings) {
            [weak enablement] in enablement?.isEnabled($0) == true
        }
        dataStore.onRefreshOutcome = {
            [weak telemetry, weak softLimitCoordinator] providerID, outcome, category, trigger, degraded in
            telemetry?.record(
                providerID: providerID,
                outcome: outcome,
                category: category,
                trigger: trigger,
                degraded: degraded
            )
            if outcome == .failed {
                quotaResetReminders.refreshFailed(for: providerID, category: category)
                if category == .authExpired || category == .authInvalid || category == .notLoggedIn {
                    creditReminders.invalidate([providerID])
                }
                softLimitCoordinator?.invalidate(providerID: providerID)
            }
        }
        softLimitSettings.onChange = { [weak softLimitCoordinator] in softLimitCoordinator?.settingsDidChange() }
        dataStore.onQuotaInvalidated = { [weak softLimitCoordinator, weak usageTimer] providerIDs in
            quotaResetReminders.invalidate(providerIDs)
            creditReminders.invalidate(providerIDs)
            softLimitCoordinator?.accountsDidChange(providerIDs)
            usageTimer?.invalidate(providerIDs: providerIDs)
        }
        dataStore.onFreshSnapshot = {
            [
                weak softLimitCoordinator, weak usageTimer, weak accountProfiles,
                weak accountRecommendationSettings, weak dataStore
            ] snapshot, descriptors, trigger in
            quotaResetReminders.receivedSnapshot(snapshot)
            let card = snapshot.providerID
            if ProviderAccountID.family(of: card) == "claude",
                case .account(let identity) = dataStore?.claimRefreshBinding(providerID: card)
            {
                creditReminders.receivedSnapshot(
                    snapshot,
                    catalogIdentity: identity,
                    accountName: { [weak dataStore] in
                        guard dataStore?.claimRefreshBinding(providerID: card) == .account(identity) else { return nil }
                        return dataStore?.resolveDisplayName?(card)
                    }
                )
            } else {
                creditReminders.receivedSnapshot(snapshot, catalogIdentity: nil)
            }
            softLimitCoordinator?.receive(snapshot, descriptors: descriptors)
            Task { [weak softLimitCoordinator] in await softLimitCoordinator?.check(providerID: snapshot.providerID) }
            usageTimer?.receive(snapshot, trigger: trigger)
            if let accountProfiles, let accountRecommendationSettings, let dataStore {
                Self.observeAccountRecommendationSession(
                    snapshot,
                    profiles: accountProfiles,
                    dataStore: dataStore,
                    settings: accountRecommendationSettings,
                    at: .now
                )
            }
        }
        self.layout = layout
        self.dataStore = dataStore
        self.providerStatus = providerStatus
        self.iCloudSync = iCloudSync
        self.tokscaleSync = TokscaleSyncStore(workQueue: workQueue)
        self.resetWatchChannels = resetWatchChannels

        // Codex 카드별 claim service — 각 카드의 credential 로딩·HTTP client 공유로 claim auth가 카드와 불일치 불가.
        // claim 성공 시 해당 카드 강제 refresh — in-flight refresh는 pre-claim 사용량일 수 있어 실제 실행까지 재시도 (bounded).
        let codexProviders = providers.compactMap { $0 as? CodexProvider }
        self.codexResetClaim = CodexResetClaimRouter(
            providers: codexProviders,
            identityKeys: accountAssembly.identityKeysByCard,
            refreshAfterClaim: { [weak dataStore] providerID, binding in
                await dataStore?.refreshAfterClaim(providerID: providerID, codexBinding: binding)
            },
            workQueue: workQueue
        )
        self.antigravityBankedResetClaim = AntigravityBankedResetClaimRouter(
            providers: providers.compactMap { $0 as? AntigravityProvider },
            refreshAfterClaim: { [weak dataStore] providerID in
                await dataStore?.refreshAfterClaim(providerID: providerID)
            }
        )
        antigravityBankedResetClaim.onInventory = { [weak dataStore] state in
            dataStore?.updateBankedResets(origin: state.origin, resets: state.resets)
            creditReminders.updateAfterClaim(state)
        }
        antigravityBankedResetClaim.onLoginChanged = { [weak dataStore] origin in
            dataStore?.updateBankedResets(origin: origin, resets: nil)
            creditReminders.invalidateBankedLogin(origin)
        }

        self.privacy = MenuBarPrivacyStore()
        self.localAPI = LocalUsageServer(state: { [layout, enablement, dataStore] in
            LocalUsageAPI.State(
                enabledOrderedIDs: layout.orderedProviderIDs().filter { enablement.isEnabled($0) },
                knownIDs: Set(dataStore.knownProviderIDs),
                snapshots: dataStore.snapshots,
                limitDescriptors: dataStore.limitDescriptorsByProvider,
                errors: dataStore.providerErrors
            )
        })
        Self.configureQuotaNotificationNames(dataStore: dataStore, accounts: accounts, profiles: accountProfiles) {
            [weak self] in
            self?.accountProfileID(for: $0)
        }
        quotaResetReminders.observe(settings: notificationSettings, dataStore: dataStore, enablement: enablement)
        dataStore.configureCodexCreditReminders(
            scheduler: ScheduledReminders(prefix: CodexCreditExpiryReminders.prefix)
        )
        codexResetClaim.autoReset = codexAutoReset
        self.codexAutoResetTask.task = Task { [codexResetClaim] in
            await codexAutoReset.run(router: codexResetClaim)
        }
        codexResetClaim.onUnavailable = { [weak dataStore] cardID, credits in
            dataStore?.codexCreditsUnavailable(cardID: cardID, credits: credits)
        }
        for channel in resetWatchChannels { channel.observeActivity(layout: layout) }
        self.refreshTask.task = AppRefreshLoop.start(
            dataStore: dataStore,
            providerStatus: providerStatus,
            telemetry: telemetry,
            enabledProviderIDs: { [enablement, dataStore] in
                dataStore.knownProviderIDs.filter { enablement.isEnabled($0) }
            },
            reconcileAccounts: { [weak self] in
                await self?.reconcileExternalClaudeAuthenticationAndRefreshCatalog()
            }
        )
        self.usageTimerCheckTask.task = UsageTimerCheckSchedule.start(
            scheduleChanged: { [weak self] in self?.nextUsageTimerCheckAt = $0 },
            check: { [weak usageTimer, weak dataStore] in
                guard let usageTimer, let dataStore else { return }
                await UsageTimerCheckSchedule.checkAccounts(router: usageTimer, dataStore: dataStore)
            }
        )
        localAPI.start()
        softLimitCoordinator.start()
        // notification-center delegate 등록 — frontmost 상태에서도 배너 표시. 권한 요청은 런치가 아니라 Settings의 트리거 첫 활성화 시.
        AppNotifications.shared.registerAsDelegate()
    }

    deinit {
        seedTask?.cancel()
        newProviderTask?.cancel()
        shellEnvironmentSnapshotTask.cancel()
    }

    var hasRunningBackgroundProcesses: Bool {
        popover.hasRunningAccountSignIn || tokscaleSync.isRunning || usageTimer.hasPendingWork
    }

    /// 새 주기 작업을 중단하고 이미 시작한 로그인 정리·외부 명령의 종료까지 대기.
    func shutdownBackgroundProcesses(signIns: [Task<Void, Never>]) async {
        refreshTask.task?.cancel()
        usageTimerCheckTask.task?.cancel()
        codexAutoResetTask.task?.cancel()
        softLimitCoordinator.stop()
        async let timer: Void = usageTimer.shutdown()
        async let tokscale: Void = tokscaleSync.shutdown()
        for task in signIns { await task.value }
        _ = await (timer, tokscale)
    }

    /// 메뉴 바·프로바이더 동작의 이름 — 계정 카드 표시 모드와 독립.
    func displayName(for provider: Provider) -> String {
        ProviderAccountID.cardTitle(
            providerID: provider.id,
            fallback: accounts.resolvedDisplayName(cardID: provider.id) ?? provider.displayName
        )
    }

    /// 관리형 profile 기반 카드의 profile label; 아니면 `nil`.
    func accountProfileLabel(for cardID: String) -> String? {
        guard let profileID = accountProfileID(for: cardID) else { return nil }
        return accountProfiles.profile(id: profileID)?.label
    }

    func accountProfileID(for cardID: String) -> String? {
        accountProfileIDsByCardID[cardID]
            ?? AccountCardPresentationPlanner.snapshotProfileID(for: cardID, profiles: accountProfiles.profiles)
    }

    /// 주간 타이머 종료 후 조회 — 계정 전환이 막는 동안에는 재시도 없이 종료.
    /// 전환이 이 조회의 완료를 기다리므로 막힌 채 재시도하면 전환만 지연되고 거짓 실패가 기록됨.
    static func weeklyTimerFollowUp(
        dataStore: WidgetDataStore,
        accountSwitch: AccountSwitchCoordinator
    ) -> @MainActor (String, @escaping @MainActor () -> Bool) async -> Void {
        { [weak dataStore, weak accountSwitch] providerID, isCurrent in
            await dataStore?.refreshAfterWeeklyTimer(providerID: providerID) {
                isCurrent() && accountSwitch?.blocksRefresh(for: providerID, trigger: .weeklyTimer) != true
            }
        }
    }

    /// 전환 대상의 조회·주간 타이머·재조회와 이미 시작한 인증 반영의 종료 대기.
    func waitForAccountSwitchWork(providerIDs: Set<String>) async {
        if isReconcilingExternalClaudeAuthentication {
            await withCheckedContinuation { authenticationReconciliationWaiters.append($0) }
        }
        repeat {
            await accountSwitch.waitForRefreshes(providerIDs: providerIDs)
            await dataStore.waitForAccountRefreshes(providerIDs: providerIDs)
            await usageTimer.waitForPendingWork(providerIDs: providerIDs)
            // 타이머 종료 과정에서 후속 조회가 시작될 수 있으므로 조회 완료를 다시 확인.
            await dataStore.waitForAccountRefreshes(providerIDs: providerIDs)
        } while accountSwitch.hasPendingRefreshes(providerIDs: providerIDs)
            || usageTimer.hasPendingWork(providerIDs: providerIDs)
    }

    func refreshSharedRuntime(afterSwitchingTo profile: AccountProfile) async {
        guard registry.providers.contains(where: { $0.id == profile.family }) else {
            AppLog.error(.config, "account switch could not find the shared \(profile.family) usage runtime")
            return
        }
        await dataStore.refreshAfterAccountSelection(providerID: profile.family)
    }

    /// Settings의 관리형 profile 변경 직후 account 카드 추가/제거 반영.
    /// root store는 유지 — 열린 dashboard와 status item이 재시작 없이 새 registry 사용.
    @discardableResult
    func refreshAccountCatalog() -> [String: Task<Void, Never>] {
        var addedIDs: Set<String> = []
        let assembly = ProviderAccountAssembly.make(
            accountsStore: accounts,
            waitsForLoginShell: true,
            accountProfiles: accountProfiles
        )
        guard assembly != accountAssembly else {
            popover.reconcileAccountDetail(
                in: registry,
                previousProfileIDsByCard: accountProfileIDsByCardID,
                nextProfileIDsByCard: accountProfileIDsByCardID,
                registeredProfiles: accountProfiles.profiles
            )
            return refreshReauthenticatedAccounts(alreadyScheduledCardIDs: addedIDs)
        }
        accountAssembly = assembly
        let nextProfileIDs = Self.accountProfileIDsByCardID(assembly: assembly, profiles: accountProfiles)
        let nextProviders = ProviderCatalog.make(
            hasUnregisteredClaudeLogins: assembly.hasUnregisteredClaudeLogins,
            defaultClaudeExtraLogRoots: assembly.defaultClaudeExtraLogRoots,
            snapshotCards: assembly.snapshotCards,
            codexSharedAuthHome: assembly.codexSharedAuthHome,
            codexSharedSnapshotProfileID: nextProfileIDs["codex"],
            codexAccountBinding: assembly.codexDefaultAccountBinding,
            claudeManagedSwitchActive: assembly.claudeManagedSwitchActive
        )
        let nextRegistry = WidgetRegistry.from(nextProviders)
        let previousIDs = Set(registry.providers.map(\.id))
        addedIDs = Set(nextRegistry.providers.map(\.id)).subtracting(previousIDs)

        registry = nextRegistry
        providers = nextProviders
        layout.replaceRegistry(nextRegistry, profileIDsByCardID: nextProfileIDs)
        popover.reconcileAccountDetail(
            in: nextRegistry,
            previousProfileIDsByCard: accountProfileIDsByCardID,
            nextProfileIDsByCard: nextProfileIDs,
            registeredProfiles: accountProfiles.profiles
        )
        accountProfileIDsByCardID = nextProfileIDs
        dataStore.replaceProviderCatalog(
            registry: nextRegistry,
            providers: nextProviders,
            identityKeys: assembly.identityKeysByCard,
            familyTotalHistoryCardIDs: assembly.familyTotalHistoryCardIDs
        )

        for providerID in addedIDs.sorted() {
            _ = enablement.registerKnownProviders([providerID])
            let family = ProviderAccountID.family(of: providerID)
            if ProviderAccountID.families.contains(family), enablement.isEnabled(family) {
                enablement.setEnabled(true, for: providerID)
            }
        }
        codexResetClaim.reconfigure(
            providers: nextProviders.compactMap { $0 as? CodexProvider },
            identityKeys: assembly.identityKeysByCard
        )
        antigravityBankedResetClaim.reconfigure(providers: nextProviders.compactMap { $0 as? AntigravityProvider })
        usageTimer.reconfigure(
            providers: nextProviders,
            identityKeys: assembly.identityKeysByCard
        )
        var refreshes: [String: Task<Void, Never>] = [:]
        for providerID in addedIDs where enablement.isEnabled(providerID) {
            refreshes[providerID] = accountSwitch.startRefresh(providerID: providerID) {
                await self.dataStore.refreshAfterAccountSelection(providerID: providerID)
            }
        }
        for (providerID, refresh) in refreshReauthenticatedAccounts(alreadyScheduledCardIDs: addedIDs) {
            refreshes[providerID] = refresh
        }
        return refreshes
    }

    /// 사용자 새로 고침 — shared-home 재인증과 catalog binding을 먼저 반영한 뒤 usage 조회.
    func refreshAll(force: Bool = false) async {
        guard !isRefreshingAll, !accountSwitch.isSwitching else { return }
        isRefreshingAll = true
        defer { isRefreshingAll = false }
        let resetWatchTask =
            force
            ? Task { [resetWatchChannels] in
                for channel in resetWatchChannels { await channel.coordinator.refreshNow() }
            } : nil
        await ProviderRefreshContext.$isManual.withValue(true) {
            await reconcileExternalClaudeAuthenticationAndRefreshCatalog()
        }
        guard !accountSwitch.isSwitching else { return }
        let enabledProviderIDs = dataStore.knownProviderIDs.filter { enablement.isEnabled($0) }
        async let statusRefresh: Void = providerStatus.refresh(
            providerIDs: enabledProviderIDs,
            force: force
        )
        await dataStore.refreshAll(force: force, trigger: .manual)
        await statusRefresh
        await resetWatchTask?.value
    }

    /// 단일 카드 새로 고침 — Claude 로그인 반영 또는 미완료 Codex 복구를 먼저 재시도.
    func refresh(providerID: String, force: Bool = false) async -> WidgetDataStore.RefreshOutcome {
        guard !accountSwitch.blocksRefresh(for: providerID) else { return .skipped }
        if ProviderAccountID.family(of: providerID) == "claude" {
            await ProviderRefreshContext.$isManual.withValue(true) {
                await reconcileExternalClaudeAuthenticationAndRefreshCatalog()
            }
        } else if ProviderAccountID.family(of: providerID) == "codex" {
            let transaction = try? accountProfiles.pendingIdentityReplacement()
            if Self.shouldRetryCodexReconciliation(
                for: providerID,
                transaction: transaction,
                in: accountProfiles,
                to: dataStore,
                profileIDsByCard: accountProfileIDsByCardID
            ) {
                await ProviderRefreshContext.$isManual.withValue(true) {
                    await reconcileExternalClaudeAuthenticationAndRefreshCatalog(codexRetryCardID: providerID)
                }
            }
        }
        guard !accountSwitch.blocksRefresh(for: providerID) else { return .skipped }
        let statusProviderIDs = enablement.isEnabled(providerID) ? [providerID] : []
        async let statusRefresh: Void = providerStatus.refresh(
            providerIDs: statusProviderIDs,
            force: force
        )
        let outcome = await dataStore.refresh(providerID: providerID, force: force, trigger: .manual)
        await statusRefresh
        return outcome
    }

    /// 인증 반영 결과 반환 — 실행을 생략하면 `nil`, 확인했지만 변경이 없으면 `.success(false)`.
    private func reconcileExternalClaudeAuthentication(
        codexRetryCardID: String?,
        observeCodexProfile: (String) -> Void
    ) async -> Result<Bool, Error>? {
        // 수동 요청은 진행 중인 반영을 기다리고, 주기 요청은 겹치는 작업을 생략.
        while ProviderRefreshContext.isManual && isReconcilingExternalClaudeAuthentication && !Task.isCancelled {
            await withCheckedContinuation { authenticationReconciliationWaiters.append($0) }
        }
        guard !Task.isCancelled, !accountSwitch.isSwitching, !isReconcilingExternalClaudeAuthentication
        else { return nil }
        isReconcilingExternalClaudeAuthentication = true
        defer {
            isReconcilingExternalClaudeAuthentication = false
            let waiters = authenticationReconciliationWaiters
            authenticationReconciliationWaiters.removeAll()
            for waiter in waiters { waiter.resume() }
        }
        guard let ticket = await workQueue.acquire("accounts:reconcile") else { return nil }
        defer { workQueue.finish(ticket) }
        guard !Task.isCancelled, !accountSwitch.isSwitching else { return nil }
        let initialRecord = try? accountProfiles.pendingIdentityReplacement()
        if let codexRetryCardID,
            !Self.shouldRetryCodexReconciliation(
                for: codexRetryCardID,
                transaction: initialRecord,
                in: accountProfiles,
                to: dataStore,
                profileIDsByCard: accountProfileIDsByCardID
            )
        {
            return nil
        }
        let codexRecoveryOnly = codexRetryCardID != nil
        if let initialRecord, let owner = accountProfiles.profile(id: initialRecord.profileID), owner.family == "codex"
        {
            observeCodexProfile(owner.id)
        }
        do {
            let importer = AccountCredentialImporter()
            let result: AccountCredentialImporter.ExternalReauthenticationResult
            if codexRecoveryOnly {
                result = try await importer.reconcileCodexIdentityReplacementAfterStartup(in: accountProfiles)
            } else {
                result = try await importer.reconcileSelectedClaudeSharedAuthenticationAfterStartup(in: accountProfiles)
            }
            switch result {
            case .updated(let profileID):
                let family = accountProfiles.profile(id: profileID)?.family ?? "claude"
                AppDiagnostics.record(.accountReconcile, result: .success, providerID: family)
                AppLog.info(
                    .auth,
                    "account authentication reconciliation updated \(family) profile (\(profileID.prefix(8))…)"
                )
                return .success(true)
            case .unchanged:
                AppDiagnostics.record(
                    .accountReconcile,
                    result: .success,
                    providerID: codexRecoveryOnly ? "codex" : "claude"
                )
                return .success(false)
            case .noUsableAuthentication:
                return .success(false)
            }
        } catch {
            let family = Self.reconciliationFamily(
                for: error,
                codexRecoveryOnly: codexRecoveryOnly,
                in: accountProfiles,
                journal: Result { try accountProfiles.pendingIdentityReplacement() }
            )
            AppDiagnostics.failure(
                .accountReconcile,
                error: error,
                providerID: family,
                localContext: "Account authentication reconciliation failed"
            )
            return .failure(error)
        }
    }

    static func reconciliationFamily(
        for error: Error,
        codexRecoveryOnly: Bool,
        in accountProfiles: AccountProfilesStore,
        journal: Result<AccountIdentityReplacement?, Error>
    ) -> String? {
        if codexRecoveryOnly || error is CodexAuthError { return "codex" }
        if error is ClaudeAuthError { return "claude" }
        if case .failure = journal, case AccountIdentityReplacementError.invalidTransaction = error { return nil }
        let transaction = try? journal.get()
        return transaction.flatMap { accountProfiles.profile(id: $0.profileID)?.family } ?? "claude"
    }

    static func shouldRetryCodexReconciliation(
        for cardID: String,
        transaction: AccountIdentityReplacement?,
        in profiles: AccountProfilesStore,
        to dataStore: WidgetDataStore,
        profileIDsByCard: [String: String]
    ) -> Bool {
        if let transaction, let owner = profiles.profile(id: transaction.profileID), owner.family == "codex" {
            return AccountUsageCardPlanner.statusCardID(for: owner, profileIDsByCard: profileIDsByCard) == cardID
        }
        return dataStore.reconciliationFailure(for: cardID) != nil
    }

    /// 사용량 조회와 별도로 계정 복구·외부 Claude 로그인 반영 상태 게시.
    func reconcileExternalClaudeAuthenticationAndRefreshCatalog(codexRetryCardID: String? = nil) async {
        let codexRecoveryOnly = codexRetryCardID != nil
        var initialCodexProfileID: String?
        let generation = accountSwitch.generation
        guard
            let result = await Self.reconcileAndRefreshAccountCatalog(
                in: accountProfiles,
                reconcile: {
                    await reconcileExternalClaudeAuthentication(codexRetryCardID: codexRetryCardID) {
                        initialCodexProfileID = $0
                    }
                },
                refreshCatalog: { refreshAccountCatalog() }
            )
        else { return }
        Self.publishAccountReconciliation(
            result,
            codexRecoveryOnly: codexRecoveryOnly,
            in: accountProfiles,
            to: dataStore,
            accountSwitch: accountSwitch,
            startedAt: generation,
            profileIDsByCard: accountProfileIDsByCardID,
            codexRetryCardID: codexRetryCardID,
            previousCodexProfileID: initialCodexProfileID
        )
    }

    static func publishAccountReconciliation(
        _ result: Result<Bool, Error>,
        codexRecoveryOnly: Bool,
        in accountProfiles: AccountProfilesStore,
        to dataStore: WidgetDataStore,
        accountSwitch: AccountSwitchCoordinator,
        startedAt generation: Int,
        profileIDsByCard: [String: String] = [:],
        codexRetryCardID: String? = nil,
        previousCodexProfileID: String? = nil
    ) {
        // 비동기 인증 확인 중 계정이 바뀌면 이전 계정의 결과로 현재 표시를 덮어쓰지 않음.
        guard !Task.isCancelled, !accountSwitch.isSwitching, accountSwitch.generation == generation else { return }
        let journal = Result { try accountProfiles.pendingIdentityReplacement() }
        if case .success = journal { dataStore.accountReconciliationNotice = nil }
        let family: String
        let failure: ProviderRefreshFailure?
        switch result {
        case .success(let updated):
            let pending: AccountIdentityReplacement?
            do {
                pending = try journal.get()
            } catch {
                dataStore.accountReconciliationNotice = UserFacingErrors.message(error)
                return
            }
            if let pending, codexRecoveryOnly || !updated {
                guard codexRecoveryOnly, accountProfiles.profile(id: pending.profileID)?.family == "claude"
                else { return }
            }
            family = codexRecoveryOnly ? "codex" : "claude"
            failure = nil
        case .failure(let error):
            guard
                let owner = reconciliationFamily(
                    for: error,
                    codexRecoveryOnly: codexRecoveryOnly,
                    in: accountProfiles,
                    journal: journal
                )
            else {
                dataStore.accountReconciliationNotice = UserFacingErrors.message(error)
                return
            }
            family = owner
            failure = externalClaudeReconciliationFailure(for: error, family: family)
        }
        func cardID(for profileID: String) -> String? {
            guard let profile = accountProfiles.profile(id: profileID), profile.family == "codex" else { return nil }
            return AccountUsageCardPlanner.statusCardID(for: profile, profileIDsByCard: profileIDsByCard)
        }
        func clearRecoveredCodexFailure() {
            if let previousCodexProfileID {
                if let card = cardID(for: previousCodexProfileID) {
                    dataStore.setAccountReconciliationFailure(nil, for: card)
                }
            } else {
                dataStore.clearCodexReconciliationFailure(for: codexRetryCardID)
            }
        }
        if family == "codex" {
            guard let failure else {
                clearRecoveredCodexFailure()
                return
            }
            let pending = try? journal.get()
            if let profileID = previousCodexProfileID ?? pending?.profileID {
                guard let card = cardID(for: profileID) else {
                    dataStore.accountReconciliationNotice = failure.localizedMessage
                    return
                }
                dataStore.setAccountReconciliationFailure(failure, for: card)
            } else {
                dataStore.setAccountReconciliationFailure(failure, for: codexRetryCardID ?? "codex")
            }
        } else {
            if case .success(nil) = journal { clearRecoveredCodexFailure() }
            dataStore.setAccountReconciliationFailure(failure, for: family)
        }
    }

    /// account runtime은 한 provider의 대체 view — Customize 마스터 토글은 family 전체 카드를 함께 on/off.
    func setProviderEnabled(_ enabled: Bool, for providerID: String) {
        let family = ProviderAccountID.family(of: providerID)
        if ProviderAccountID.families.contains(family) {
            for provider in providers where ProviderAccountID.family(of: provider.provider.id) == family {
                enablement.setEnabledByUser(enabled, for: provider.provider.id)
            }
        } else {
            enablement.setEnabledByUser(enabled, for: providerID)
        }
    }

    static func accountProfileIDsByCardID(
        assembly: ProviderAccountAssembly,
        profiles: AccountProfilesStore
    ) -> [String: String] {
        // 공유 홈의 관찰 계정을 등록 profile에 연결 — identity 미확인 시 기존 선택 유지.
        var result = assembly.profileIDsByCard
        for family in AccountProfilesStore.supportedFamilies {
            guard let selected = profiles.preferredProfile(family: family) else { continue }
            if let observed = assembly.identityKeysByCard[family], observed != selected.identityKey {
                result[family] = profiles.profiles(family: family).first { $0.identityKey == observed }?.id
                continue
            }
            result[family] = selected.id
        }
        return result
    }
}
