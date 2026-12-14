import Foundation
import Observation

/// 이 Mac에서 확인한 사용자·워크스페이스별로 만료 5분 전 초기화권 한 회 사용.
@MainActor
@Observable
final class CodexAutoReset {
    private static let enabledKey = "openusage.codex.autoReset.accounts"
    private static let attemptsKey = "openusage.codex.autoReset.attempts"
    private static let unconfirmedKey = "openusage.codex.autoReset.unconfirmed"
    static let lead: TimeInterval = 5 * 60

    private struct Account {
        let key: String
        let binding: CodexResetClaimBinding
        let credits: [CodexResetCredit]
    }

    private struct Candidate {
        let card: String
        let account: Account
        let credit: CodexResetCredit
        let client: CodexResetClaimService
    }

    private let defaults: UserDefaults
    private let now: () -> Date
    private let isCardEnabled: (String) -> Bool
    private let signal = RefreshWakeSignal()
    private var enabled: Set<String>
    private var accounts: [String: Account] = [:]
    private var attempts: [String: Date]
    private var active = Set<String>()
    private var unconfirmed: Set<String>
    private var results: [String: ResetClaimOutcome] = [:]

    init(
        defaults: UserDefaults = .standard,
        now: @escaping () -> Date = Date.init,
        isCardEnabled: @escaping (String) -> Bool
    ) {
        self.defaults = defaults
        self.now = now
        self.isCardEnabled = isCardEnabled
        enabled = Set(defaults.stringArray(forKey: Self.enabledKey) ?? [])
        unconfirmed = Set(defaults.stringArray(forKey: Self.unconfirmedKey) ?? [])
        attempts = defaults.dictionary(forKey: Self.attemptsKey) as? [String: Date] ?? [:]
    }

    func accountKey(
        for card: String,
        profile: AccountProfile? = nil,
        signInState: AccountSignInProbe.State? = nil
    ) -> String? {
        guard let account = accounts[card] else { return nil }
        guard let profile else { return account.key }
        // 선택한 프로필과 공유 홈의 로그인은 같은 워크스페이스 안에서도 사용자가 다를 수 있음.
        guard case .ready(let workspace, _, let savedKey) = signInState,
            workspace == profile.identityKey, savedKey == account.key
        else { return nil }
        if case .accountSnapshot(let id) = account.binding.source, id != profile.id { return nil }
        return account.key
    }

    func isEnabled(for key: String) -> Bool { enabled.contains(key) }
    func result(for key: String) -> ResetClaimOutcome? { results[key] }
    func isPaused(for key: String) -> Bool { unconfirmed.contains(key) && !active.contains(key) }

    private func setUnconfirmed(_ value: Bool, for key: String) {
        if value { unconfirmed.insert(key) } else { unconfirmed.remove(key) }
        defaults.set(unconfirmed.sorted(), forKey: Self.unconfirmedKey)
    }

    func setEnabled(_ value: Bool, for key: String) {
        if value {
            if enabled.insert(key).inserted, isPaused(for: key) {
                setUnconfirmed(false, for: key)
                results[key] = nil
            }
        } else {
            enabled.remove(key)
        }
        defaults.set(enabled.sorted(), forKey: Self.enabledKey)
        signal.wake()
    }

    func receive(_ snapshot: ProviderSnapshot) {
        let card = snapshot.providerID
        guard ProviderAccountID.family(of: card) == "codex" else { return }
        guard let binding = snapshot.codexResetClaimBinding, let key = binding.verifiedAccountKey,
            let workspace = binding.automaticWorkspaceID, snapshot.codexSwitchIdentity == workspace,
            snapshot.liveQuotaAccountKey == key, snapshot.liveQuotaObservedAt != nil,
            snapshot.authenticationIssue == nil
        else {
            invalidate([card])
            return
        }
        accounts[card] = Account(key: key, binding: binding, credits: snapshot.codexResetCredits)
        signal.wake()
    }

    func invalidate(_ cards: Set<String>?) {
        if let cards {
            for card in cards { accounts[card] = nil }
        } else {
            accounts = accounts.filter { isCardEnabled($0.key) }
        }
        signal.wake()
    }

    /// 같은 초의 여러 권과 동일 계정의 여러 카드에 한 번만 요청. 원본 ID는 저장하지 않음.
    private func bucket(_ key: String, _ expiry: Date) -> String {
        "\(key).\(floor(expiry.timeIntervalSince1970))"
    }

    func isClaiming(_ binding: CodexResetClaimBinding) -> Bool {
        guard let key = binding.verifiedAccountKey else { return false }
        return active.contains(key)
    }

