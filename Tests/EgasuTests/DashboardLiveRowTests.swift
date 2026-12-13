import SwiftUI
import Vision
import XCTest

@testable import Egasu

@MainActor
final class DashboardLiveRowTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testPopulatedTrendKeepsItsDetailAndSource() {
        var data = sample(title: "Usage Trend")
        data.isChart = true
        data.chartPoints = [.init(value: 120, label: "2026-11-18")]
        data.chartNote = "Local session history"
        for style in DashboardLayoutStyle.allCases {
            let row = liveRow(data, style: style)
            XCTAssertTrue(row.hasDetail)
            XCTAssertEqual(row.valueTooltip(data, now: now), data.chartNote)
            var empty = data
            empty.hasData = false
            XCTAssertFalse(liveRow(empty, style: style).hasDetail)
            empty.hasData = true
            empty.chartPoints = []
            XCTAssertFalse(liveRow(empty, style: style).hasDetail)
        }
    }

    func testTrendTooltipLocalizesLocalAndSharedSources() {
        let translations: [(LanguageSetting, String, String)] = [
            (.korean, "Cursor 사용 기록 기준.", "모든 Mac 합산 · Cursor 사용 기록 기준."),
            (.japanese, "Cursor の使用履歴に基づく値。", "すべての Mac の合計 · Cursor の使用履歴に基づく値。"),
        ]
        for (language, local, shared) in translations {
            L10n.withLanguage(language) {
                var row = DashboardMetricRow(model: .init(label: "Usage Trend", mark: .chart))
                XCTAssertNil(row.chartTooltip)
                row.valueTooltip = WidgetData.cursorUsageHistoryNote
                XCTAssertEqual(row.chartTooltip, local)
                row.valueTooltip = UsageHistorySnapshotRenderer.sharedHistoryPrefix + WidgetData.cursorUsageHistoryNote
                XCTAssertEqual(row.chartTooltip, shared)
                row.valueTooltip = "Custom source"
                XCTAssertEqual(row.chartTooltip, "Custom source")
            }
        }
    }

    func testSoftLimitTooltipConfirmsCrossingAndKeepsTheUsedQualifierInLeftMode() {
        L10n.withLanguage(.english) {
            for mode in [WidgetDisplayMode.used, .remaining] {
                var data = sample()
                data.displayMode = mode
                data.softLimitUsedFraction = 0.95
                data.softLimitReadingExpiresAt = now.addingTimeInterval(15)
                data.used = 94
                XCTAssertEqual(liveRow(data).paceTooltip(data, now: now), "Soft limit at 95% used")
                data.used = 95
                XCTAssertEqual(liveRow(data).paceTooltip(data, now: now), "Soft limit reached at 95% used")
            }
        }
    }

    func testClaudeResetCreditsKeepKindsAndExpiryCountsSeparate() {
        let soon = now.addingTimeInterval(3600)
        let later = now.addingTimeInterval(86_400)
        let sections = RateLimitResetsDetail.claudeSections(
            [
                .init(kind: .weekly, expiresAt: nil),
                .init(kind: .full, expiresAt: later),
                .init(kind: .fiveHour, expiresAt: nil),
                .init(kind: .full, expiresAt: soon),
                .init(kind: .other, expiresAt: nil),
                .init(kind: .full, expiresAt: soon),
                .init(kind: .fable, expiresAt: soon),
                .init(kind: .full, expiresAt: nil),
            ],
            now: now
        )
        XCTAssertEqual(sections.map { $0.entries.map(\.date) }, [[soon, later], [soon], [], [], []])
        XCTAssertEqual(sections.first?.entries.map(\.quantity), [2, 1])
        XCTAssertEqual(sections.map(\.withoutExpiry), [1, 0, 1, 1, 1])
        let translations: [(LanguageSetting, [String])] = [
            (.english, ["Full", "Fable", "5 Hours", "Weekly", "Other"]),
            (.korean, ["전체", "Fable", "5시간", "주간", "기타"]),
            (.japanese, ["全体", "Fable", "5時間", "週間", "その他"]),
        ]
        for (language, expected) in translations {
            L10n.withLanguage(language) { XCTAssertEqual(sections.map(\.title), expected) }
        }
    }

    func testClaudeResetDetailsAreReadOnlyWithOrWithoutLiveKinds() throws {
        let provider = ClaudeProvider.makeProvider(id: "claude@12345678")
        let descriptor = try XCTUnwrap(
            ClaudeProvider(provider: provider).widgetDescriptors.first { $0.id == "\(provider.id).rateLimitResets" }
        )
        let expiry = now.addingTimeInterval(3600)
        let credits: [ClaudeResetCredit] = [
            .init(kind: .full, expiresAt: expiry), .init(kind: .weekly, expiresAt: nil),
        ]
        var snapshot = ProviderSnapshot(
            providerID: provider.id,
            displayName: provider.displayName,
            lines: [
                .values(
                    label: descriptor.metricLabel,
                    values: [.init(number: 2, kind: .count, label: "available")],
                    expiriesAt: [expiry]
                )
            ]
        )
        snapshot.codexResetClaimBinding = try XCTUnwrap(
            CodexResetClaimBinding(
                authState: .init(auth: CodexAuth(tokens: CodexTokens(accessToken: "fixture-token")), source: .keychain)
            )
        )
        func resolve() -> DashboardLine {
            let data = WidgetDataResolver.resolve(descriptor, snapshot: snapshot, codexResetWatch: .init())
            return DashboardLine(descriptor: descriptor, data: data)
        }
        for details: [ClaudeResetCredit]? in [credits, nil] {
            snapshot.claudeResetCredits = details
            let line = resolve()
            XCTAssertTrue(line.isVisible)
            XCTAssertEqual(line.data.unboundedDetail, L10n.metrics("%@ held", "2"))
            XCTAssertNil(line.data.codexResetClaimBinding)
            let row = DashboardLiveRow(line: line)
            XCTAssertTrue(row.hasDetail)
            let detail = try XCTUnwrap(row.claudeResetDetail(at: now))
            XCTAssertEqual(detail.count, 2)
            XCTAssertEqual(detail.expiries, [expiry])
            XCTAssertEqual(detail.claudeCredits, details)
            XCTAssertNil(detail.claim)
            XCTAssertNil(detail.claimBinding)
            XCTAssertTrue(detail.showsHeldCount)
            let afterExpiry = try XCTUnwrap(row.claudeResetDetail(at: expiry))
            XCTAssertEqual(afterExpiry.count, 1)
            XCTAssertEqual(afterExpiry.expiries, [])
            XCTAssertEqual(afterExpiry.claudeCredits, details.map { [$0[1]] })
            XCTAssertEqual(line.data.presented(at: expiry).resetCreditCount, 1)
        }
        snapshot.lines = [.values(label: descriptor.metricLabel, values: [.init(number: 0, kind: .count)])]
        XCTAssertFalse(resolve().isVisible)
        snapshot.lines = []
        XCTAssertFalse(resolve().isVisible)
    }

    func testRestoredClaudeCreditExpiresWithoutKindMetadataOrAnotherRefresh() throws {
        let suite = "reset-expiry.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let provider = ClaudeProvider.makeProvider(id: "claude@12345678")
        let descriptor = try XCTUnwrap(
            ClaudeProvider(provider: provider).widgetDescriptors.first { $0.id.hasSuffix(".rateLimitResets") }
        )
        let start = now
        let expiry = start.addingTimeInterval(10)
        var live = ProviderSnapshot(
            providerID: provider.id,
            displayName: provider.displayName,
            lines: [
                .values(
                    label: descriptor.metricLabel,
                    values: [.init(number: 1, kind: .count, label: "available")],
                    expiriesAt: [expiry]
                )
            ],
            refreshedAt: start,
            liveQuotaObservedAt: start
        )
        live.claudeResetCredits = [.init(kind: .full, expiresAt: expiry)]
        ProviderSnapshotCache(userDefaults: defaults, storageDomainName: suite, now: { start })
            .store(live, producedByIdentityKey: "user|org")
        let cache = ProviderSnapshotCache(userDefaults: defaults, storageDomainName: suite, now: { expiry })
        let restored = try XCTUnwrap(
            cache.loadSnapshots(providerIDs: [provider.id], identityKeys: [provider.id: "user|org"])[provider.id]
        )
        XCTAssertNil(restored.claudeResetCredits)
        for snapshot in [live, restored] {
            let data = WidgetDataResolver.resolve(descriptor, snapshot: snapshot, codexResetWatch: .init())
            let row = DashboardLiveRow(line: DashboardLine(descriptor: descriptor, data: data))
            XCTAssertEqual(row.schedule?.deadline, expiry)
            XCTAssertEqual(row.claudeResetDetail(at: start)?.count, 1)
            XCTAssertEqual(row.claudeResetDetail(at: expiry)?.count, 0)
            let expired = data.presented(at: expiry)
            XCTAssertFalse(DashboardLine(descriptor: descriptor, data: expired).isVisible)
            XCTAssertTrue(expired.expiriesAt.isEmpty)
            XCTAssertNil(expired.expirySeverity(now: expiry))
        }
    }

    func testBankedResetsDropExpiredQuantitiesAndClaimTargets() throws {
        let descriptor = try XCTUnwrap(
            AntigravityProvider().widgetDescriptors.first { $0.id == "antigravity.bankedResets" }
        )
        let later = now.addingTimeInterval(60)
        let held = AntigravityBankedReset(
            resetID: "held",
            label: nil,
            expiresAt: later,
            claimable: false,
            ineligibleReason: .usageBelowThreshold,
            remainingCount: 2
        )
        for quantity in [3, 10_001] {
            let resets: [AntigravityBankedReset] = [
                .init(
                    resetID: "expires",
                    label: nil,
                    expiresAt: now,
                    claimable: true,
                    ineligibleReason: nil,
                    remainingCount: quantity
                ),
                held,
            ]
            var snapshot = ProviderSnapshot(
                providerID: descriptor.providerID,
                displayName: "Antigravity",
                lines: [AntigravityBankedResetParser.line(for: resets)]
            )
            snapshot.antigravityBankedResets = .init(resets: resets, origin: .languageServer(.app))
            let data = WidgetDataResolver.resolve(descriptor, snapshot: snapshot, codexResetWatch: .init())
            XCTAssertEqual(data.resetCreditCount, quantity + 2)
            let active = data.presented(at: now)
            XCTAssertEqual(active.antigravityBankedResets?.resets, [held])
            XCTAssertEqual(active.resetCreditCount, 2)
            XCTAssertEqual(active.unboundedDetail, L10n.metrics("%@ held", "2"))
            XCTAssertEqual(active.presented(at: later).resetCreditCount, 0)
            snapshot.antigravityBankedResets = nil
            let cached = WidgetDataResolver.resolve(descriptor, snapshot: snapshot, codexResetWatch: .init())
            let remaining = cached.presented(at: now)
            if quantity == 3 {
                XCTAssertEqual(remaining.resetCreditCount, 2)
                XCTAssertEqual(remaining.presented(at: later).resetCreditCount, 0)
            } else {
                XCTAssertFalse(remaining.hasData, "수량을 복원할 수 없는 대량 응답의 만료 후 잔량은 표시하지 않음")
            }
        }
    }

    func testOnlyReachedRowsScheduleAOneOffUpdateAtTheReadingExpiry() throws {
        let expiry = now.addingTimeInterval(15)
        var data = sample()
        data.softLimitUsedFraction = 0.9
        data.softLimitReadingExpiresAt = expiry
        XCTAssertNil(liveRow(data).schedule)
        data.used = 95
        let oneOff = try XCTUnwrap(liveRow(data).schedule)
        XCTAssertEqual(Array(oneOff.entries(from: now, mode: .normal).prefix(4)), [now, expiry])
        data.resetsAt = now.addingTimeInterval(300)
        let countdown = try XCTUnwrap(liveRow(data).schedule)
        XCTAssertEqual(
            Array(countdown.entries(from: now, mode: .normal).prefix(4)),
            [now, expiry, now.addingTimeInterval(30), now.addingTimeInterval(60)]
        )
    }

    func testExpiredForecastTooltipDropsTheOldVoteAndDeadline() {
        var data = sample(title: "Reset Watch")
        data.forecast = .init(deadline: now.addingTimeInterval(60), communityYesPercent: 79)
        L10n.withLanguage(.english) {
            let row = liveRow(data)
            XCTAssertTrue(row.valueTooltip(data, now: now)?.contains("79%") == true)
            XCTAssertNil(row.valueTooltip(data, now: now.addingTimeInterval(61)))
            XCTAssertNil(data.forecastTooltip(now: now.addingTimeInterval(61)))
            data.forecast?.refreshFailed = true
            XCTAssertEqual(
                liveRow(data).valueTooltip(data, now: now.addingTimeInterval(61)),
                "Unavailable · Retry later"
            )
        }
    }

    func testCachedForecastFailureStaysVisibleInMinimalAndCards() throws {
        var data = sample(title: "Reset Watch")
        data.forecast = .init(deadline: now.addingTimeInterval(3600), refreshFailed: true)
        for language in LanguageSetting.allCases {
            try L10n.withLanguage(language) {
                let model = data.dashboardRow(now: now)
                guard case .bar(_, _, _, let reset, _) = model.mark else {
                    return XCTFail("Expected cached forecast")
                }
                XCTAssertEqual(reset, L10n.metrics("Failed"))
                XCTAssertEqual(model.cardReset, L10n.metrics("Cached forecast · Refresh failed"))
                let image = try XCTUnwrap(
                    ShareCardRenderer.image(
                        for: Text(try XCTUnwrap(reset)).font(DashboardMetricRow.resetFont).fixedSize()
                    )
                )
                XCTAssertLessThanOrEqual(image.size.width, DashboardGrid.resetWidth)
            }
        }
    }

    func testBothLayoutsRenderTheTrendAndCachedRefreshFailure() throws {
        try L10n.withLanguage(.english) {
            var trend = sample(title: "Usage Trend")
            trend.isChart = true
            trend.chartPoints = [.init(value: 20, label: "Day 1"), .init(value: 120, label: "Day 2")]
            var forecast = sample(title: "Reset Watch")
            forecast.forecast = .init(deadline: now.addingTimeInterval(3600), refreshFailed: true)
            var chartHeights: [DashboardLayoutStyle: Int] = [:]

            for style in DashboardLayoutStyle.allCases {
                let chart = try render(trend, style: style)
                chartHeights[style] = chart.height
                let pixels = try XCTUnwrap(chart.dataProvider?.data) as Data
                let bytes = [UInt8](pixels)
                var hasBluePixel = false
                for offset in stride(from: 0, to: bytes.count - 3, by: 4) {
                    let red = Int(bytes[offset])
                    let green = Int(bytes[offset + 1])
                    let blue = Int(bytes[offset + 2])
                    if blue > red + 30 && blue > green + 10 {
                        hasBluePixel = true
                        break
                    }
                }
                XCTAssertTrue(hasBluePixel, "\(style): Usage Trend 막대 표시")

                let failure = try render(forecast, style: style)
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.recognitionLanguages = ["en-US"]
                request.usesLanguageCorrection = false
                try VNImageRequestHandler(cgImage: failure).perform([request])
                let text =
                    request.results?.compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ") ?? ""
                XCTAssertTrue(text.lowercased().contains("failed"), "\(style): \(text)")
            }
            XCTAssertGreaterThan(try XCTUnwrap(chartHeights[.cards]), try XCTUnwrap(chartHeights[.minimal]))
        }
    }

    func testTrendSummaryLocalizesDayCountRangeAndMiddlePeak() {
        let points = [
            MetricChartPoint(value: 120, label: "Day 1", valueLabel: "120"),
            MetricChartPoint(value: 240, label: "Day 2", valueLabel: "240"),
            MetricChartPoint(value: 10, label: "Day 3", valueLabel: "10"),
        ]
        let summaries: [(LanguageSetting, String)] = [
            (.english, "3 days, Day 1 to Day 3, peak 240 tokens."),
            (.korean, "Day 1부터 Day 3까지 3일, 최대 240 토큰."),
            (.japanese, "Day 1からDay 3までの3日間、最大240 トークン。"),
        ]
        for (language, expected) in summaries {
            L10n.withLanguage(language) {
                for style in DashboardLayoutStyle.allCases {
                    let row = DashboardMetricRow(
                        model: .init(label: "Usage Trend", mark: .chart),
                        chartPoints: points,
                        layoutStyle: style
                    )
                    XCTAssertEqual(row.chartAccessibilitySummary, expected)
                }
                let empty = DashboardMetricRow(model: .init(label: "Usage Trend", mark: .chart))
                XCTAssertEqual(empty.chartAccessibilitySummary, "")
            }
        }
    }

    private func render(_ data: WidgetData, style: DashboardLayoutStyle) throws -> CGImage {
        let row = DashboardMetricRow(
            model: data.dashboardRow(now: now),
            chartPoints: data.chartPoints,
            layoutStyle: style
        )
        .frame(width: PanelMetrics.width - PanelMetrics.margin * 2)
        .padding(8)
        .background(Color.white)
        .environment(\.colorScheme, .light)
        .environment(\.hoverTooltipsDisabled, true)
        .environment(\.drawsLevelsAsShapes, true)
        let renderer = ImageRenderer(content: row)
        renderer.scale = 2
        let rendered = try XCTUnwrap(renderer.cgImage)
        let context = try XCTUnwrap(
            CGContext(
                data: nil,
                width: rendered.width,
                height: rendered.height,
                bitsPerComponent: 8,
                bytesPerRow: rendered.width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        context.draw(rendered, in: CGRect(x: 0, y: 0, width: rendered.width, height: rendered.height))
        return try XCTUnwrap(context.makeImage())
    }

    func testDashboardColorsUseTheSharedRemainingLimitsEvenWhenPacingDiffers() {
        var data = sample()
        data.priorityLimits = PriorityLimits(warning: 60, critical: 20)
        data.resetsAt = now.addingTimeInterval(4 * 3600)
        data.periodDurationMs = 5 * 3600 * 1000
        for (used, expected) in [(30.0, WidgetData.MeterSeverity.normal), (40, .warning), (80, .critical)] {
            data.used = used
            guard case .bar(_, let severity, _, _, _) = data.dashboardRow(now: now).mark else {
                return XCTFail("Expected a quota meter")
            }
            XCTAssertEqual(severity, expected)
        }
    }

    func testEmptyAccountsHideWithoutRemovingWaitingOrFailedAccounts() {
        let provider = MockData.codex
        var account = DashboardAccount(provider: provider, providerName: "Codex", name: "Work", lines: [])
        XCTAssertFalse(account.isVisible(headerNotice: { _ in nil }))
        XCTAssertTrue(account.isVisible(headerNotice: { _ in "Sign in again" }))
        account.waitingMetricIDs = ["codex.weekly"]
        XCTAssertTrue(account.isVisible(headerNotice: { _ in nil }))
    }

    private func sample(title: String = "Weekly") -> WidgetData {
        WidgetData(title: title, icon: .providerMark("codex"), kind: .percent, used: 50, limit: 100)
    }

    private func liveRow(_ data: WidgetData, style: DashboardLayoutStyle = .minimal) -> DashboardLiveRow {
        let descriptor = WidgetDescriptor(id: "codex.test", providerID: "codex", metricLabel: data.title, sample: data)
        return DashboardLiveRow(line: .init(descriptor: descriptor, data: data), layoutStyle: style)
    }
}
