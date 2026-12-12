import SwiftUI

/// Antigravity 초기화권 목록 — 항목별 사용 가능 여부와 Use → Reset 2단계 확인.
/// `claim`이 nil(미리보기·공유 렌더)이면 읽기 전용.
struct AntigravityBankedResetsDetail: View {
    let resets: [AntigravityBankedReset]
    var onHoverChange: (Bool) -> Void
    var onPinChange: ((Bool) -> Void)?
    var onClaimResult: (() -> Void)?
    var openedExplicitly = false
    /// 행의 팝오버 표시 상태 — Reduce Motion 팝오버는 닫혀도 뷰가 남으므로 닫힘 신호로 사용.
    var isPresented = true
    /// 요청 ID는 router가 초기화권마다 보관 — 팝오버를 닫아도 재시도 ID 유지.
    var claim: ((_ resetID: String) async -> ResetClaimOutcome)?

    @State private var confirming: AntigravityBankedReset?
    @State private var claimingID: String?
    @State private var hoveredID: String?
    @State private var claimTask: Task<Void, Never>?
    @State private var banner: RateLimitResetsDetail.Banner?
    @State private var finished = false

    private static let width: CGFloat = 250
    private static let flowAnimation: Animation = .snappy(duration: 0.25)

    private var busy: Bool { confirming != nil || claimingID != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let banner {
                bannerView(banner)
                    .transition(.scale(scale: 0.95, anchor: .top).combined(with: .opacity))
            }
            ForEach(Self.ordered(resets), id: \.resetID) { reset in
                if let confirming, reset.claimable, reset.matchesClaimTarget(confirming) {
                    confirmCard(confirming)
                } else if claimingID == reset.resetID {
                    claimingRow
                } else {
                    row(reset)
                }
            }
        }
        .padding(14)
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .onContinuousHover { phase in
            switch phase {
            case .active: onHoverChange(true)
            case .ended: onHoverChange(false)
            }
        }
        // 같은 ID라도 만료 시각이 달라지면 새로 확인.
        .onChange(of: resets) { _, newValue in
            if let confirming, !newValue.contains(where: { $0.claimable && $0.matchesClaimTarget(confirming) }) {
                cancelConfirm()
            }
        }
        // 닫을 때마다 흐름 초기화 — Reduce Motion 팝오버는 닫아도 뷰 상태를 유지.
        .onChange(of: isPresented) { _, shown in
            if !shown { resetClaimState() }
        }
        .onDisappear { resetClaimState() }
    }

    /// 사용 가능 항목 먼저, 그다음 만료 임박 순. 만료 없는 항목은 뒤에 배치.
    static func ordered(_ resets: [AntigravityBankedReset]) -> [AntigravityBankedReset] {
        resets.enumerated().sorted { lhs, rhs in
            if lhs.element.claimable != rhs.element.claimable { return lhs.element.claimable }
            switch (lhs.element.expiresAt, rhs.element.expiresAt) {
            case (let left?, let right?) where left != right: return left < right
            case (.some, nil): return true
            case (nil, .some): return false
            default: return lhs.offset < rhs.offset
            }
        }.map(\.element)
    }

    /// 사용 불가 이유(있으면)와 만료 문구를 각각 한 줄로 반환.
    static func statusLines(for reset: AntigravityBankedReset, now: Date = Date()) -> [String] {
        let reason: String? =
            switch reset.ineligibleReason {
            case .usageBelowThreshold: L10n.dashboard("Available after you use more of this limit")
            case .planManagerOnly: L10n.dashboard("Only your Google One family plan manager can redeem banked resets")
            case .other: L10n.dashboard("Not available right now")
            case nil: nil
            }
        return [reason, expiryText(reset.expiresAt, now: now)].compactMap { $0 }
    }

    private static func expiryText(_ expiresAt: Date?, now: Date) -> String {
        guard let expiry = expiresAt else { return L10n.dashboard("No expiration") }
        guard let when = Formatters.whenLabel(at: expiry, mode: .absolute, now: now),
            Formatters.whenLabel(at: expiry, mode: .relative, now: now) != Formatters.imminent
        else { return L10n.dashboard("Expiring soon") }
        return L10n.dashboard("Expires %@", when)
    }

    private func row(_ reset: AntigravityBankedReset) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(reset.label ?? L10n.dashboard("Banked Reset"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if reset.availableCount > 1 {
                        Text(verbatim: "×\(reset.availableCount.formatted())")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize()
                    }
                }
                ForEach(Self.statusLines(for: reset), id: \.self) { line in
                    Text(line)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            if claim != nil, reset.claimable, openedExplicitly || hoveredID == reset.resetID, !busy {
                Button(L10n.dashboard("Use")) { beginConfirm(reset) }
                    .controlSize(.small)
                    .disabled(finished)
                    .transition(.opacity)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onHover { inside in
            if inside { hoveredID = reset.resetID } else if hoveredID == reset.resetID { hoveredID = nil }
        }
        .animation(.easeOut(duration: 0.12), value: hoveredID)
        .accessibilityElement(children: .combine)
    }

    private func confirmCard(_ reset: AntigravityBankedReset) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.dashboard("Use this reset?"))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.primary)
            Text(L10n.dashboard("Immediately reset your usage limits. This can't be undone."))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button {
                    runClaim(reset)
                } label: {
                    Text(L10n.dashboard("Reset")).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                Button {
                    cancelConfirm()
                } label: {
                    Text(L10n.dashboard("Cancel")).frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(10)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.quaternary.opacity(0.5))
        }
    }

    private var claimingRow: some View {
        HStack(spacing: 8) {
            Text(L10n.dashboard("Resetting your usage…"))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            ProgressView().controlSize(.small)
        }
        .frame(height: 29)
    }

    private func bannerView(_ banner: RateLimitResetsDetail.Banner) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: banner.icon)
                .font(.system(size: 14))
                .foregroundStyle(banner.tint)
                .accessibilityHidden(true)
            Text(banner.text)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(banner.tint)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(9)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(banner.tint.opacity(0.12))
        }
    }

    // MARK: - Claim flow

    private func beginConfirm(_ reset: AntigravityBankedReset) {
        guard claim != nil, reset.claimable, !reset.isExpired(at: Date()), !busy, !finished else { return }
        withAnimation(Self.flowAnimation) {
            banner = nil
            hoveredID = nil
            confirming = reset
        }
        onPinChange?(true)
    }

    private func cancelConfirm() {
        withAnimation(Self.flowAnimation) { confirming = nil }
        onPinChange?(false)
    }

    private func runClaim(_ reset: AntigravityBankedReset) {
        guard let claim, confirming == reset, claimingID == nil else { return }
        guard !reset.isExpired(at: Date()) else { return cancelConfirm() }
        withAnimation(Self.flowAnimation) {
            confirming = nil
            claimingID = reset.resetID
        }
        claimTask = Task {
            let outcome = await claim(reset.resetID)
            guard !Task.isCancelled else { return }
            claimTask = nil
            withAnimation(Self.flowAnimation) {
                claimingID = nil
                apply(outcome)
            }
            if let onClaimResult { onClaimResult() } else { onPinChange?(false) }
        }
    }

    /// 진행 중 요청 취소와 화면 흐름 초기화. 재시도 요청 ID는 router가 유지.
    private func resetClaimState() {
        claimTask?.cancel()
        claimTask = nil
        confirming = nil
        claimingID = nil
        hoveredID = nil
        banner = nil
        finished = false
        onPinChange?(false)
    }

    private func apply(_ outcome: ResetClaimOutcome) {
        switch outcome {
        case .success:
            finished = true
            banner = .init(text: L10n.dashboard("Reset claimed. Enjoy!"), icon: "checkmark.circle.fill", tint: .green)
        case .nothingToReset:
            banner = .init(
                text: L10n.dashboard("Your usage doesn't need a reset yet"),
                icon: "info.circle.fill",
                tint: .accentColor
            )
        case .noCredit:
            banner = .init(
                text: L10n.dashboard("That reset is no longer available"),
                icon: "exclamationmark.triangle.fill",
                tint: .orange
            )
        case .failed:
            banner = .init(
                text: L10n.dashboard("Couldn't reset usage. Please try again."),
                icon: "xmark.circle.fill",
                tint: .red
            )
        }
    }
}
