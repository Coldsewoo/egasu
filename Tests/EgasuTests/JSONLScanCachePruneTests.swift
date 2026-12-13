import Darwin
import XCTest

@testable import Egasu

final class JSONLScanCachePruneTests: XCTestCase {
    private var base: URL!
    private var persistence: JSONLScanCachePersistence!

    override func setUpWithError() throws {
        base = FileManager.default.temporaryDirectory
            .appendingPathComponent("EgasuCachePruneTests-\(UUID().uuidString)", isDirectory: true)
        persistence = JSONLScanCachePersistence(
            namespace: "test",
            schemaVersion: 1,
            directory: base.appendingPathComponent("cache")
        )
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: base)
    }

    func testPruneKeepsAnIdentityUsedAfterItWasListed() async throws {
        let used = try makeStaleIdentity("used")
        let unused = try makeStaleIdentity("unused")
        let usedName = used.lastPathComponent

        // 목록 조회 뒤 잠금 전에 다른 조회가 사용을 표시한 경우.
        await JSONLScanCacheWriter().pruneStaleIdentities(
            persistence: persistence,
            before: cutoff,
            beforeLockedCheckForTesting: { directory in
                guard directory.lastPathComponent == usedName else { return }
                try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: directory.path)
            }
        )

        XCTAssertTrue(FileManager.default.fileExists(atPath: used.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: unused.path))
        // 다른 프로세스가 쥔 잠금이 깨지지 않도록 잠금 파일은 남김.
        let unusedLock = JSONLScanCachePaths.lockURL(persistence: persistence, identity: "unused")
        XCTAssertTrue(FileManager.default.fileExists(atPath: unusedLock.path))
    }

    func testPruneSkipsAnIdentityLockedByAnotherReader() async throws {
        let locked = try makeStaleIdentity("locked")
        let lockURL = JSONLScanCachePaths.lockURL(persistence: persistence, identity: "locked")
        let descriptor = open(lockURL.path, O_CREAT | O_RDWR, 0o600)
        XCTAssertGreaterThanOrEqual(descriptor, 0)
        defer { close(descriptor) }
        XCTAssertEqual(flock(descriptor, LOCK_SH), 0)

        await JSONLScanCacheWriter().pruneStaleIdentities(persistence: persistence, before: cutoff)

        XCTAssertTrue(FileManager.default.fileExists(atPath: locked.path))
    }

    func testPruningDuringWriteRemovesOnlyTheExpiredFile() async throws {
        try await checkPruningDuringWrite(includeRecent: true)
    }

    func testPruningDuringWriteAlsoCleansUpWithoutAnotherFileToSave() async throws {
        try await checkPruningDuringWrite(includeRecent: false)
    }

    private func checkPruningDuringWrite(includeRecent: Bool) async throws {
        persistence.writeDebounce = .milliseconds(50)
        try FileManager.default.createDirectory(at: persistence.directory, withIntermediateDirectories: true)
        let old = base.appendingPathComponent("a.jsonl")
        try Data("1".utf8).write(to: old)
        try FileManager.default.setAttributes([.modificationDate: cutoff], ofItemAtPath: old.path)
        try Data("2".utf8).write(to: base.appendingPathComponent("b.jsonl"))
        let files = JSONLScanning.jsonlFiles(under: base)
        guard files.count == 2 else { return XCTFail("Expected two source files") }

        // writer가 권한 설정을 마친 뒤 잠금을 기다리는 동안 다음 조회에서 첫 파일 제외.
        let lock = JSONLScanCachePaths.lockURL(persistence: persistence, identity: "default")
        let descriptor = open(lock.path, O_CREAT | O_RDWR, 0o700)
        guard descriptor >= 0 else { return XCTFail("Failed to create cache lock") }
        defer { close(descriptor) }
        guard flock(descriptor, LOCK_SH) == 0 else { return XCTFail("Failed to lock cache") }
        let scanner = IncrementalJSONLScanner<Int>(persistence: persistence)
        let initial = await scanner.items(from: [files[0]], since: .distantPast, parse: ParseCounter().parse)
        XCTAssertEqual(initial, [1])

        let writing = Task { await scanner.flushPendingWrites() }
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        var info = stat()
        while true {
            guard fstat(descriptor, &info) == 0 else { return XCTFail("Failed to read cache lock") }
            if info.st_mode & 0o777 == 0o600 { break }
            guard ContinuousClock.now < deadline else { return XCTFail("Writer did not reach the lock") }
            try await Task.sleep(for: .milliseconds(5))
        }

        let next = includeRecent ? files : [files[0]]
        let current = await scanner.items(from: next, since: files[1].mtime, parse: ParseCounter().parse)
        XCTAssertEqual(current, includeRecent ? [2] : [])
        guard flock(descriptor, LOCK_UN) == 0 else { return XCTFail("Failed to unlock cache") }
        await writing.value
        await scanner.waitForPendingWritesForTesting()

        let disk = try JSONLScanCacheWriter.shared.load(
            persistence: persistence,
            identity: "default",
            itemType: Int.self
        )
        XCTAssertNil(disk?.manifest.files[files[0].path])
        XCTAssertEqual(disk?.files[files[1].path]?.items, includeRecent ? [2] : nil)
    }

    private var cutoff: Date {
        Date().addingTimeInterval(-JSONLScanCachePaths.staleIdentityRetention)
    }

    private func makeStaleIdentity(_ identity: String) throws -> URL {
        let directory = JSONLScanCachePaths.identityDirectory(persistence: persistence, identity: identity)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let old = Date().addingTimeInterval(-JSONLScanCachePaths.staleIdentityRetention - 60)
        try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: directory.path)
        return directory
    }
}
