import SwiftUI
import XCTest

@testable import Egasu

@MainActor
final class AccountStatusRowTests: XCTestCase {
    func testOnlyAuthenticationProblemsOfferSignInOrKeychainApproval() {
        func offersRecovery(
            _ problem: String,
            _ status: AccountStatus,
            approval: Bool = false,
            failed: Bool = false
        ) -> Bool {
            AccountDetailHeader.offersRecovery(
                problem: problem,
                status: status,
                needsKeychainApproval: approval,
                keychainAccessFailed: failed
            )
        }
        XCTAssertTrue(offersRecovery("Expired", .signInNeeded("Expired")))
        XCTAssertTrue(offersRecovery("Expired", .sessionExpired("Expired"), failed: true))
        XCTAssertFalse(offersRecovery("Offline", .refreshFailed("Offline")))
        XCTAssertFalse(offersRecovery("Offline", .signInNeeded("Expired")))
        XCTAssertFalse(offersRecovery("Locked", .checking, approval: true))
        XCTAssertTrue(offersRecovery("Locked", .checking, approval: true, failed: true))
    }

    func testNoDisclosureForAnAlreadyVisibleReasonOrABadgeAlone() {
        for status in [
            AccountStatus.signInNeeded("Expired"), .sessionExpired("Expired"), .refreshFailed("Expired"),
            .signInNeeded(), .checking, .ready,
        ] {
            XCTAssertNil(
                AccountStatusDetail.make(header: "Expired", status: status, localState: nil, actionError: nil)
            )
        }
        XCTAssertNil(AccountStatusDetail.make(header: "Due soon", status: .ready, localState: nil, actionError: nil))
    }

    func testKeychainFailureSurvivesAnExistingSignInProblemAndIsOnlyShownOnce() {
        for status in [AccountStatus.signInNeeded("Expired"), .refreshFailed("Locked")] {
            let detail = AccountStatusDetail.make(
                header: "Expired",
                status: status,
                localState: .readFailed("Locked"),
                actionError: nil
            )
            XCTAssertEqual(detail?.title, L10n.accounts("Keychain Access Failed"))
            XCTAssertEqual(detail?.message, "Locked")
        }
    }

    func testFailedActionsRemainVisibleEvenWhenTheAccountIsReady() {
        let failures: [(AccountStatusDetail, String)] = [
            (.switching("Failed"), "Switch Failed"),
            (.removal("Failed"), "Removal Failed"),
        ]
        for (failure, title) in failures {
            let detail = AccountStatusDetail.make(
                header: "Due soon",
                status: .ready,
                localState: nil,
                actionError: failure
            )
            XCTAssertEqual(detail?.title, L10n.accounts(title))
            XCTAssertEqual(detail?.message, "Failed")
        }
    }

    func testSignInPreservesMultipleCausesAndADistinctLocalError() throws {
        let issues: [AccountReSignInIssue] = [.processExited(family: "codex"), .failed(KeychainError.invalidData)]
        let failure = try XCTUnwrap(AccountStatusDetail.signIn(issues))
        XCTAssertEqual(failure.title, L10n.accounts("Sign-In Failed"))
        XCTAssertEqual(failure.message, issues.map { $0.message() }.joined(separator: "\n"))
        let detail = AccountStatusDetail.make(
            header: issues[0].message(),
            status: .refreshFailed("Route unavailable"),
            localState: .routeUnavailable("Route unavailable"),
            actionError: failure
        )
        XCTAssertEqual(detail?.message, issues[1].message() + "\nRoute unavailable")
        XCTAssertNil(AccountStatusDetail.signIn([]))
        XCTAssertEqual(AccountStatusDetail.signIn([.savedWithCleanupFailure])?.title, L10n.accounts("Cleanup Failed"))
    }

    func testNewStatusRowStartsCollapsedEvenForALongReason() throws {
        let short = try renderedHeight(for: "Failed")
        let long = try renderedHeight(for: String(repeating: "Reason\n", count: 10))
        XCTAssertGreaterThan(short, 0)
        XCTAssertEqual(short, long)
    }

    func testSwitchRecoveryCheckDoesNotOverwriteThePreviousSignInFailure() {
        let issue = AccountReSignInIssue.processExited(family: "claude")
        let detail = AccountStatusDetail.make(
            header: nil,
            status: .ready,
            localState: nil,
            actionError: .signIn([issue]),
            switchRecoveryError: "Recovery failed"
        )
        XCTAssertEqual(detail?.title, L10n.accounts("Sign-In Failed"))
        XCTAssertEqual(detail?.message, issue.message() + "\nRecovery failed")
    }

    private func renderedHeight(for reason: String) throws -> Int {
        let row = AccountStatusRow(status: .ready, detail: .switching(reason))
            .frame(width: PanelMetrics.width - 2 * PanelMetrics.margin)
            .fixedSize(horizontal: false, vertical: true)
        return try XCTUnwrap(ImageRenderer(content: row).cgImage).height
    }
}
