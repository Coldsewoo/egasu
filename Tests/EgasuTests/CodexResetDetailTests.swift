import AppKit
import SwiftUI
import XCTest

@testable import Egasu

@MainActor
final class CodexResetDetailTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testExcessCreditsOnlyExposeDatesThatAgreeWithTheReportedCount() throws {
        let active = try codexResetData(
            #"{"available_count":1,"credits":[{"expires_at":1799999999},{"expires_at":1800086400}]}"#
        ).presented(at: now)
        XCTAssertEqual(active.resetCreditCount, 1)
        XCTAssertEqual(active.expiriesAt, [now.addingTimeInterval(86_400)])

        let ambiguous = try codexResetData(
            #"{"available_count":1,"credits":[{"expires_at":1800043200},{"expires_at":1800086400}]}"#
        )
        XCTAssertEqual(ambiguous.resetCreditCount, 1)
        XCTAssertTrue(ambiguous.expiriesAt.isEmpty)

        let empty = try codexResetData(#"{"available_count":0,"credits":[{"expires_at":1800086400}]}"#)
        XCTAssertEqual(empty.resetCreditCount, 0)
        XCTAssertTrue(empty.expiriesAt.isEmpty)
    }

    func testGroupsCreditsWithTheSameExpiry() throws {
        let data = try codexResetData(
            """
            {
              "available_count": 2,
              "credits": [
                {"id":"first", "expires_at":1800086400},
                {"id":"second", "expires_at":1800086400}
              ]
            }
            """
        )

        XCTAssertEqual(data.expiriesAt.count, 2)
        let entries = RateLimitResetsDetail.entries(from: data.expiriesAt, now: now)
        XCTAssertEqual(entries.map(\.date), [now.addingTimeInterval(86_400)])
        XCTAssertEqual(entries.map(\.quantity), [2])
    }

    func testKeepsCreditsWithUnknownExpiryAlongsideTimeline() throws {
        let data = try codexResetData(
            """
            {
              "available_count": 3,
              "credits": [
                {"id":"known", "expires_at":1800086400},
                {"id":"missing"},
                {"id":"null", "expires_at":null}
              ]
            }
            """
        )

        XCTAssertEqual(data.resetCreditCount, 3)
        XCTAssertEqual(data.expiriesAt.count, 1)
        let content = RateLimitResetsDetail.content(count: data.resetCreditCount, expiries: data.expiriesAt, now: now)
        guard case .timeline(let entries, let unknownCount) = content else {
            return XCTFail("expected timeline alongside the count of unknown expiries")
        }
        XCTAssertEqual(entries.map(\.quantity), [1])
        XCTAssertEqual(unknownCount, 2)
        let active = data.presented(at: now.addingTimeInterval(86_400))
        XCTAssertEqual(active.resetCreditCount, 2)
        XCTAssertEqual(active.unboundedDetail, L10n.metrics("%@ available", "2"))
        XCTAssertTrue(active.expiriesAt.isEmpty)
        XCTAssertEqual(active.presented(at: now.addingTimeInterval(90_000)).resetCreditCount, 2)
    }

    func testDisplaysReportedCountWhenReplacementHasTheSameExpiry() throws {
        let expiry = now.addingTimeInterval(86_400)
        let previous = try codexResetData(
            #"{"available_count":1,"credits":[{"id":"first","expires_at":1800086400}]}"#
        )
        let refreshed = try codexResetData(
            #"{"available_count":1,"credits":[{"id":"replacement","expires_at":1800086400}]}"#
        )

        XCTAssertEqual(refreshed.resetCreditCount, previous.resetCreditCount)
        XCTAssertEqual(refreshed.expiriesAt, previous.expiriesAt)
        let content = RateLimitResetsDetail.content(
            count: refreshed.resetCreditCount,
            expiries: refreshed.expiriesAt,
            now: now
        )
        guard case .timeline(let entries, let unknownCount) = content else {
            return XCTFail("expected the timeline for the replacement credit")
        }
        XCTAssertEqual(entries.map(\.date), [expiry])
        XCTAssertEqual(entries.map(\.quantity), [1])
        XCTAssertEqual(unknownCount, 0)
    }

