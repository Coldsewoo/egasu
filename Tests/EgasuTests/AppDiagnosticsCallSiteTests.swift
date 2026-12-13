import Foundation
import XCTest

@testable import Egasu

@MainActor
final class AppDiagnosticsCallSiteTests: XCTestCase {
    func testAPIKeyFileErrorsKeepProviderMessagesAndRecordOneDiagnosticPerAttempt() throws {
        let capture = try Capture()
        defer { capture.cleanUp() }
        let files = UnwritableKeyFiles()
        let openRouter = OpenRouterAuthStore(files: files, environment: FakeEnvironment())
        let zai = ZAIAuthStore(files: files, environment: FakeEnvironment())

        XCTAssertThrowsError(try openRouter.saveAPIKey("PRIVATE_API_KEY")) {
            XCTAssertEqual($0 as? OpenRouterAuthError, .saveFailed)
        }
        XCTAssertThrowsError(try zai.deleteAPIKey()) {
            XCTAssertEqual($0 as? ZAIAuthError, .deleteFailed)
        }

        XCTAssertEqual(
            capture.events,
            [
                DiagnosticEvent(.credentialSave, result: .failure, category: .permission, providerID: "openrouter"),
                DiagnosticEvent(.credentialRemove, result: .failure, category: .permission, providerID: "zai"),
            ]
        )
        let lines = try capture.lines()
        XCTAssertEqual(lines.count, 2)
        XCTAssertTrue(lines.contains { $0.contains("API key config write") })
        XCTAssertTrue(lines.contains { $0.contains("API key config removal") })
        XCTAssertFalse(lines.joined().contains("PRIVATE"))
        XCTAssertFalse(lines.joined().contains(".json"))
    }

    func testAPIKeyFileSuccessIncludesBothProvidersWithoutRecordingReads() throws {
        let capture = try Capture()
        defer { capture.cleanUp() }
        let files = FakeFiles([OpenRouterAuthStore.configPaths[0]: "PRIVATE_API_KEY"])
        let zai = ZAIAuthStore(files: files, environment: FakeEnvironment())
        let openRouter = OpenRouterAuthStore(files: files, environment: FakeEnvironment())

        try zai.saveAPIKey("PRIVATE_API_KEY")
        _ = zai.keyStatus()
        _ = zai.loadAPIKey()
        try openRouter.deleteAPIKey()

        XCTAssertEqual(
            capture.events,
            [
                DiagnosticEvent(.credentialSave, result: .success, providerID: "zai"),
                DiagnosticEvent(.credentialRemove, result: .success, providerID: "openrouter"),
            ]
        )
        XCTAssertTrue(try capture.lines().isEmpty)
    }