    /// 응답 유실·앱 재시작 때 다른 권을 고르지 않도록 수동 사용도 전송 직전에 기록.
    func willSubmit(_ binding: CodexResetClaimBinding, expiry: Date) {
        let date = now()
        guard let key = binding.verifiedAccountKey, expiry > date,
            expiry.timeIntervalSince(date) <= Self.lead
        else { return }
        attempts = attempts.filter { $0.value > date }
        attempts[bucket(key, expiry)] = expiry
        defaults.set(attempts, forKey: Self.attemptsKey)
    }

    private func next(
        at date: Date,
        service: (String, CodexResetClaimBinding) -> CodexResetClaimService?
    ) -> Candidate? {
        var next: Candidate?
        for card in accounts.keys.sorted() {
            guard let account = accounts[card], enabled.contains(account.key), isCardEnabled(card),
                !active.contains(account.key), !unconfirmed.contains(account.key),
                let client = service(card, account.binding)
            else { continue }
            for credit in account.credits where credit.expiry > date {
                guard attempts[bucket(account.key, credit.expiry)] == nil else { continue }
                if let current = next,
                    (current.credit.expiry, current.credit.id) <= (credit.expiry, credit.id)
                {
                    continue
                }
                next = Candidate(card: card, account: account, credit: credit, client: client)
            }
        }
        return next
    }

    private func isCurrent(_ candidate: Candidate, submitted: Bool) -> Bool {
        let remaining = candidate.credit.expiry.timeIntervalSince(now())
        guard remaining > 0, remaining <= Self.lead, candidate.client.isCurrent(), isCardEnabled(candidate.card),
            let account = accounts[candidate.card], enabled.contains(account.key),
            account.binding == candidate.account.binding, account.credits.contains(candidate.credit),
            submitted || attempts[bucket(account.key, candidate.credit.expiry)] == nil
        else { return false }
        return true
    }

    func run(router: CodexResetClaimRouter) async {
        await withDiscardingTaskGroup { group in
            while !Task.isCancelled {
                let delay = await check(
                    service: router.automaticService(for:binding:),
                    launch: { operation in
                        group.addTask { await operation() }
                    }
                )
                if delay == 0 { continue }
                await signal.waitForWake(timeout: delay)
            }
        }
    }

    /// 계정별 재시도 대기와 후속 조회를 분리. 실제 요청은 공용 작업 큐에서 순서대로 처리.
    func check(
        service: (String, CodexResetClaimBinding) -> CodexResetClaimService?,
        wait: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        launch: (@escaping @MainActor @Sendable () async -> Void) async -> Void = { await $0() }
    ) async -> TimeInterval? {
        let date = now()
        guard let candidate = next(at: date, service: service) else { return nil }
        let delay = candidate.credit.expiry.timeIntervalSince(date) - Self.lead
        if delay > 0 { return delay }
        active.insert(candidate.account.key)
        await launch { await self.perform(candidate, wait: wait) }
        return 0
    }

    private func perform(_ candidate: Candidate, wait: @MainActor (Duration) async throws -> Void) async {
        let credit = candidate.credit
        let account = candidate.account
        let id = bucket(account.key, credit.expiry)
        defer {
            active.remove(account.key)
            signal.wake()
        }
        let requestID = UUID().uuidString
        var submitted = false
        var transient = false
        let request = CodexResetClaimService.AutomaticRequest(
            credit: credit,
            isCurrent: { self.isCurrent(candidate, submitted: submitted) },
            willSubmit: {
                submitted = true
                // 전송 도중 앱이 종료돼도 이 계정의 다른 권을 자동으로 사용하지 않음.
                self.setUnconfirmed(true, for: account.key)
                self.willSubmit(account.binding, expiry: credit.expiry)
            },
            transientFailure: { transient = true }
        )
        func claim() async -> ResetClaimOutcome {
            await candidate.client.claim(
                creditExpiringAt: credit.expiry,
                redeemRequestID: requestID,
                binding: account.binding,
                automatic: request
            )
        }
        var outcome = await claim()
        // 응답을 잃어도 최초 요청과 같은 권·요청 ID만 한 번 더 전송.
        if transient, request.isCurrent(), credit.expiry.timeIntervalSince(now()) > 15 {
            do { try await wait(.seconds(15)) } catch { return }
            if request.isCurrent(), !Task.isCancelled {
                let replay = submitted
                outcome = await claim()
                // 응답 유실 뒤 목록에서 사라진 권은 최초 사용의 성공 여부를 알 수 없음.
                if replay, outcome != .success { outcome = .failed }
            }
        }
        if submitted, outcome != .failed { setUnconfirmed(false, for: account.key) }
        if submitted || outcome == .noCredit || request.isCurrent() {
            attempts[id] = credit.expiry
            results[account.key] = outcome
        }
    }
}
