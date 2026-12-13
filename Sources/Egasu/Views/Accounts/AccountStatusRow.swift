import SwiftUI

/// 상태 배지와 별개로 작업 결과와 저장 로그인 확인 사유를 보존.
struct AccountStatusDetail: Equatable {
    let title: String?
    private let messages: [String]
    var message: String { messages.joined(separator: "\n") }

    static func signIn(_ issues: [AccountReSignInIssue]) -> Self? {
        guard let first = issues.first else { return nil }
        let title =
            if case .savedWithCleanupFailure = first {
                L10n.accounts("Cleanup Failed")
            } else {
                L10n.accounts("Sign-In Failed")
            }
        return Self(title: title, messages: issues.map { $0.message() })
    }

    static func switching(_ message: String) -> Self {
        Self(title: L10n.accounts("Switch Failed"), messages: [message])
    }

    static func removal(_ message: String) -> Self {
        Self(title: L10n.accounts("Removal Failed"), messages: [message])
    }

    static func make(
        header: String?,
        status: AccountStatus,
        localState: AccountSignInProbe.State?,
        actionError: Self?,
        switchRecoveryError: String? = nil
    ) -> Self? {
        var messages = actionError?.messages.filter { $0 != header } ?? []
        var title = messages.isEmpty ? nil : actionError?.title
        func append(_ reason: String?, summary: String? = nil) {
            guard let reason, reason != header, !messages.contains(reason) else { return }
            messages.append(reason)
            title = title ?? summary
        }
        if let switchRecoveryError {
            append(switchRecoveryError, summary: L10n.accounts("Switch Failed"))
        }
        // 키체인을 읽지 못해도 기존 로그인 필요 배지가 유지되는 경우가 있음.
        if case .readFailed(let reason) = localState {
            append(reason, summary: L10n.accounts("Keychain Access Failed"))
        }
        append(status.message)
        guard !messages.isEmpty else { return nil }
        return Self(title: title, messages: messages)
    }
}

/// 추가 사유가 있는 상태 행만 펼칠 수 있으며, 상태나 오류가 바뀌면 다시 접음.
struct AccountStatusRow: View {
    let status: AccountStatus?
    let detail: AccountStatusDetail?
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let detail {
                Button {
                    isExpanded.toggle()
                } label: {
                    label
                }
                .buttonStyle(.plain)
                .accessibilityValue(L10n.accounts(isExpanded ? "Expanded" : "Collapsed"))
                if isExpanded {
                    Text(detail.message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                }
            } else {
                label
            }
        }
        .onChange(of: detail) { isExpanded = false }
        .onChange(of: status) { isExpanded = false }
    }

    private var label: some View {
        HStack(spacing: 8) {
            Text(L10n.accounts("Status"))
            if let title = detail?.title {
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.notice)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if let status { AccountStatusBadge(state: status).fixedSize() }
            if detail != nil {
                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .accountActionRowPadding()
        .contentShape(Rectangle())
    }
}
