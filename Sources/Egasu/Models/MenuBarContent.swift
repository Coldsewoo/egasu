import Foundation

/// 메뉴 막대 스트립 내용 — Priority 보드에서 고른 항목, 넘친 개수, 업데이트 점.
struct MenuBarContent: Equatable {
    struct Item: Equatable, Identifiable {
        let id: String
        let icon: IconSource
        let providerName: String
        var badge: String?
        let label: String
        var shortLabel: String
        let value: String
        var fraction: Double? = nil

        var accountLabel: String?
        var displayedLabel: String { accountLabel ?? shortLabel }

        mutating func configureText(showMetric: Bool, accountName: String?, periodMs: Int?) {
            accountLabel = accountName
            if !showMetric { shortLabel = "" }
            if accountName != nil {
                badge = showMetric ? periodMs.flatMap(Self.periodBadge) : nil
            }
        }

        private static func periodBadge(_ milliseconds: Int) -> String? {
            guard milliseconds > 0 else { return nil }
            for (unit, suffix) in [(MetricPeriod.dayMs, "d"), (3_600_000, "h"), (60_000, "m")] {
                if milliseconds.isMultiple(of: unit) { return "\(milliseconds / unit)\(suffix)" }
            }
            return nil
        }
        var resetCountdown: String?

        var displayedValue: String {
            resetCountdown.map { "\(value) \($0)" } ?? value
        }
    }

    let items: [Item]
    var overflow = 0
    var updateAvailable = false
    /// 새 조회 없이 메뉴 막대 내용이 바뀌는 가장 이른 시각.
    var nextInvalidation: Date?

    var isEmpty: Bool { items.isEmpty }

    func showingExtraIndicators(_ show: Bool) -> Self {
        var content = self
        if !show {
            content.overflow = 0
            content.updateAvailable = false
        }
        return content
    }

    /// 그림이 같은지 — `nextInvalidation`은 다음 재렌더 시각일 뿐 그림에 영향 없음(렌더 캐시 키).
    func drawsSame(as other: MenuBarContent) -> Bool {
        items == other.items && overflow == other.overflow && updateAvailable == other.updateAvailable
    }

    var accessibilityText: String {
        let shown = items.map { item in
            let reading = "\(item.providerName) \(item.label) \(item.value)"
            guard let countdown = item.resetCountdown else { return reading }
            return reading + ", " + L10n.metrics("Resets in %@", countdown)
        }
        let more = overflow > 0 ? [L10n.dashboard("%lld more", overflow)] : []
        let update = updateAvailable ? [L10n.dashboard("Update Available")] : []
        return (shown + more + update).joined(separator: "; ")
    }
}

struct MenuBarResetCountdown {
    let text: String
    let nextTick: Date

    init?(reset: Date, now: Date) {
        let seconds = reset.timeIntervalSince(now)
        guard seconds > 0, let minutes = Int(exactly: floor(seconds / 60)) else { return nil }
        switch minutes {
        case 0: text = L10n.metrics("<1m")
        case 1..<60: text = L10n.metrics("%lldm", minutes)
        case 60..<1_440: text = L10n.metrics("%lldh+", minutes / 60)
        default: text = L10n.metrics("%lldd+", minutes / 1_440)
        }
        // 정확히 60초 남았으면 1m. 분 경계 직후에 새 값을 계산해 같은 시각의 반복 예약 방지.
        nextTick = minutes == 0 ? reset : reset.addingTimeInterval(0.001 - Double(minutes) * 60)
    }
}

/// 계정 이니셜 배지 — 단어 첫 글자, 여러 단어면 첫·마지막 단어 첫 글자("Attention Machine 1" → "A1").
enum AccountInitials {
    static func tag(for name: String) -> String {
        let initials = name.split(whereSeparator: \.isWhitespace).compactMap(\.first)
        guard let first = initials.first else { return "" }
        let letters = initials.count > 1 ? [first, initials[initials.count - 1]] : [first]
        return String(letters).uppercased()
    }
}

@MainActor
enum MenuBarContentBuilder {
    private static let genericWords: Set<String> = ["models", "bot", "usage"]
    static let rankingTick: TimeInterval = 30

