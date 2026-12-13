import Foundation
import XCTest

@testable import Egasu

@MainActor
final class ProviderCreditExpiryReminderTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let identity = "user|organization"

    private func date(_ hours: Int) -> Date { start.addingTimeInterval(Double(hours * 3600)) }

    private func claude(
        _ dates: [Date?]?,
        card: String = "claude",
        identity: String? = nil,
        after hours: Int = 0
    ) -> ProviderSnapshot {
        var snapshot = ProviderSnapshot(
            providerID: card,
            displayName: "Claude",
            lines: [],
            refreshedAt: date(hours),
            liveQuotaObservedAt: date(hours),
            liveQuotaAccountKey: UsageTimerObservation.accountKey(family: "claude", identity: identity ?? self.identity)
        )
        snapshot.claudeResetCredits = dates?.map { ClaudeResetCredit(kind: .full, expiresAt: $0) }
        return snapshot
    }

    private func banked(
        _ counts: [Int],
        after hours: Int = 0,
        origin: AntigravityBankedResetOrigin = .languageServer(.cli)
    ) -> ProviderSnapshot {
        var snapshot = ProviderSnapshot(
            providerID: "antigravity",
            displayName: "Antigravity",
            lines: [],
            refreshedAt: date(hours),
            liveQuotaObservedAt: date(hours)
        )
        let resets = counts.enumerated().map { index, count in
            AntigravityBankedReset(
                resetID: "secret-\(index)",
                label: nil,
                expiresAt: date(48 + index),
                claimable: index == 0,
                ineligibleReason: nil,
                remainingCount: count
            )
        }
        snapshot.antigravityBankedResets = .init(resets: resets, origin: origin)
        return snapshot
    }

    private typealias Center = CodexCreditExpiryReminderTests.Center
    private func makeSettings() -> NotificationSettingsStore {
        let suite = "EgasuTests.ProviderCredits.\(UUID())"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        return NotificationSettingsStore(defaults: UserDefaults(suiteName: suite)!)
    }

    private func reminders(
        _ settings: NotificationSettingsStore,
        _ center: Center
    ) -> ProviderCreditExpiryReminders {
        ProviderCreditExpiryReminders(
            settings: settings,
            scheduler: center.scheduler(prefix: ProviderCreditExpiryReminders.prefix),
            now: { center.now },
            isEnabled: { _ in true }
        )
    }

    private func waitForUpdate(_ center: Center, _ change: () -> Void) async {
        let pending = expectation(description: "예약 비교")
        center.nextPendingRead = pending
        change()
        await fulfillment(of: [pending], timeout: 2)
    }

    func testExpiryDatesAndSettingsAreIndependent() async {
        let settings = makeSettings()
        let center = Center(start)
        let reminders = reminders(settings, center)
        let snapshot = claude([date(48), date(48), date(13), date(12), nil, date(-1)])
        await waitForUpdate(center) {
            reminders.receivedSnapshot(snapshot, catalogIdentity: identity, accountName: { "Account" })
            reminders.receivedSnapshot(banked([2, 0]), catalogIdentity: nil)
        }
        XCTAssertTrue(center.requests.isEmpty)
        await waitForUpdate(center) { settings.claudeCreditExpiry = true }
        XCTAssertEqual(center.requests.count, 3)
        XCTAssertEqual(Set(center.requests.values.map(\.date)), [date(1), date(24), date(36)])
        XCTAssertTrue(center.requests.values.allSatisfy { $0.subtitle == "Account" })
        await waitForUpdate(center) { settings.antigravityCreditExpiry = true }
        XCTAssertEqual(center.requests.count, 5)
        XCTAssertFalse(center.requests.keys.contains { $0.contains("secret") || $0.contains(identity) })
        await waitForUpdate(center) { settings.claudeCreditExpiry = false }
        XCTAssertEqual(center.requests.count, 2)
        XCTAssertTrue(center.requests.values.allSatisfy { $0.subtitle == "Antigravity" })
        await waitForUpdate(center) { settings.antigravityCreditExpiry = false }
        XCTAssertTrue(center.requests.isEmpty)
    }

    func testClaudeUsesCurrentAccountNameWhenEnablingReminders() async {
        let settings = makeSettings()
        let center = Center(start)
        let reminders = reminders(settings, center)
        var name = "Initial"
        await waitForUpdate(center) {
            reminders.receivedSnapshot(claude([date(48)]), catalogIdentity: identity, accountName: { name })
        }
        name = "Updated"
        await waitForUpdate(center) { settings.claudeCreditExpiry = true }
        XCTAssertEqual(Set(center.requests.values.map(\.subtitle)), ["Updated"])
    }

    func testClaudeDistinguishesOrganizationsAndRetainsOnlyVerifiedInventory() async {
        let settings = makeSettings()
        settings.claudeCreditExpiry = true
        let center = Center(start)
        let reminders = reminders(settings, center)
        let alias = "claude@alias"
        let other = "user|second"
        let second = claude([date(48)], card: "claude@second", identity: other)
        await waitForUpdate(center) {
            reminders.receivedSnapshot(claude([date(48)]), catalogIdentity: identity, accountName: { "A" })
            reminders.receivedSnapshot(claude([date(48)], card: alias), catalogIdentity: identity, accountName: { "A" })
            reminders.receivedSnapshot(second, catalogIdentity: other, accountName: { "B" })
        }
        XCTAssertEqual(center.requests.count, 4)
        await waitForUpdate(center) {
            reminders.receivedSnapshot(claude(nil, after: 1), catalogIdentity: identity, accountName: { "A" })
            reminders.receivedSnapshot(second, catalogIdentity: identity, accountName: { "Wrong" })
        }
        XCTAssertEqual(center.requests.count, 2)
        XCTAssertTrue(center.requests.values.allSatisfy { $0.subtitle == "A" })
        await waitForUpdate(center) {
            reminders.receivedSnapshot(claude([], after: 2), catalogIdentity: identity, accountName: { "A" })
            reminders.invalidate(["claude"])
            reminders.receivedSnapshot(claude([date(48)], card: alias), catalogIdentity: identity, accountName: { "A" })
        }
        XCTAssertTrue(center.requests.isEmpty)
    }

    func testClaudeLoginReplacementCancelsPriorRemindersEvenWithTheOldCatalog() async {
        let settings = makeSettings()
        settings.claudeCreditExpiry = true
        let center = Center(start)
        let reminders = reminders(settings, center)
        await waitForUpdate(center) {
            reminders.receivedSnapshot(claude([date(48), date(48)]), catalogIdentity: identity, accountName: { "A" })
        }
        XCTAssertEqual(center.requests.count, 2)
        await waitForUpdate(center) {
            reminders.receivedSnapshot(claude(nil, after: 1), catalogIdentity: identity, accountName: { "A" })
        }
        XCTAssertEqual(center.requests.count, 2)
        var changed = claude(nil, after: 2)
        changed.liveQuotaAccountKey = nil
        await waitForUpdate(center) {
            reminders.receivedSnapshot(changed, catalogIdentity: identity, accountName: { "A" })
        }
        XCTAssertTrue(center.requests.isEmpty)
    }

    func testAntigravityPriorLoginCannotCancelOrReplaceCurrentReminders() async {
        let settings = makeSettings()
        settings.antigravityCreditExpiry = true
        let center = Center(start)
        let reminders = reminders(settings, center)
        let base = "https://cloudcode-pa.googleapis.com"
        let old = AntigravityBankedResetOrigin.cloudCode(base: base, loginKey: Data([1]))
        let current = AntigravityBankedResetOrigin.cloudCode(base: base, loginKey: Data([2]))
        await waitForUpdate(center) {
            reminders.receivedSnapshot(banked([1], origin: old), catalogIdentity: nil)
        }
        XCTAssertEqual(center.requests.count, 2)
        let snapshot = banked([1, 1], after: 1, origin: current)
        await waitForUpdate(center) {
            reminders.receivedSnapshot(snapshot, catalogIdentity: nil)
            reminders.invalidateBankedLogin(old)
            reminders.updateAfterClaim(.init(resets: [], origin: old))
        }
        XCTAssertEqual(Set(center.requests.values.map(\.date)), [date(24), date(25), date(36), date(37)])
        await waitForUpdate(center) { reminders.invalidateBankedLogin(current) }
        XCTAssertTrue(center.requests.isEmpty)
    }

    func testCloudAuthenticationFailureOnlyInvalidatesCloudInventory() async {
        let settings = makeSettings()
        settings.antigravityCreditExpiry = true
        let center = Center(start)
        let reminders = reminders(settings, center)
        let routing = RoutingHTTPClient { request in
            if request.url.path.hasSuffix("/RetrieveUserQuotaSummary") {
                let json = """
                    {"groups":[{"buckets":[{"bucketId":"gemini-weekly","remainingFraction":1}]}],
                     "bankedResets":[{"resetId":"r1","claimable":true,"expireTime":"2099-01-01T00:00:00Z"}]}
                    """
                return HTTPResponse(statusCode: 200, headers: [:], body: Data(json.utf8))
            }
            return HTTPResponse(statusCode: 401, headers: [:], body: Data())
        }
        let keychain = FakeKeychain(#"{"access_token":"fixture","refresh_token":"fixture"}"#)
        let provider = AntigravityProvider(
            authStore: AntigravityAuthStore(keychain: keychain, files: FakeFiles()),
            usageClient: AntigravityUsageClient(lsHTTP: routing, http: routing),
            discovery: LanguageServerDiscovery(processRunner: BankedResetLSProcessRunner()),
            usageScan: { _, _ in nil },
            pricing: { .empty }
        )
        let local = await provider.refresh()
        XCTAssertTrue(routing.requests.contains { $0.url.path == AntigravityUsageClient.quotaSummaryPath })
        XCTAssertNotNil(local.authenticationIssue)
        XCTAssertEqual(local.reportedPartialFailure, .authExpired)
        await waitForUpdate(center) { reminders.receivedSnapshot(local, catalogIdentity: nil) }
        XCTAssertEqual(center.requests.count, 2)
        var cloud = banked([1], origin: .cloudCode(base: "https://cloudcode-pa.googleapis.com", loginKey: Data([1])))
        cloud.authenticationIssue = .signInNeeded
        await waitForUpdate(center) { reminders.receivedSnapshot(cloud, catalogIdentity: nil) }
        XCTAssertTrue(center.requests.isEmpty)
    }

    func testClaimDoesNotDiscardOverlappingRefreshFromAnotherLogin() async {
        let settings = makeSettings()
        settings.antigravityCreditExpiry = true
        let center = Center(start)
        let reminders = reminders(settings, center)
        await waitForUpdate(center) { reminders.receivedSnapshot(banked([1]), catalogIdentity: nil) }
        center.now = date(2)
        let origin = AntigravityBankedResetOrigin.cloudCode(
            base: "https://cloudcode-pa.googleapis.com",
            loginKey: Data([1])
        )
        var latest = banked([1, 1], after: 1, origin: origin)
        latest.liveQuotaObservedAt = date(3)
        await waitForUpdate(center) {
            reminders.updateAfterClaim(.init(resets: [], origin: .languageServer(.cli)))
            reminders.receivedSnapshot(latest, catalogIdentity: nil)
        }
        XCTAssertEqual(Set(center.requests.values.map(\.date)), [date(24), date(25), date(36), date(37)])
    }

    func testAntigravityAppliesConfirmedInventoryAndIgnoresRefreshStartedBeforeClaim() async throws {
        let settings = makeSettings()
        settings.antigravityCreditExpiry = true
        let center = Center(start)
        let reminders = reminders(settings, center)
        let snapshot = banked([2, 1])
        let remaining = try XCTUnwrap(banked([1, 1]).antigravityBankedResets)
        let last = AntigravityBankedResetState(resets: Array(remaining.resets.dropFirst()), origin: remaining.origin)
        await waitForUpdate(center) {
            reminders.receivedSnapshot(snapshot, catalogIdentity: nil)
        }
        XCTAssertEqual(center.requests.count, 4)
        center.now = date(1)
        await waitForUpdate(center) { reminders.updateAfterClaim(remaining) }
        XCTAssertEqual(center.requests.count, 4)
        await waitForUpdate(center) {
            reminders.updateAfterClaim(last)
            reminders.receivedSnapshot(snapshot, catalogIdentity: nil)
        }
        XCTAssertEqual(Set(center.requests.values.map(\.date)), [date(25), date(37)])
        await waitForUpdate(center) {
            reminders.receivedSnapshot(banked([], after: 2), catalogIdentity: nil)
        }
        XCTAssertTrue(center.requests.isEmpty)
    }
}
