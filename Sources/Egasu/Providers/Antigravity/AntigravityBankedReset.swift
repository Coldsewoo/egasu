import Foundation

/// 할당량 요약의 `bankedResets` 항목 — 사용하면 해당 bucket 한도를 즉시 초기화하는 보관 초기화권.
struct AntigravityBankedReset: Hashable, Sendable {
    enum IneligibleReason: Hashable, Sendable {
        case usageBelowThreshold
        case planManagerOnly
        case other
    }

    let resetID: String
    let label: String?
    let expiresAt: Date?
    let claimable: Bool
    let ineligibleReason: IneligibleReason?
    var remainingCount: Int

    /// 표시 개수 — proto3 JSON은 0·false를 생략하므로 사용 가능 항목은 최소 1개로 계산.
    var availableCount: Int { max(remainingCount, claimable ? 1 : 0) }

    func isExpired(at now: Date) -> Bool {
        expiresAt.map { $0 <= now } ?? false
    }

    func matchesClaimTarget(_ displayed: AntigravityBankedReset) -> Bool {
        resetID == displayed.resetID && expiresAt == displayed.expiresAt
    }
}

/// 요약을 받은 출처 — claim은 같은 출처 하나로만 실행하고 다른 서버로 넘기지 않음.
enum AntigravityBankedResetOrigin: Hashable, Sendable {
    case languageServer(AntigravityLanguageServerSource)
    case cloudCode(base: String, loginKey: Data)

    enum Scope: Hashable, Sendable {
        case languageServer(AntigravityLanguageServerSource)
        case cloudCode(Data)
    }

    /// Cloud Code의 조회 서버가 바뀌어도 같은 로그인에서 받은 초기화권은 함께 관리.
    var scope: Scope {
        switch self {
        case .languageServer(let source): .languageServer(source)
        case .cloudCode(_, let loginKey): .cloudCode(loginKey)
        }
    }
}

/// 실행 중인 language server 종류 — claim 시점에 같은 종류를 다시 탐색.
enum AntigravityLanguageServerSource: Hashable, Sendable {
    case app
    case cli

    var options: LanguageServerDiscovery.Options {
        switch self {
        case .app:
            LanguageServerDiscovery.Options(
                processName: "language_server",
                markers: ["antigravity", "antigravity-ide"],
                csrfFlag: "--csrf_token",
                portFlag: "--extension_server_port",
                csrfRequired: true
            )
        case .cli:
            LanguageServerDiscovery.Options(
                processName: "agy",
                markers: [],
                csrfFlag: "--csrf_token",
                portFlag: nil,
                csrfRequired: false
            )
        }
    }
}

/// 현재 응답의 초기화권과 출처. 디스크 캐시·공유 출력·iCloud에서 제외.
struct AntigravityBankedResetState: Hashable, Sendable {
    let resets: [AntigravityBankedReset]
    let origin: AntigravityBankedResetOrigin

    var availableCount: Int { resets.reduce(0) { $0 + $1.availableCount } }
}

enum AntigravityBankedResetParser {
    static let metricLabel = "Banked Resets"
    static let expandedExpiryLimit = 10_000