    func testUnreadableAPIKeyPreflightPreservesAllPathsBeforeRetry() throws {
        guard geteuid() != 0 else { throw XCTSkip("root can traverse mode-000 directories") }
        let capture = try Capture()
        defer { capture.cleanUp() }
        let files = LocalTextFileAccessor()
        let primary = capture.directory.appendingPathComponent("first-key")
        let restricted = capture.directory.appendingPathComponent("PRIVATE_DIRECTORY")
        let secondary = restricted.appendingPathComponent("second-key")
        try files.writeText(primary.path, "fixture")
        try files.writeText(secondary.path, "fixture")
        let store = UserAPIKeyStore(
            providerID: "zai",
            configPaths: [primary.path, secondary.path],
            environmentNames: [],
            files: files,
            environment: FakeEnvironment(),
            makeError: { ZAIAuthError($0) }
        )
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: restricted.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: restricted.path) }

        XCTAssertFalse(files.exists(secondary.path))
        XCTAssertThrowsError(try store.deleteKey()) { XCTAssertEqual($0 as? ZAIAuthError, .deleteFailed) }
        XCTAssertTrue(files.exists(primary.path))
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: restricted.path)
        XCTAssertTrue(files.exists(secondary.path))
        try store.deleteKey()

        XCTAssertFalse(files.exists(primary.path))
        XCTAssertFalse(files.exists(secondary.path))
        XCTAssertEqual(
            capture.events,
            [
                DiagnosticEvent(.credentialRemove, result: .failure, category: .permission, providerID: "zai"),
                DiagnosticEvent(.credentialRemove, result: .success, providerID: "zai"),
            ]
        )
        let lines = try capture.lines()
        XCTAssertEqual(lines.count, 1)
        XCTAssertFalse(lines.joined().contains("PRIVATE_DIRECTORY"))
    }

    func testUnreadableAPIKeyIsDistinctFromMissingAndPreservesFallbacks() async throws {
        let openRouter = OpenRouterAuthStore(files: UnwritableKeyFiles(), environment: FakeEnvironment())
        let zai = ZAIAuthStore(files: UnwritableKeyFiles(), environment: FakeEnvironment())
        let providers: [any ProviderRuntime] = [OpenRouterProvider(authStore: openRouter), ZAIProvider(authStore: zai)]
        for provider in providers {
            let hasCredentials = await provider.hasLocalCredentials()
            XCTAssertFalse(hasCredentials)
            let snapshot = await provider.refresh()
            XCTAssertEqual(snapshot.errorCategory, .credentialAccess)
            XCTAssertNil(snapshot.authenticationIssue)
            XCTAssertEqual(
                snapshot.errorPresentation?.key,
                "Couldn't read the saved API key. Check the configuration file permissions."
            )
        }

        let fallbackFile = UnwritableKeyFiles(readablePath: OpenRouterAuthStore.configPaths[1])
        let fallback = OpenRouterAuthStore(
            files: fallbackFile,
            environment: FakeEnvironment(["OPENROUTER_API_KEY": "env"])
        )
        XCTAssertEqual(try fallback.requireAPIKey().apiKey, "PRIVATE_API_KEY")
        let env = ZAIAuthStore(files: UnwritableKeyFiles(), environment: FakeEnvironment(["ZAI_API_KEY": "env"]))
        XCTAssertEqual(try env.requireAPIKey().apiKey, "env")
        XCTAssertThrowsError(try ZAIAuthStore(files: FakeFiles(), environment: FakeEnvironment()).requireAPIKey()) {
            XCTAssertEqual($0 as? ZAIAuthError, .missingKey)
        }
    }

    private struct UnwritableKeyFiles: TextFileAccessing {
        var readablePath: String?
        func exists(_ path: String) -> Bool { true }
        func readText(_ path: String) throws -> String {
            guard path == readablePath else { throw CocoaError(.fileReadNoPermission) }
            return "PRIVATE_API_KEY"
        }

        func writeText(_ path: String, _ text: String) throws {
            throw POSIXError(.EACCES, userInfo: [NSLocalizedDescriptionKey: text])
        }

        func remove(_ path: String) throws {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: "PRIVATE_FILE_PATH"])
        }
    }

    func testTerminalHelperFailureWritesOneLocalErrorAndOneDiagnostic() async throws {
        let capture = try Capture()
        defer { capture.cleanUp() }
        let source = capture.directory.appendingPathComponent("helper")
        try Data().write(to: source)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: source.path)
        let installer = CommandLineToolInstaller(
            sourcePath: source.path,
            destinationPath: capture.directory.appendingPathComponent("bin/helper").path,
            performPrivileged: { _, _, _ in .failure("PRIVATE_AUTHORIZATION_MESSAGE", code: -60005) }
        )

        await installer.install()

        let lines = try capture.lines()
        XCTAssertEqual(lines.count, 1, lines.joined(separator: "\n"))
        XCTAssertTrue(lines.allSatisfy { $0.contains("[ERROR]") })
        XCTAssertTrue(lines.contains { $0.contains("error_code=-60005") })
        XCTAssertFalse(lines.joined().contains("PRIVATE_AUTHORIZATION_MESSAGE"))
        XCTAssertEqual(capture.events, [DiagnosticEvent(.cliInstall, result: .failure, category: .permission)])
        XCTAssertEqual(installer.status, .notInstalled)
        XCTAssertEqual(installer.errorMessage, "Couldn't install the terminal helper: PRIVATE_AUTHORIZATION_MESSAGE")
    }

    func testVotePayloadFailuresKeepDistinctLocalCodesWithoutRemotePayload() async throws {
        let capture = try Capture()
        defer { capture.cleanUp() }
        let bodies = [
            #"{"episode_id":"PRIVATE_EPISODE","yes":1,"no":1}"#,
            #"{"episode_id":"123","yes":-1,"no":0}"#,
            #"{"private":"PRIVATE_JSON_VALUE"}"#,
        ]
        for body in bodies {
            let response = HTTPResponse(statusCode: 200, headers: [:], body: Data(body.utf8))
            let result = await CodexResetWatchVotes.load(
                http: ResponseClient(response: response),
                endpoint: URL(string: "https://example.invalid/votes")!,
                episodeID: "123"
            )
            XCTAssertNil(result.percent)
            XCTAssertNotNil(result.retryNotBefore)
        }

        let lines = try capture.lines()
        XCTAssertEqual(lines.count, 3)
        XCTAssertTrue(lines.allSatisfy { $0.contains("[ERROR]") })
        let causes = lines.compactMap { line -> String? in
            guard let domain = line.range(of: "error_domain=") else { return nil }
            return String(line[domain.lowerBound...])
        }
        XCTAssertEqual(Set(causes).count, 3, lines.joined(separator: "\n"))
        XCTAssertTrue(causes.allSatisfy { $0.contains("error_code=") })
        XCTAssertFalse(lines.joined().contains("PRIVATE_EPISODE"))
        XCTAssertFalse(lines.joined().contains("PRIVATE_JSON_VALUE"))
        let expected = DiagnosticEvent(.resetVoteFetch, result: .failure, category: .decoding, providerID: "codex")
        let events = capture.events
        XCTAssertEqual(events, Array(repeating: expected, count: 3))
        let encoded = String(decoding: try JSONEncoder().encode(events), as: UTF8.self)
        XCTAssertFalse(encoded.contains("error_domain"))
        XCTAssertFalse(encoded.contains("PRIVATE_"))
    }

    func testEmptyVotesRemainUnavailableWithoutAnErrorLog() async throws {
        let capture = try Capture()
        defer { capture.cleanUp() }
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let response = HTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data(
                #"{"episode_id":"123","yes":0,"no":0}"#.utf8
            )
        )

        let result = await CodexResetWatchVotes.load(
            http: ResponseClient(response: response),
            endpoint: URL(string: "https://example.invalid/votes")!,
            episodeID: "123",
            now: { now }
        )

        XCTAssertNil(result.percent)
        XCTAssertEqual(result.retryNotBefore, now.addingTimeInterval(60))
        let lines = try capture.lines()
        XCTAssertEqual(lines.count, 1)
        XCTAssertTrue(lines.allSatisfy { $0.contains("[INFO]") })
        XCTAssertEqual(
            capture.events,
            [
                DiagnosticEvent(.resetVoteFetch, result: .failure, category: .notAvailable, providerID: "codex")
            ]
        )
    }

    func testUsageReadFailureWritesOneWarningPerNewFailureWithoutPathDisclosure() async throws {
        let capture = try Capture()
        defer { capture.cleanUp() }
        let reporter = UsageLogReadFailureReporter(logTag: "plugin:codex")
        let privatePath = "/Users/private/account/session.jsonl"
        _ = await reporter.update(checkedPaths: [privatePath], failingPaths: [privatePath])
        _ = await reporter.update(checkedPaths: [privatePath], failingPaths: [privatePath])
        _ = await reporter.update(checkedPaths: [privatePath], failingPaths: [])
        _ = await reporter.update(checkedPaths: [privatePath], failingPaths: [privatePath])

        let lines = try capture.lines()
        XCTAssertEqual(lines.count, 2, lines.joined(separator: "\n"))
        XCTAssertTrue(lines.allSatisfy { $0.contains("[WARN]") })
        XCTAssertTrue(lines.allSatisfy { $0.contains("Could not read 1 local usage log file") })
        XCTAssertFalse(lines.joined().contains("session.jsonl"))
        XCTAssertEqual(
            capture.events,
            [
                DiagnosticEvent(.historyScan, result: .degraded, category: .storage, providerID: "codex"),
                DiagnosticEvent(.historyScan, result: .success, providerID: "codex"),
                DiagnosticEvent(.historyScan, result: .degraded, category: .storage, providerID: "codex"),
            ]
        )
    }

    func testPiUsageReadFailureKeepsLocalScannerSourceWithoutAddingRemoteProvider() async throws {
        let capture = try Capture()
        defer { capture.cleanUp() }
        let reporter = UsageLogReadFailureReporter(logTag: "plugin:pi")
        let privatePath = "/Users/private/account/pi-session.jsonl"
        _ = await reporter.update(checkedPaths: [privatePath], failingPaths: [privatePath])

        let lines = try capture.lines()
        XCTAssertEqual(lines.count, 1, lines.joined(separator: "\n"))
        XCTAssertTrue(lines.allSatisfy { $0.contains("[WARN]") && $0.contains("source=plugin:pi") })
        XCTAssertFalse(lines.joined().contains("pi-session.jsonl"))
        XCTAssertFalse(lines.joined().contains("/Users/private/account"))
        let events = capture.events
        XCTAssertEqual(events, [DiagnosticEvent(.historyScan, result: .degraded, category: .storage)])
        XCTAssertNil(events.first?.provider)
        let encoded = String(decoding: try JSONEncoder().encode(events), as: UTF8.self)
        XCTAssertFalse(encoded.contains("plugin:pi"))
        XCTAssertFalse(encoded.contains("source="))
    }

    func testHistoryDiagnosticsCountEachAffectedRowOncePerSourceAndCategory() throws {
        let capture = try Capture()
        defer { capture.cleanUp() }
        func record(_ source: String, _ issues: Set<UsageRecord.Issue>) -> UsageRecord {
            UsageRecord(sourceID: source, formatID: "log", kind: "message", issues: issues)
        }
        UsageRecordDiagnostics.report([
            record("pi", [.invalidNumbers, .invalidMetadata, .unresolvedMirror]),
            record("pi", [.invalidNumbers]),
            record("hermes", [.invalidMetadata, .unsupportedPricing]),
            record("pi", []),
            record("codex", []),
        ])

        let lines = try capture.lines()
        XCTAssertEqual(lines.count, 3)
        for context in ["pi; invalid_numeric_rows=2", "pi; incomplete_records=1", "hermes; incomplete_records=1"] {
            XCTAssertTrue(lines.contains { $0.contains("source=" + context) }, context)
        }
    }

    func testPiInvalidNumbersReportOnePrivateSummaryAndCacheAggregationDoesNotRepeatIt() throws {
        let capture = try Capture()
        defer { capture.cleanUp() }
        let bad =
            #"{"type":"message","id":"PRIVATE_ID","timestamp":"2026-09-12T10:00:00Z","message":{"role":"assistant","provider":"anthropic","model":"PRIVATE_MODEL","usage":{"input":-123456789,"totalTokens":150}}}"#
        let entries = try UsageRecordFixture.piRecords(Data((bad + "\n" + bad).utf8))
        UsageRecordDiagnostics.report(entries)
        for _ in 0..<2 {
            let scan = UsageRecordFixture.history(
                records: entries,
                providerID: "claude",
                since: .distantPast,
                pricing: .empty
            )
            XCTAssertEqual(scan.rejectedNumericRows, 2)
        }

        let lines = try capture.lines()
        XCTAssertEqual(lines.count, 1)
        XCTAssertTrue(lines.first?.contains("source=pi; invalid_numeric_rows=2") == true)
        XCTAssertFalse(lines.joined().contains("PRIVATE_"))
        XCTAssertFalse(lines.joined().contains("123456789"))
        XCTAssertEqual(capture.events, [DiagnosticEvent(.historyScan, result: .degraded, category: .decoding)])
        let encoded = String(decoding: try JSONEncoder().encode(capture.events), as: UTF8.self)
        XCTAssertFalse(encoded.contains("pi"))
        XCTAssertFalse(encoded.contains("invalid_numeric_rows"))
        XCTAssertFalse(encoded.contains("PRIVATE_"))
    }

    func testNativeInvalidNumbersLogOnceBeforeRepeatedAggregation() throws {
        let capture = try Capture()
        defer { capture.cleanUp() }
        let claude = ClaudeLogUsageScanner.parseFile(
            Data(
                #"{"timestamp":"2026-09-12T10:00:00Z","message":{"model":"PRIVATE_MODEL","usage":{"input_tokens":-123456789,"output_tokens":0}}}"#
                    .utf8
            )
        )
        let codex = CodexLogUsageScanner.parseFile(
            Data(
                #"{"timestamp":"2026-09-12T10:00:00Z","type":"event_msg","payload":{"type":"token_count","info":{"last_token_usage":{"input_tokens":-123456789}}}}"#
                    .utf8
            )
        )
        for _ in 0..<2 {
            let scans = [
                ClaudeLogUsageScanner.aggregate(entries: claude, since: .distantPast, pricing: .empty),
                CodexLogUsageScanner.aggregate(events: codex, since: .distantPast, pricing: .empty),
            ]
            XCTAssertEqual(DailyUsageAccumulator.merged(scans)?.rejectedNumericRows, 2)
        }
        let lines = try capture.lines()
        XCTAssertEqual(lines.count, 2)
        for source in ["claude", "codex"] {
            XCTAssertTrue(lines.contains { $0.contains("source=\(source); invalid_numeric_rows=1") })
        }
        XCTAssertFalse(lines.joined().contains("PRIVATE_"))
        XCTAssertFalse(lines.joined().contains("123456789"))
        XCTAssertEqual(capture.events.count, 2)
    }

    func testRestoredNumericMarkersReportOnceWithoutReparsingOrRepeatedAggregation() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let claudeHome = directory.appendingPathComponent("claude")
        let codexHome = directory.appendingPathComponent("codex")
        let piHome = directory.appendingPathComponent("pi").resolvingSymlinksInPath()
        let now = try XCTUnwrap(EgasuISO8601.date(from: "2026-09-14T00:00:00Z"))
        let claudeCache = try await seedNumericCache(
            data: Data(
                #"{"timestamp":"2026-09-12T10:00:00Z","message":{"model":"PRIVATE_MODEL","usage":{"input_tokens":-1,"output_tokens":0}}}"#
                    .utf8
            ),
            path: claudeHome.appendingPathComponent("projects/session.jsonl"),
            namespace: "claude",
            schema: ClaudeLogUsageScanner.cacheSchemaVersion,
            identity: "claude-home",
            parse: ClaudeLogUsageScanner.parseFile
        )
        let codexCache = try await seedNumericCache(
            data: Data(
                #"{"timestamp":"2026-09-12T10:00:00Z","type":"event_msg","payload":{"type":"token_count","info":{"last_token_usage":{"input_tokens":-1}}}}"#
                    .utf8
            ),
            path: codexHome.appendingPathComponent("sessions/session.jsonl"),
            namespace: "codex",
            schema: CodexLogUsageScanner.cacheSchemaVersion,
            identity: "codex-home",
            parse: CodexLogUsageScanner.parseFile
        )
        let piCache = try await seedNumericCache(
            data: Data(
                #"{"type":"message","timestamp":"2026-09-12T10:00:00Z","message":{"role":"assistant","provider":"anthropic","model":"PRIVATE_MODEL","usage":{"input":-1}}}"#
                    .utf8
            ),
            path: piHome.appendingPathComponent("session.jsonl"),
            namespace: "pi",
            schema: PiUsageScanner.cacheSchemaVersion,
            identity: piHome.path,
            parse: UsageRecordFixture.piRecords
        )
        let capture = try Capture()
        defer { capture.cleanUp() }
        let claudeIncremental = IncrementalJSONLScanner<ClaudeLogUsageScanner.Entry>(persistence: claudeCache)
        let codexIncremental = IncrementalJSONLScanner<CodexLogUsageScanner.Event>(persistence: codexCache)
        let piIncremental = IncrementalJSONLScanner<UsageRecord>(persistence: piCache)
        let claude = ClaudeLogUsageScanner(
            incrementalScanner: claudeIncremental,
            cacheIdentityOverride: "claude-home",
            rootsOverride: [claudeHome]
        )
        let codex = CodexLogUsageScanner(
            incrementalScanner: codexIncremental,
            cacheIdentityOverride: "codex-home",
            rootsOverride: [codexHome]
        )
        let pi = PiUsageScanner(
            environment: FakeEnvironment(["PI_CODING_AGENT_SESSION_DIR": piHome.path]),
            homeDirectory: { directory },
            incrementalScanner: piIncremental
        )
        let shared = UsageCollectionCoordinator(collectors: [pi])
        for _ in 0..<2 {
            let scans = [
                await claude.scan(now: now, pricing: .empty), await codex.scan(now: now, pricing: .empty),
                await shared.scan(providerID: "claude", now: now, pricing: .empty),
            ]
            for scan in scans {
                XCTAssertEqual(scan?.rejectedNumericRows, 1)
                XCTAssertNotNil(scan?.numericWarning)
                XCTAssertNil(scan?.usageHistory)
            }
        }
        // fixture와 전역 로그 sink 정리 전에 지연 저장 완료 — 다음 테스트의 로그 캡처로 오류가 새지 않도록 보장.
        await claudeIncremental.waitForPendingWritesForTesting()
        await codexIncremental.waitForPendingWritesForTesting()
        await piIncremental.waitForPendingWritesForTesting()
        XCTAssertFalse(try capture.lines().contains { $0.contains("could not persist") })
        XCTAssertEqual(capture.events.count, 3)
        let lines = try capture.lines().filter { $0.contains("invalid_numeric_rows") }
        XCTAssertEqual(lines.count, 3)
        for source in ["claude", "codex", "pi"] {
            XCTAssertTrue(lines.contains { $0.contains("source=\(source); invalid_numeric_rows=1") })
        }
        XCTAssertFalse(lines.joined().contains("PRIVATE_MODEL"))
    }

    func testGrokNumericDiagnosticsTrackFailureAndRecovery() async throws {
        let capture = try Capture()
        defer { capture.cleanUp() }
        let path = "/grok/logs/unified.jsonl"
        let bad = #"{"ts":"2026-09-12T10:00:00Z","pid":1,"msg":"shell.turn.inference_done","ctx":{"prompt_tokens":-1}}"#
        let files = FakeFiles([path: bad])
        let scanner = GrokLogUsageScanner(files: files, environment: FakeEnvironment(["GROK_HOME": "/grok"]))
        let now = try XCTUnwrap(EgasuISO8601.date(from: "2026-09-14T00:00:00Z"))
        for _ in 0..<2 {
            let scan = await scanner.scan(now: now, pricing: .empty)
            XCTAssertEqual(scan?.rejectedNumericRows, 1)
            XCTAssertNotNil(scan?.numericWarning)
        }
        files.files.removeValue(forKey: path)
        let unavailable = await scanner.scan(now: now, pricing: .empty)
        XCTAssertNil(unavailable)
        XCTAssertEqual(capture.events.count, 1, "A missing log does not prove numeric recovery")
        files.files[path] = bad
        _ = await scanner.scan(now: now, pricing: .empty)
        XCTAssertEqual(capture.events.count, 1, "The same damage must remain deduplicated after reappearance")
        files.files[path] =
            bad + "\n" + #"{"msg":"model catalog: notifying clients","pid":1,"ctx":{"current_model_id":"grok-build"}}"#
        _ = await scanner.scan(now: now, pricing: .empty)
        XCTAssertEqual(capture.events.count, 1)
        files.files[path] = bad + "\n" + bad
        let increased = await scanner.scan(now: now, pricing: .empty)
        XCTAssertEqual(increased?.rejectedNumericRows, 2)
        XCTAssertEqual(capture.events.count, 2)
        files.files[path] = ""
        _ = await scanner.scan(now: now, pricing: .empty)
        XCTAssertEqual(capture.events.last?.result, .success)
        files.files[path] = bad
        _ = await scanner.scan(now: now, pricing: .empty)
        XCTAssertEqual(capture.events.count, 4)
        XCTAssertEqual(try capture.lines().filter { $0.contains("invalid_numeric_rows") }.count, 3)
    }

    private func seedNumericCache<Item: Codable & Sendable>(
        data: Data,
        path: URL,
        namespace: String,
        schema: Int,
        identity: String,
        parse: @Sendable @escaping (Data) throws -> [Item]?
    ) async throws -> JSONLScanCachePersistence {
        try FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: path)
        let mtime = try XCTUnwrap(path.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
        let persistence = JSONLScanCachePersistence(
            namespace: namespace,
            schemaVersion: schema,
            directory: path.deletingLastPathComponent().appendingPathComponent("cache"),
            writeDebounce: .milliseconds(1)
        )
        let scanner = IncrementalJSONLScanner<Item>(persistence: persistence)
        _ = await scanner.scan(
            from: [.init(path: path.resolvingSymlinksInPath().path, size: data.count, mtime: mtime)],
            since: .distantPast,
            cacheIdentity: identity,
            parse: { data, _ in try parse(data) }
        )
        await scanner.waitForPendingWritesForTesting()
        return persistence
    }

    func testClaimFailureRecordsNoPrivateCredentialOrResponseData() async throws {
        let capture = try Capture()
        defer { capture.cleanUp() }
        let expiry = Date(timeIntervalSince1970: 1_800_000_000)
        let credential = CodexAuthState(
            auth: CodexAuth(tokens: CodexTokens(accessToken: "PRIVATE_TOKEN", accountID: "PRIVATE_ACCOUNT")),
            source: .file(path: "/fixture/auth.json")
        )
        let binding = try XCTUnwrap(CodexResetClaimBinding(authState: credential))
        let http = RoutingHTTPClient { request in
            if request.url == CodexUsageClient.resetCreditsURL {
                let body = #"{"credits":[{"id":"PRIVATE_CREDIT","expires_at":1800000000}]}"#
                return HTTPResponse(statusCode: 200, headers: [:], body: Data(body.utf8))
            }
            XCTAssertEqual(request.url, CodexUsageClient.consumeResetCreditURL)
            return HTTPResponse(statusCode: 500, headers: [:], body: Data("PRIVATE_RESPONSE_BODY".utf8))
        }
        let service = CodexResetClaimService(
            usageClient: CodexUsageClient(http: http),
            credentialLoader: { _, _ in credential },
            now: { expiry.addingTimeInterval(-3600) },
            refreshAfterClaim: { _ in XCTFail("A failed claim must not refresh an account") }
        )

        let outcome = await service.claim(
            creditExpiringAt: expiry,
            redeemRequestID: "PRIVATE_REQUEST_ID",
            binding: binding
        )

        XCTAssertEqual(outcome, .failed)
        XCTAssertEqual(http.requests.map { $0.headers["ChatGPT-Account-Id"] }, ["PRIVATE_ACCOUNT", "PRIVATE_ACCOUNT"])
        XCTAssertEqual(http.requests.map(\.method), ["GET", "POST"])
        let lines = try capture.lines()
        let errors = lines.filter { $0.contains("[ERROR]") }
        XCTAssertEqual(errors.count, 1, lines.joined(separator: "\n"))
        XCTAssertTrue(errors.allSatisfy { $0.contains("consume failed (HTTP 500)") })
        XCTAssertFalse(lines.joined().contains("PRIVATE_"))
        let events = capture.events
        XCTAssertEqual(
            events,
            [DiagnosticEvent(.resetClaim, result: .failure, category: .http(500), providerID: "codex")]
        )
        let encoded = String(decoding: try JSONEncoder().encode(events), as: UTF8.self)
        XCTAssertFalse(encoded.contains("PRIVATE_"))
        XCTAssertFalse(encoded.contains("500"))
    }

    func testMalformedClaimResponsesWriteOneFinalFailurePerOperation() async throws {
        let expiry = Date(timeIntervalSince1970: 1_800_000_000)
        for malformedList in [true, false] {
            let capture = try Capture()
            defer { capture.cleanUp() }
            let http = RoutingHTTPClient { request in
                let body: String
                if request.url == CodexUsageClient.resetCreditsURL, !malformedList {
                    body = #"{"credits":[{"id":"PRIVATE_CREDIT","expires_at":1800000000}]}"#
                } else {
                    body = "PRIVATE_MALFORMED_RESPONSE"
                }
                return HTTPResponse(statusCode: 200, headers: [:], body: Data(body.utf8))
            }
            let credential = CodexAuthState(
                auth: CodexAuth(tokens: CodexTokens(accessToken: "PRIVATE_TOKEN", accountID: "PRIVATE_ACCOUNT")),
                source: .file(path: "/fixture/auth.json")
            )
            let binding = try XCTUnwrap(CodexResetClaimBinding(authState: credential))
            let service = CodexResetClaimService(
                usageClient: CodexUsageClient(http: http),
                credentialLoader: { _, _ in credential },
                now: { expiry.addingTimeInterval(-3600) },
                refreshAfterClaim: { _ in XCTFail("Malformed responses must not refresh an account") }
            )

            let result = await service.claim(
                creditExpiringAt: expiry,
                redeemRequestID: "PRIVATE_REQUEST",
                binding: binding
            )

            XCTAssertEqual(result, .failed)
            XCTAssertEqual(http.requests.count, malformedList ? 1 : 2)
            let lines = try capture.lines()
            XCTAssertEqual(lines.filter { $0.contains("[ERROR]") }.count, 1, lines.joined(separator: "\n"))
            XCTAssertFalse(lines.joined().contains("PRIVATE_"))
            XCTAssertEqual(
                capture.events,
                [
                    DiagnosticEvent(.resetClaim, result: .failure, category: .decoding, providerID: "codex")
                ]
            )
        }
    }

    private struct ResponseClient: HTTPClient {
        let response: HTTPResponse
        func send(_ request: HTTPRequest) async throws -> HTTPResponse { response }
    }

    private final class Capture {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        private let diagnostics = DiagnosticEventRecorder()
        var events: [DiagnosticEvent] { diagnostics.events }
        private let previousSink: LogFile

        init() throws {
            previousSink = AppLog.sink
            let sink = LogFile(directory: directory, fileName: "diagnostics.log")
            sink.open()
            AppLog.sink = sink
            AppLog.reloadLevel(.info)
        }

        func lines() throws -> [String] {
            try String(contentsOf: directory.appendingPathComponent("diagnostics.log"), encoding: .utf8)
                .split(separator: "\n").map(String.init)
        }

        func cleanUp() {
            AppLog.sink = previousSink
            AppLog.reloadLevel()
            try? FileManager.default.removeItem(at: directory)
        }
    }
}
