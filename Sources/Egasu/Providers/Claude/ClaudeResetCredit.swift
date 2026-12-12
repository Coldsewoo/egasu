import Foundation

/// 현재 사용량 응답에서 확인한 미사용 초기화권 한 개.
struct ClaudeResetCredit: Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case full, fable, fiveHour, weekly, other
    }

    let kind: Kind
    let expiresAt: Date?

    private static let maximumGrants = 200
    private static let maximumCredits = 50

    /// 미제공·조회 불가·잘못된 목록을 보유량 0개와 구분해 기존 알림 유지.
    static func parse(_ value: Any?, now: Date) -> [Self]? {
        guard let value, !(value is NSNull) else { return nil }
        guard let inventory = value as? [String: Any], let eligible = boolean(inventory["eligible"]) else {
            return invalidInventory()
        }
        guard eligible else { return nil }
        guard let grants = inventory["grants"] as? [[String: Any]], grants.count <= maximumGrants else {
            return invalidInventory()
        }

        var credits: [Self] = []
        var seen: [String: Grant] = [:]
        for item in grants {
            guard let grant = Grant(item) else { return invalidInventory() }
            if let rawID = item["id"] {
                guard let id = (rawID as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
                else { return invalidInventory() }
                if let previous = seen[id] {
                    guard previous == grant else { return invalidInventory() }
                    continue
                }
                seen[id] = grant
            }
            // usable_now는 지금 사용할 수 있는지 나타내며 보유 여부와 독립.
            guard !grant.paused, grant.left > 0 else { continue }
            if let start = grant.startsAt, start > now { continue }
            if let end = grant.credit.expiresAt, end <= now { continue }
            guard grant.left <= maximumCredits - credits.count else { return invalidInventory() }
            credits.append(contentsOf: repeatElement(grant.credit, count: grant.left))
        }
        return credits
    }

    private static func invalidInventory() -> [Self]? {
        AppLog.warn(LogTag.plugin("claude"), "invalid limit reset inventory; omitting reset credits")
        return nil
    }

    private static func boolean(_ value: Any?) -> Bool? {
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
        return number.boolValue
    }

    private struct Grant: Equatable {
        let credit: ClaudeResetCredit
        let left: Int
        let total: Int?
        let paused: Bool
        let startsAt: Date?

        init?(_ item: [String: Any]) {
            guard let left = UsageLogNumbers.count(item["resets_left"] as? NSNumber),
                let paused = boolean(item["paused"])
            else { return nil }
            self.left = left
            self.paused = paused
            total = UsageLogNumbers.count(item["resets_total"] as? NSNumber)
            if item["resets_total"] != nil, total.map({ left <= $0 }) != true { return nil }

            startsAt = (item["starts_at"] as? String).flatMap(EgasuISO8601.date(from:))
            let end = (item["ends_at"] as? String).flatMap(EgasuISO8601.date(from:))
            if let start = item["starts_at"], !(start is NSNull), startsAt == nil { return nil }
            if let rawEnd = item["ends_at"], !(rawEnd is NSNull), end == nil { return nil }
            if let startsAt, let end, startsAt >= end { return nil }

            let givesBackWeekly = boolean(item["gives_back_weekly"])
            if item["gives_back_weekly"] != nil, givesBackWeekly == nil { return nil }
            let kind: Kind
            if givesBackWeekly == true {
                kind = .fable
            } else {
                kind =
                    switch item["type"] as? String {
                    case "full": .full
                    case "session": .fiveHour
                    case "weekly": .weekly
                    default: .other
                    }
            }
            credit = ClaudeResetCredit(kind: kind, expiresAt: end)
        }
    }
}
