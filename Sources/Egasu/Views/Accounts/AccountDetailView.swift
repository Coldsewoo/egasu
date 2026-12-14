import SwiftUI

/// 계정 상세 — 계정별 지표·공통 지표 설정과 계정 관리 블록.
struct AccountDetailView: View {
    @Environment(AppContainer.self) private var container
    @Environment(WidgetDataStore.self) private var dataStore
    @Environment(PopoverState.self) private var popover
    let accountID: String
    let reorderSpaceName: String
    @Binding var reorderLift: ReorderLift?
    let rowFrames: [String: CGRect]

    var body: some View {
        if let provider = container.accountManagementProvider(id: accountID) {
            let settings = AccountMetricSettings(
                accountID: accountID,
                reorderSpaceName: reorderSpaceName,
                reorderLift: $reorderLift,
                rowFrames: rowFrames
            )
            VStack(alignment: .leading, spacing: 0) {
                if let profile = registeredProfile {
                    RegisteredAccountRows(
                        profile: profile,
                        problem: problemMessage,
                        settings: settings,
                        onRemoved: backToList
                    )
                    .id(profile.id)
                } else {
                    AccountDetailHeader(accountID: accountID, problem: problemMessage)
                    VStack(alignment: .leading, spacing: PanelMetrics.sectionSpacing) {
                        settings
                        if accountID == "codex" {
                            CodexAutoResetRow(
                                card: accountID,
                                profile: nil,
                                signInState: nil,
                                autoReset: container.codexAutoReset
                            )
                        }
                        ProviderAccountRows(
                            provider: provider,
                            keyProvider: container.apiKeyProviders.first { $0.provider.id == accountID },
                            onRemoved: backToList
                        )
                        .id(accountID)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var problemMessage: String? {
        guard let message = dataStore.headerNotice(for: accountID) else { return nil }
        let profiles = container.accountProfiles
        guard accountID == "codex", !profiles.hasUnreadableRegistry, profiles.profiles(family: "codex").isEmpty,
            !dataStore.accountStatus(for: accountID, localState: nil).canSwitch
        else { return message }
        return message + " " + L10n.accounts("To sign in to the default terminal account, run `codex login`.")
    }

    /// Claude·Codex 등록 계정 — 이름·전환·다시 로그인·삭제를 계정 단위로 관리.
    private var registeredProfile: AccountProfile? {
        container.accountProfileID(for: accountID).flatMap { container.accountProfiles.profile(id: $0) }
    }

    private func backToList() {
        popover.accountDetailID = nil
    }
}

struct AccountMetricSettings: View {
    @Environment(LayoutStore.self) private var layout
    let accountID: String
    let reorderSpaceName: String
    @Binding var reorderLift: ReorderLift?
    let rowFrames: [String: CGRect]

    var body: some View {
        AccountMetricSettingsCard(
            title: L10n.accounts("Account Settings"),
            metrics: layout.accountSettingsMetrics(for: accountID),
            reorderSpaceName: reorderSpaceName,
            reorderLift: $reorderLift,
            rowFrames: rowFrames
        )
        AccountMetricSettingsCard(
            title: L10n.accounts("Shared Settings"),
            metrics: layout.sharedSettingsMetrics(for: accountID),
            reorderSpaceName: reorderSpaceName,
            reorderLift: $reorderLift,
            rowFrames: rowFrames
        )
    }
}

struct CodexAutoResetRow: View {
    @Environment(\.concealsAccountNames) private var concealsAccountNames
    let card: String
    let profile: AccountProfile?
    let signInState: AccountSignInProbe.State?
    let autoReset: CodexAutoReset
    @State private var pendingAccount: String?

    private var verifiedAccount: String? {
        autoReset.accountKey(for: card, profile: profile, signInState: signInState)
    }

    var body: some View {
        let account = verifiedAccount
        let title = L10n.accounts("Auto-Use Expiring Resets")
        let isOn = Binding(
            get: { account.map { autoReset.isEnabled(for: $0) } ?? false },
            set: { value in
                guard let account else { return }
                if value {
                    pendingAccount = account
                } else {
                    autoReset.setEnabled(false, for: account)
                }
            }
        )
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(title)
                Spacer(minLength: 8)
                Toggle(title, isOn: isOn)
                    .labelsHidden()
                    .settingsSwitchStyle()
                    .disabled(account == nil)
            }
            .accountActionRowPadding()
            if let account {
                if isOn.wrappedValue, autoReset.isPaused(for: account) {
                    SettingsNote(
                        L10n.accounts(
                            "Automatic resets paused because the last result is unknown. Check Codex usage, then turn this setting off and back on to resume."
                        )
                    ).accountActionRowPadding()
                } else if isOn.wrappedValue, let result = autoReset.result(for: account) {
                    Text(status(result)).font(.caption).foregroundStyle(.secondary).accountActionRowPadding()
                }
            } else if profile != nil, autoReset.accountKey(for: card) != nil {
                SettingsNote(
                    L10n.accounts("Verify that the saved login and the account used to fetch usage match.")
                ).accountActionRowPadding()
            } else {
                SettingsNote(L10n.accounts("Refresh usage to verify this account.")).accountActionRowPadding()
            }
        }
        .cardSurface()
        .onChange(of: account) { pendingAccount = nil }
        .alert(
            confirmationTitle,
            isPresented: Binding(get: { pendingAccount != nil }, set: { if !$0 { pendingAccount = nil } }),
            presenting: pendingAccount
        ) { key in
            Button(L10n.accounts("Enable")) {
                guard verifiedAccount == key else { return }
                autoReset.setEnabled(true, for: key)
            }
            Button(L10n.accounts("Cancel"), role: .cancel) {}
        } message: { _ in
            Text(
                L10n.accounts(
                    "While egasu is running, it will try to use a reset on this account 5 minutes before it expires. This can change your next reset time and cannot be undone."
                )
            )
        }
    }

    private var confirmationTitle: String {
        guard let name = profile?.label, !concealsAccountNames else {
            return L10n.accounts("Automatically Use Expiring Resets?")
        }
        return L10n.accounts("Automatically Use Expiring Resets for %@?", name)
    }

    private func status(_ result: ResetClaimOutcome) -> String {
        switch result {
        case .success: L10n.accounts("Last automatic reset succeeded.")
        case .nothingToReset: L10n.accounts("Codex did not need a reset.")
        case .noCredit: L10n.accounts("The expiring reset was no longer available.")
        case .failed: L10n.accounts("Could not confirm the automatic reset. Check usage before trying again.")
        }
    }
}

/// 한 설정 그룹의 지표 카드 — 표시·고정과 그룹 안 순서 변경.
struct AccountMetricSettingsCard: View {
    @Environment(LayoutStore.self) private var layout
    let title: String
    let metrics: [WidgetDescriptor]
    let reorderSpaceName: String
    @Binding var reorderLift: ReorderLift?
    let rowFrames: [String: CGRect]

    @State private var activeMetricID: String?

    var body: some View {
        if !metrics.isEmpty {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Text(title)
                    Spacer(minLength: 8)
                }
                .accountActionRowPadding()
                ForEach(metrics, id: \.id) { metric in
                    metricRow(metric)
                }
            }
            .cardSurface()
        }
    }

    private func metricRow(_ metric: WidgetDescriptor) -> some View {
        AccountMetricRow(
            title: L10n.metrics(metric.title),
            isPinnable: metric.pinnable,
            isShown: Binding(
                get: { layout.isMetricEnabled(metric.id) },
                set: { layout.setMetricEnabled(metric.id, $0) }
            ),
            isPinned: Binding(
                get: { layout.isMetricPinned(metric.id) },
                set: { layout.setMetric(metric.id, pinned: $0) }
            ),
            grip: { ReorderGrip().highPriorityGesture(metricDragGesture(for: metric)) }
        )
        .opacity(activeMetricID == metric.id ? 0 : 1)
        .reorderFrame(id: metric.id, in: .named(reorderSpaceName))
        .accessibilityElement(children: .contain)
        .accessibilityActions {
            if let position = metrics.firstIndex(where: { $0.id == metric.id }) {
                if position > 0 {
                    Button(L10n.accounts("Move Up")) { move(metric, onto: metrics[position - 1].id) }
                }
                if position < metrics.count - 1 {
                    Button(L10n.accounts("Move Down")) { move(metric, onto: metrics[position + 1].id) }
                }
            }
        }
    }

    private func move(_ metric: WidgetDescriptor, onto target: String) {
        guard
            layout.reorderMetric(
                dragged: metric.id,
                target: target,
                in: metric.providerID
            )
        else { return }
        let reordered =
            ProviderAccountID.isSharedMetric(metric.id)
            ? layout.sharedSettingsMetrics(for: metric.providerID)
            : layout.accountSettingsMetrics(for: metric.providerID)
        guard let position = reordered.firstIndex(where: { $0.id == metric.id }) else { return }
        AccessibilityNotification.Announcement(
            L10n.accounts(
                "Moved metric %@ to position %lld of %lld.",
                L10n.metrics(metric.title),
                position + 1,
                reordered.count
            )
        ).post()
    }

    private func metricDragGesture(for metric: WidgetDescriptor) -> some Gesture {
        reorderDragGesture(
            id: metric.id,
            coordinateSpaceName: reorderSpaceName,
            rowFrames: rowFrames,
            active: $activeMetricID,
            lift: $reorderLift,
            makeLift: { value in
                let preview = AccountMetricRow(
                    title: L10n.metrics(metric.title),
                    isPinnable: metric.pinnable,
                    isShown: .constant(layout.isMetricEnabled(metric.id)),
                    isPinned: .constant(layout.isMetricPinned(metric.id))
                ) { ReorderGrip() }
                .liftedRowSurface()
                return ReorderLift.make(
                    id: metric.id,
                    payload: .view(AnyView(preview)),
                    value: value,
                    frames: rowFrames
                )
            },
            orderedIDs: { metrics.map(\.id) },
            reorder: {
                layout.reorderMetric(
                    dragged: metric.id,
                    target: $0,
                    in: metric.providerID
                )
            }
        )
    }
}

/// 지표 한 행 — 표시 중인 지표만 Priority에 고정 가능, 고정 불가 지표는 자리 유지.
struct AccountMetricRow<Grip: View>: View {
    let title: String
    let isPinnable: Bool
    @Binding var isShown: Bool
    @Binding var isPinned: Bool
    @ViewBuilder var grip: Grip

