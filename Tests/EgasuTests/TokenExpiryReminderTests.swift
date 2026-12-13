import SwiftUI
import XCTest

@testable import Egasu

@MainActor
final class TokenExpiryReminderTests: XCTestCase {
    private let expiry = Date(timeIntervalSince1970: 1_800_000_000)

    private func snapshot(_ id: String = "codex") -> ProviderSnapshot {
        let observed = expiry.addingTimeInterval(-49 * 3600)
        var snapshot = ProviderSnapshot(
            providerID: id,
            displayName: "Codex",
            lines: [],
            refreshedAt: observed,
            liveQuotaObservedAt: observed
        )
        snapshot.credentialExpiry = expiry
        return snapshot
    }

    private func defaults() -> UserDefaults {
        let name = "TokenExpiryReminderTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        return UserDefaults(suiteName: name)!
    }

    func testDismissalSurvivesRelaunchAndOnlyAppliesToCurrentWindow() throws {
        let defaults = defaults()
        let reminders = TokenExpiryReminders(defaults: defaults)
        let snapshot = snapshot()
        let early = expiry.addingTimeInterval(-48 * 3600)
        let late = expiry.addingTimeInterval(-12 * 3600)
        XCTAssertNil(reminders.notice(for: snapshot, profileID: "a", now: early.addingTimeInterval(-1)))
        let first = try XCTUnwrap(reminders.notice(for: snapshot, profileID: "a", now: early))
        XCTAssertTrue(first.label.contains("48"))
        reminders.dismiss(first, now: early)

        let relaunched = TokenExpiryReminders(defaults: defaults)
        XCTAssertNil(relaunched.notice(for: snapshot, profileID: "a", now: late.addingTimeInterval(-1)))
        let second = try XCTUnwrap(relaunched.notice(for: snapshot, profileID: "a", now: late))
        XCTAssertTrue(second.label.contains("12"))
        relaunched.dismiss(second, now: late)
        XCTAssertNil(relaunched.notice(for: snapshot, profileID: "a", now: expiry.addingTimeInterval(-1)))
        XCTAssertNotNil(relaunched.notice(for: snapshot, profileID: "b", now: late))
        XCTAssertNil(relaunched.notice(for: snapshot, profileID: "b", now: expiry))
    }

    func testDismissalFollowsProfileBetweenCardsAndResetsOnNewExpiry() throws {
        let reminders = TokenExpiryReminders(defaults: defaults())
        let now = expiry.addingTimeInterval(-6 * 3600)
        let notice = try XCTUnwrap(reminders.notice(for: snapshot(), profileID: "a", now: now))
        reminders.dismiss(notice, now: now)
        var saved = snapshot(AccountUsageCardPlanner.cardID(family: "codex", profileID: "a"))
        XCTAssertNil(reminders.notice(for: saved, profileID: "a", now: now))
        saved.credentialExpiry = expiry.addingTimeInterval(3600)
        XCTAssertNotNil(reminders.notice(for: saved, profileID: "a", now: now))
    }

    func testExternalSignInProvidesInstructionsAndDoesNotChangeAccountHealth() throws {
        let reminders = TokenExpiryReminders(defaults: defaults())
        let now = expiry.addingTimeInterval(-60)
        let snapshot = snapshot()
        let notice = try XCTUnwrap(reminders.notice(for: snapshot, profileID: nil, now: now))
        XCTAssertTrue(notice.message.contains("CLI"))
        XCTAssertFalse(try XCTUnwrap(reminders.notice(for: snapshot, profileID: "a", now: now)).message.contains("CLI"))
        XCTAssertNil(snapshot.warning)
        XCTAssertNil(snapshot.authenticationIssue)
        XCTAssertNil(snapshot.refreshFailure)
        reminders.dismiss(notice, now: now)
        XCTAssertNil(reminders.notice(for: snapshot, profileID: nil, now: now))
    }

    func testExternalExpiryMessageNamesTheCLIForEachProvider() throws {
        let reminders = TokenExpiryReminders(defaults: defaults())
        let now = expiry.addingTimeInterval(-3600)
        for name in ["Grok", "Kimi"] {
            var account = snapshot(name.lowercased())
            account.displayName = name
            let notice = try XCTUnwrap(reminders.notice(for: account, profileID: nil, now: now))
            XCTAssertTrue(notice.message.contains(L10n.dashboard("Sign in again using the %@ CLI.", name)))
        }
    }

    func testNoReminderFromCacheFailedAuthenticationOrUnverifiedQuota() throws {
        let reminders = TokenExpiryReminders(defaults: defaults())
        let now = expiry.addingTimeInterval(-3600)
        var snapshot = snapshot()
        let data = try JSONEncoder().encode(snapshot)
        let cached = try JSONDecoder().decode(ProviderSnapshot.self, from: data)
        XCTAssertNil(cached.credentialExpiry)
        XCTAssertNil(reminders.notice(for: cached, profileID: nil, now: now))
        snapshot.authenticationIssue = .sessionExpired
        XCTAssertNil(reminders.notice(for: snapshot, profileID: nil, now: now))
        snapshot.authenticationIssue = nil
        snapshot.liveQuotaObservedAt = nil
        XCTAssertNil(reminders.notice(for: snapshot, profileID: nil, now: now))
    }

    func testPriorityPutsReminderInExistingSectionWithoutChangingFailureList() throws {
        let now = expiry.addingTimeInterval(-48 * 3600)
        let reminders = TokenExpiryReminders(defaults: defaults())
        let notice = try XCTUnwrap(reminders.notice(for: snapshot(), profileID: "a", now: now))
        let expired = DashboardAccount(
            provider: CodexProvider.makeProvider(id: "codex@profile-b"),
            providerName: "Codex",
            name: "b",
            lines: []
        )
        let upcoming = DashboardAccount(
            provider: CodexProvider.makeProvider(id: "codex"),
            providerName: "Codex",
            name: "a",
            lines: []
        )
        let board = PriorityBoard.make(accounts: [expired, upcoming], now: now) { account in
            account.id == expired.id ? .unavailable("Expired") : .current
        }
        var list = PriorityBoardList(board: board, now: now, onFixAccount: { _ in })
        func height() throws -> Int {
            let view = list.frame(width: PanelMetrics.width - 2 * PanelMetrics.margin)
                .fixedSize(horizontal: false, vertical: true)
            return try XCTUnwrap(ImageRenderer(content: view).cgImage).height
        }
        let original = try height()
        list.expiring = [(upcoming, notice)]
        list.onDismissExpiry = { _ in }
        XCTAssertEqual(try height(), original + 28)
        XCTAssertEqual(list.board.notices.map(\.id), [expired.id])
    }
}