    /// 소진 임박·Priority·고정만 중 선택 — 고정 전용은 사용자가 저장한 계정·지표 순서 유지.
    /// 데이터 없는 행(실패한 예측 등)은 자리를 차지하지 않음. 계정 배지는 `multiAccountFamilies`의 패밀리에만.
    /// Priority 모드에서 고정하지 않은 소진됨은 남는 칸에만 표시하고 `+N`에 세지 않음.
    static func build(
        board: PriorityBoard,
        limit: MenuBarLimit,
        selection: MenuBarSelection = .runningOut,
        multiAccountFamilies: Set<String> = [],
        style: MenuBarStyle = .text,
        showMetricLabels: Bool = true,
        showAccountNames: Bool = false,
        hideAccountNames: Bool = false,
        showResetCountdown: Bool = false,
        now: Date = Date()
    ) -> MenuBarContent {
        guard limit != .iconOnly else { return MenuBarContent(items: []) }
        let counted: [(DashboardAccount, DashboardLine)] =
            switch selection {
            case .runningOut: board.runningOut.map { ($0.account, $0.line) }
            case .priority:
                board.pinned.map { ($0.account, $0.line) }
                    + (board.attention + board.useItOrLoseIt).map { ($0.account, $0.line) }
            case .pinnedOnly: board.pinned.map { ($0.account, $0.line) }
            }
        let usedUp = selection == .priority ? board.usedUp.map { ($0.account, $0.line) } : []
        func withData(
            _ candidates: [(DashboardAccount, DashboardLine)]
        ) -> [(DashboardAccount, DashboardLine, WidgetData)] {
            candidates.compactMap { account, line in
                let presented = line.data.presented(at: now)
                guard presented.hasData, style != .bars || presented.isBounded,
                    !presented.showsResetExpiries || presented.resetCreditCount > 0
                else { return nil }
                return (account, line, presented)
            }
        }
        let countedEntries = withData(counted)
        let shownEntries = (countedEntries + withData(usedUp)).prefix(limit.count)
        var nextCountdownTick: Date?
        let items = shownEntries.map { account, line, presented in
            let label = line.data.localizedTitle
            let isSibling = multiAccountFamilies.contains(AppContainer.dashboardFamilyID(for: account.id))
            let badge =
                isSibling && !hideAccountNames
                ? account.name.map(AccountInitials.tag).flatMap { $0.isEmpty ? nil : $0 } : nil
            var item = MenuBarContent.Item(
                id: line.id,
                icon: account.provider.icon,
                providerName: hideAccountNames ? account.providerName : account.fullName,
                badge: badge,
                label: label,
                shortLabel: shortLabel(label, metricLabel: line.descriptor.metricLabel),
                value: presented.menuBarValue,
                fraction: presented.isBounded ? presented.fraction : nil
            )
            if style == .text {
                item.configureText(
                    showMetric: showMetricLabels,
                    accountName: showAccountNames && !hideAccountNames ? account.name : nil,
                    periodMs: presented.periodDurationMs
                )
            }
            if showResetCountdown, style == .text, presented.kind == .percent, presented.isQuotaMeter,
                presented.hasResetLabel(now: now),
                let reset = presented.resetsAt, let countdown = MenuBarResetCountdown(reset: reset, now: now)
            {
                item.resetCountdown = countdown.text
                nextCountdownTick = min(nextCountdownTick ?? countdown.nextTick, countdown.nextTick)
            }
            return item
        }
        // 마지막 초기화권이나 갱신에 실패한 예측이 만료되면 넘친 항목 수도 변경.
        let deadlines = countedEntries.compactMap { _, _, data in
            data.showsResetExpiries ? data.expiriesAt.min() : data.forecastDeadline
        }.filter { $0 > now }
        let ranked = selection == .runningOut ? board.runningOut : board.attention
        let tick =
            selection != .pinnedOnly && PriorityBoard.requiresRankingClock(for: ranked, at: now)
            ? [now.addingTimeInterval(rankingTick)] : []
        let priorityDeadline = selection == .priority ? board.nextUseItOrLoseItChange : nil
        return MenuBarContent(
            items: items,
            overflow: max(0, countedEntries.count - items.count),
            nextInvalidation: (deadlines + tick + [priorityDeadline, nextCountdownTick].compactMap { $0 }).min()
        )
    }

    /// 계정이 둘 이상인 패밀리 — 메뉴 막대에서 계정 이니셜 배지로 구분.
    static func multiAccountFamilies(_ accounts: [DashboardAccount]) -> Set<String> {
        let counts = Dictionary(grouping: accounts, by: { AppContainer.dashboardFamilyID(for: $0.id) }).mapValues(
            \.count
        )
        return Set(counts.filter { $0.value > 1 }.keys)
    }

    /// 기간 라벨은 짧은 번역 사용. 다른 라벨은 끝의 일반 단어 생략.
    static func shortLabel(_ label: String, metricLabel: String) -> String {
        switch metricLabel.lowercased() {
        case "today": return L10n.metrics("T")
        case "yesterday": return L10n.metrics("Y")
        case "last 30 days": return L10n.metrics("M")
        default: break
        }
        var words = label.split(separator: " ")
        guard words.count > 1, let last = words.last, genericWords.contains(last.lowercased()) else { return label }
        words.removeLast()
        return words.joined(separator: " ")
    }
}