    func testRendersGroupedExpiryAndUnknownCreditCount() throws {
        let expiry = Date().addingTimeInterval(4 * 86_400 + 3_600)
        func render(count: Int) throws -> CGImage {
            let detail = RateLimitResetsDetail(count: count, expiries: [expiry, expiry], onHoverChange: { _ in })
            let renderer = ImageRenderer(content: detail.environment(\.colorScheme, .light).background(.white))
            renderer.scale = 2
            return try XCTUnwrap(renderer.cgImage)
        }

        let complete = try render(count: 2)
        let partial = try render(count: 4)
        XCTAssertEqual(partial.width, complete.width)
        XCTAssertGreaterThan(partial.height, complete.height)

        if let path = ProcessInfo.processInfo.environment["EGASU_RESET_DETAIL_TEST_SNAPSHOT"] {
            let bitmap = NSBitmapImageRep(cgImage: partial)
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: path))
        }
    }

    func testExplicitDetailsExposeResetActionsWithoutHoverAndKeepConfirmation() async throws {
        let expiry = Date().addingTimeInterval(86_400)
        var claims = 0
        var claimCompleted = false
        let detail = RateLimitResetsDetail(
            count: 1,
            expiries: [expiry],
            onHoverChange: { _ in },
            onClaimResult: { claimCompleted = true },
            openedExplicitly: true,
            claimBinding: try claimBinding(),
            claim: { date, _ in
                XCTAssertEqual(date, expiry)
                claims += 1
                return .nothingToReset
            }
        )
        let (window, host) = show(detail)
        let use = try XCTUnwrap(buttons(in: host).first, "명시적으로 연 상세는 호버 없이 Use 버튼 제공")
        XCTAssertTrue(use.isAccessibilityEnabled?() == true)
        XCTAssertTrue(use.accessibilityPerformPress?() == true)
        try await waitUntil { self.button(named: L10n.dashboard("Reset"), in: host) != nil }
        XCTAssertEqual(claims, 0, "Use는 확인창만 표시")

        let cancel = try XCTUnwrap(button(named: L10n.dashboard("Cancel"), in: host))
        XCTAssertTrue(cancel.accessibilityPerformPress?() == true)
        try await waitUntil { self.button(named: L10n.dashboard("Reset"), in: host) == nil }
        XCTAssertEqual(claims, 0)

        let reopened = try XCTUnwrap(buttons(in: host).first)
        XCTAssertTrue(reopened.accessibilityPerformPress?() == true)
        try await waitUntil { self.button(named: L10n.dashboard("Reset"), in: host) != nil }
        let reset = try XCTUnwrap(button(named: L10n.dashboard("Reset"), in: host))
        XCTAssertTrue(reset.accessibilityPerformPress?() == true)
        try await waitUntil { claimCompleted }
        host.layoutSubtreeIfNeeded()
        let unavailable = try XCTUnwrap(buttons(in: host).first)
        _ = unavailable.accessibilityPerformPress?()
        await Task.yield()
        host.layoutSubtreeIfNeeded()
        XCTAssertNil(button(named: L10n.dashboard("Reset"), in: host), "Nothing to reset 결과 뒤에는 재사용 차단")
        XCTAssertEqual(claims, 1)
        XCTAssertFalse(window.isKeyWindow, "테스트 창은 사용자 입력 포커스를 가져가지 않음")
    }

    func testRetryConfirmedAtExpiryKeepsTheSubmittedRequestID() async throws {
        let expiry = now.addingTimeInterval(60)
        var current = now
        var requests: [String] = []
        let detail = RateLimitResetsDetail(
            count: 1,
            expiries: [expiry],
            onHoverChange: { _ in },
            openedExplicitly: true,
            now: { current },
            claimBinding: try claimBinding(),
            claim: { date, id in
                XCTAssertEqual(date, expiry)
                requests.append(id)
                return .failed
            }
        )
        let (_, host) = show(detail)

        for attempt in 1...2 {
            try await waitUntil {
                !self.buttons(in: host).isEmpty && self.button(named: L10n.dashboard("Reset"), in: host) == nil
            }
            let use = try XCTUnwrap(buttons(in: host).first)
            XCTAssertTrue(use.accessibilityPerformPress?() == true)
            try await waitUntil { self.button(named: L10n.dashboard("Reset"), in: host) != nil }
            let reset = try XCTUnwrap(button(named: L10n.dashboard("Reset"), in: host))
            if attempt == 2 { current = expiry }
            XCTAssertTrue(reset.accessibilityPerformPress?() == true)
            try await waitUntil { requests.count == attempt }
        }
        XCTAssertEqual(requests.first, requests.last)
    }

    func testHoverDetailsKeepResetActionsHiddenUntilThePointerReachesARow() throws {
        let detail = RateLimitResetsDetail(
            count: 1,
            expiries: [Date().addingTimeInterval(86_400)],
            onHoverChange: { _ in },
            claimBinding: try claimBinding(),
            claim: { _, _ in
                XCTFail("호버 표시만으로 초기화권을 사용할 수 없음")
                return .failed
            }
        )
        let (_, host) = show(detail)
        XCTAssertTrue(buttons(in: host).isEmpty)
    }

    private func claimBinding() throws -> CodexResetClaimBinding {
        let auth = try XCTUnwrap(
            CodexAuthStore.parseAuth(#"{"tokens":{"access_token":"fixture-token","account_id":"test-account"}}"#)
        )
        return try XCTUnwrap(
            CodexResetClaimBinding(authState: CodexAuthState(auth: auth, source: .accountSnapshot(profileID: "test")))
        )
    }

    private func show<Content: View>(_ content: Content) -> (NSWindow, NSHostingView<AnyView>) {
        let host = NSHostingView(rootView: AnyView(content.environment(\.accessibilityEnabled, true)))
        let window = MenuBarPanel(contentRect: NSRect(x: 0, y: 0, width: 250, height: 300))
        window.isReleasedWhenClosed = false
        window.host(host)
        host.layoutSubtreeIfNeeded()
        addTeardownBlock { @MainActor in window.close() }
        return (window, host)
    }

    private func buttons(in element: AnyObject) -> [AnyObject] {
        let children = (element.accessibilityChildren?() ?? []).map { $0 as AnyObject }
        return (element.accessibilityRole?() == .button ? [element] : []) + children.flatMap { buttons(in: $0) }
    }

    private func button(named name: String, in element: AnyObject) -> AnyObject? {
        buttons(in: element).first { $0.accessibilityTitle?() == name || $0.accessibilityLabel?() == name }
    }

    private func waitUntil(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while !condition() {
            guard ContinuousClock.now < deadline else { return XCTFail("Timed out waiting", file: file, line: line) }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func codexResetData(_ body: String) throws -> WidgetData {
        let usage = HTTPResponse(statusCode: 200, headers: [:], body: Data("{}".utf8))
        let credits = HTTPResponse(statusCode: 200, headers: [:], body: Data(body.utf8))
        let mapped = try CodexUsageMapper.mapUsageResponse(usage, resetCredits: credits, now: now)
        let codex = CodexProvider()
        let descriptor = try XCTUnwrap(codex.widgetDescriptors.first { $0.id == "codex.rateLimitResets" })
        let snapshot = ProviderSnapshot.make(provider: codex.provider, plan: nil, lines: mapped.lines, refreshedAt: now)
        return WidgetDataResolver.resolve(descriptor, snapshot: snapshot, codexResetWatch: .init())
    }
}