    /// 사전 조회에서만 proto3의 생략된 목록을 빈 목록으로 처리하고 불완전한 목록은 거부.
    static func parse(_ body: Data, requireCompleteInventory: Bool = false) -> [AntigravityBankedReset]? {
        guard let root = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] else { return nil }
        let summary = (root["response"] as? [String: Any]) ?? root
        guard let raw = summary["bankedResets"] ?? summary["banked_resets"] else {
            return requireCompleteInventory ? [] : nil
        }
        guard let items = raw as? [[String: Any]] else {
            AppLog.warn(LogTag.plugin("antigravity"), "banked resets field has an unexpected shape")
            return nil
        }
        // 같은 ID의 서로 다른 항목은 사용 요청에서 구분할 수 없어 모두 제외.
        var idCounts: [String: Int] = [:]
        for item in items {
            if let id = string(item, "resetId", "reset_id") { idCounts[id, default: 0] += 1 }
        }
        var resets: [AntigravityBankedReset] = []
        var total = 0
        for item in items {
            guard let reset = entry(item), idCounts[reset.resetID] == 1,
                Double(exactly: reset.availableCount) != nil
            else {
                AppLog.warn(LogTag.plugin("antigravity"), "skipping invalid or ambiguous banked reset")
                if requireCompleteInventory { return nil }
                continue
            }
            guard let sum = UsageLogNumbers.sum(total, reset.availableCount) else {
                AppLog.warn(LogTag.plugin("antigravity"), "banked reset count overflow")
                return nil
            }
            total = sum
            resets.append(reset)
        }
        guard Double(exactly: total) != nil else {
            AppLog.warn(LogTag.plugin("antigravity"), "inexact banked reset total")
            return nil
        }
        return resets
    }

    /// 서버 우선순위상 처음 키가 있는 응답 하나만 사용 — 서버 간 목록 병합 금지.
    static func firstState(bodies: [Data], bases: [String], loginKey: Data) -> AntigravityBankedResetState? {
        for (body, base) in zip(bodies, bases) {
            if let resets = parse(body) {
                return .init(resets: resets, origin: .cloudCode(base: base, loginKey: loginKey))
            }
        }
        return nil
    }

    /// 큰 응답은 만료 시각만 항목별로 한 번씩 표시. 초기화권 수와 사용 대상은 유지.
    static func line(for resets: [AntigravityBankedReset]) -> MetricLine {
        let count = resets.reduce(0) { $0 + $1.availableCount }
        let expiries = resets.flatMap { reset in
            let copies = count > expandedExpiryLimit ? min(1, reset.availableCount) : reset.availableCount
            return reset.expiresAt.map { Array(repeating: $0, count: copies) } ?? []
        }
        return .values(
            label: metricLabel,
            values: [MetricValue(number: Double(count), kind: .count, label: "available")],
            expiriesAt: expiries.sorted()
        )
    }

    private static func entry(_ item: [String: Any]) -> AntigravityBankedReset? {
        guard let resetID = string(item, "resetId", "reset_id"),
            let count = UsageLogNumbers.count(item["remainingCount"] ?? item["remaining_count"], missing: 0)
        else { return nil }
        let expiry = item["expireTime"] ?? item["expire_time"]
        let expiresAt = (expiry as? String).flatMap(EgasuISO8601.date(from:))
        guard expiry == nil || expiresAt != nil else { return nil }
        var claimable = false
        if let raw = item["claimable"] {
            guard let flag = raw as? NSNumber, CFGetTypeID(flag) == CFBooleanGetTypeID() else { return nil }
            claimable = flag.boolValue
        }
        let reason = string(item, "ineligibleReason", "ineligible_reason").flatMap(ineligibleReason)
        return AntigravityBankedReset(
            resetID: resetID,
            label: string(item, "displayLabel", "display_label"),
            expiresAt: expiresAt,
            claimable: claimable,
            ineligibleReason: claimable ? nil : reason,
            remainingCount: count
        )
    }

    /// enum 전체 이름·짧은 이름 모두 허용. 알 수 없는 값은 일반 사유로 표시.
    static func ineligibleReason(_ raw: String) -> AntigravityBankedReset.IneligibleReason? {
        let prefix = "QUOTA_SUMMARY_BANKED_RESET_INELIGIBLE_REASON_"
        let name = raw.hasPrefix(prefix) ? String(raw.dropFirst(prefix.count)) : raw
        switch name {
        case "UNSPECIFIED", "0": return nil
        case "USAGE_BELOW_THRESHOLD", "1": return .usageBelowThreshold
        case "PLAN_MANAGER_ONLY", "2": return .planManagerOnly
        default: return .other
        }
    }

    private static func string(_ item: [String: Any], _ keys: String...) -> String? {
        for key in keys {
            if let value = (item[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
                return value
            }
        }
        return nil
    }
}
