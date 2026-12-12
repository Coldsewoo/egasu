import Foundation

extension AntigravityUsageClient {
    static let claimBankedResetPath = "/v1internal:claimBankedQuotaReset"

    /// HTTPS 우선(LS는 self-signed cert), 다음 HTTP, 마지막 HTTP 전용 extension port.
    static func lsEndpoints(_ discovered: LanguageServerDiscovery.Result) -> [(scheme: String, port: Int)] {
        var endpoints: [(scheme: String, port: Int)] = []
        for port in discovered.ports {
            endpoints.append(("https", port))
            endpoints.append(("http", port))
        }
        if let extensionPort = discovered.extensionPort {
            endpoints.append(("http", extensionPort))
        }
        return endpoints
    }

    /// 초기화권 claim 요청 본문 — 요청 메시지에 없는 `metadata`는 보내지 않음.
    static func bankedResetClaimBody(resetID: String, requestID: String) -> Data {
        (try? JSONSerialization.data(
            withJSONObject: ["resetId": resetID, "requestId": requestID],
            options: [.sortedKeys]
        )) ?? Data("{}".utf8)
    }

    /// LS `ClaimBankedQuotaReset` 호출 — transport 실패 시 nil, 다른 endpoint로 재시도하지 않음.
    func claimBankedResetLS(
        scheme: String,
        port: Int,
        csrf: String,
        resetID: String,
        requestID: String
    ) async -> HTTPResponse? {
        guard let url = URL(string: "\(scheme)://127.0.0.1:\(port)/\(Self.lsService)/ClaimBankedQuotaReset") else {
            return nil
        }
        let request = HTTPRequest(
            method: "POST",
            url: url,
            headers: [
                "Content-Type": "application/json",
                "Connect-Protocol-Version": "1",
                "x-codeium-csrf-token": csrf,
            ],
            body: Self.bankedResetClaimBody(resetID: resetID, requestID: requestID),
            timeout: 15,
            allowsRedirects: false
        )
        return try? await lsHTTP.send(request)
    }

    /// 지정한 Cloud Code 서버 하나에만 요청 — 다른 서버로 넘기지 않음.
    func cloudCode(base: String, path: String, token: String, payload: Data) async -> CloudCodeOutcome {
        guard let url = URL(string: base + path) else { return .unavailable }
        let request = Self.cloudCodeRequest(
            url: url,
            token: token,
            userAgent: Self.clientUserAgent,
            payload: payload,
            allowsRedirects: false
        )
        guard let response = try? await http.send(request) else { return .unavailable }
        if response.statusCode == 401 || response.statusCode == 403 { return .authFailed }
        if (200..<300).contains(response.statusCode) { return .ok(response.body) }
        AppLog.warn(LogTag.plugin("antigravity"), "banked reset request HTTP \(response.statusCode) on \(base)")
        return .unavailable
    }
}