    var body: some View {
        HStack(spacing: 10) {
            grip
            Text(title)
                .lineLimit(1)
            Spacer(minLength: 8)
            pinButton
            Toggle(title, isOn: $isShown)
                .labelsHidden()
                .settingsSwitchStyle()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, PanelMetrics.controlRowPadding)
    }

    @ViewBuilder
    private var pinButton: some View {
        if isPinnable {
            Button {
                isPinned.toggle()
            } label: {
                Image(systemName: isPinned ? "pin.fill" : "pin")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isPinned ? .secondary : .tertiary)
                    .frame(width: 16, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!isShown)
            .accessibilityLabel(isPinned ? L10n.accounts("Unpin %@", title) : L10n.accounts("Pin %@", title))
        } else {
            Color.clear.frame(width: 16, height: 22)
        }
    }
}

struct AccountDetailHeader: View {
    @Environment(AppContainer.self) private var container
    @Environment(WidgetDataStore.self) private var dataStore
    let accountID: String
    let problem: String?
    var recovery: AccountRowButton?
    var keychainAccessFailed = false

    var body: some View {
        if let problem {
            let offer = Self.offersRecovery(
                problem: problem,
                status: dataStore.accountStatus(for: accountID, localState: nil),
                needsKeychainApproval: dataStore.needsKeychainApproval(accountID),
                keychainAccessFailed: keychainAccessFailed
            )
            ProblemCard(message: problem, recovery: offer ? recovery : nil)
                .padding(.bottom, PanelMetrics.sectionSpacing)
        } else if dataStore.localSnapshots[accountID]?.credentialExpiry != nil {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                if let notice = container.tokenExpiryNotice(for: accountID, now: max(.now, context.date)) {
                    ProblemCard(message: notice.message, isUpcoming: true, recovery: recovery)
                        .padding(.bottom, PanelMetrics.sectionSpacing)
                }
            }
        }
    }

    static func offersRecovery(
        problem: String,
        status: AccountStatus,
        needsKeychainApproval: Bool,
        keychainAccessFailed: Bool
    ) -> Bool {
        (!status.canSwitch && status.message == problem) || (needsKeychainApproval && keychainAccessFailed)
    }
}

/// 계정에 손볼 일이 있을 때 맨 위 카드.
struct ProblemCard: View {
    let message: String
    var isUpcoming = false
    var recovery: AccountRowButton?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label {
                Text(message)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: isUpcoming ? "clock" : "exclamationmark.triangle.fill")
                    .foregroundStyle(isUpcoming ? Theme.iconGray : Theme.notice)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding([.top, .horizontal], 12)
            if let recovery { recovery.padding(.leading, 24) }
        }
        .font(.system(size: 13))
        .padding(.bottom, recovery == nil ? 12 : 0)
        .cardSurface()
    }
}

/// 등록 계정 이외의 계정 관리 — API 키 교체와 "Remove Account…" 제공.
/// 감지형은 추적만 끄고 로그인 유지. API 키형은 인증 저장소의 키 삭제.
struct ProviderAccountRows: View {
    let provider: Provider
    let keyProvider: (any APIKeyManaging)?
    let onRemoved: () -> Void

    @Environment(AppContainer.self) private var container
    @State private var isConfirming = false
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            if let keyProvider {
                APIKeyRows(provider: keyProvider)
            }
            Button(role: .destructive) {
                isConfirming = true
            } label: {
                Text(L10n.accounts("Remove Account…"))
                    .foregroundStyle(Color(nsColor: .systemRed))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accountActionRowPadding()
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .confirmationDialog(
                L10n.accounts("Remove %@?", container.displayName(for: provider)),
                isPresented: $isConfirming,
                titleVisibility: .visible
            ) {
                Button(L10n.accounts("Remove Account"), role: .destructive, action: remove)
                Button(L10n.accounts("Cancel"), role: .cancel) {}
            } message: {
                if keyProvider is OpenAICostsProvider {
                    Text(L10n.accounts("egasu removes the Admin API key from Keychain and stops tracking costs."))
                } else if keyProvider == nil {
                    Text(
                        L10n.accounts(
                            "egasu stops tracking this account. Your %@ sign-in stays as it is.",
                            provider.displayName
                        )
                    )
                } else {
                    Text(
                        L10n.accounts(
                            "egasu removes API keys from local configuration files and stops tracking this account. Environment keys remain available when you add the account again."
                        )
                    )
                }
            }
            if let error, error != container.dataStore.headerNotice(for: provider.id) {
                AccountStatusRow(status: nil, detail: .removal(error))
            }
        }
        .cardSurface()
    }

    private func remove() {
        do {
            try Self.remove(providerID: provider.id, keyProvider: keyProvider) {
                container.setProviderEnabled($0, for: $1)
            }
            if keyProvider is DeepSeekProvider || keyProvider is OpenAICostsProvider {
                container.dataStore.credentialsDidChange(for: provider.id)
            }
        } catch {
            self.error = UserFacingErrors.message(error)
            return
        }
        onRemoved()
    }

    /// 저장된 키 삭제가 끝나면 추적 해제.
    static func remove(
        providerID: String,
        keyProvider: (any APIKeyManaging)?,
        setEnabled: (Bool, String) -> Void
    ) throws {
        try keyProvider?.deleteAPIKey()
        setEnabled(false, providerID)
    }
}
