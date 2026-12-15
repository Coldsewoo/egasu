import Foundation
import libzstd

enum UsageZstandard {
    /// 연결된 프레임 전체를 복원. 잘린 프레임·크기 초과를 정상 빈 기록으로 취급하지 않음.
    static func decode(_ data: Data, maximumBytes: Int = 256 * 1024 * 1024) throws -> Data {
        try decompress(data, maximumBytes: maximumBytes, allowIncompleteFinalFrame: false).data
    }

    /// DSH의 작성 중 마지막 프레임만 허용. 완전한 프레임의 압축·checksum 오류는 유지.
    static func decodePrefix(
        _ data: Data,
        maximumBytes: Int = 256 * 1024 * 1024
    ) throws -> (data: Data, incomplete: Bool) {
        try decompress(data, maximumBytes: maximumBytes, allowIncompleteFinalFrame: true)
    }

    /// 출력 버퍼와 프레임 경계를 넘는 행만 이어 붙임. 마지막 프레임 검증에 실패하면 호출자가 전체 결과를 폐기.
    static func forEachLine(
        in data: Data,
        maximumBytes: Int,
        maximumLineBytes: Int,
        _ visit: (Data) -> Void
    ) throws {
        let newline = Data([0x0A])
        var pending = Data()
        _ = try forEachChunk(data, maximumBytes: maximumBytes, allowIncompleteFinalFrame: false) { chunk in
            var start = chunk.startIndex
            while start < chunk.endIndex {
                let end = chunk.range(of: newline, in: start..<chunk.endIndex)?.lowerBound ?? chunk.endIndex
                guard end - start <= maximumLineBytes - pending.count else { throw CocoaError(.coderReadCorrupt) }
                if end == chunk.endIndex || !pending.isEmpty {
                    pending.append(chunk[start..<end])
                    if end < chunk.endIndex {
                        visit(pending)
                        pending = Data()
                    }
                } else if start < end {
                    visit(chunk[start..<end])
                }
                start = end + 1
            }
        }
        if !pending.isEmpty { visit(pending) }
    }

    private static func decompress(
        _ data: Data,
        maximumBytes: Int,
        allowIncompleteFinalFrame: Bool
    ) throws -> (data: Data, incomplete: Bool) {
        var result = Data()
        let incomplete = try forEachChunk(
            data,
            maximumBytes: maximumBytes,
            allowIncompleteFinalFrame: allowIncompleteFinalFrame
        ) { result.append($0) }
        return (result, incomplete)
    }

    /// 전체 프레임의 출력량을 제한하고 마지막 프레임의 미완성 여부 반환.
    private static func forEachChunk(
        _ data: Data,
        maximumBytes: Int,
        allowIncompleteFinalFrame: Bool,
        _ visit: (Data) throws -> Void
    ) throws -> Bool {
        guard let stream = ZSTD_createDStream() else { throw CocoaError(.coderReadCorrupt) }
        defer { ZSTD_freeDStream(stream) }
        guard ZSTD_isError(ZSTD_initDStream(stream)) == 0 else { throw CocoaError(.coderReadCorrupt) }
        return try data.withUnsafeBytes { bytes in
            var input = ZSTD_inBuffer(src: bytes.baseAddress, size: bytes.count, pos: 0)
            var bytesLeft = maximumBytes
            var buffer = Data(count: Int(ZSTD_DStreamOutSize()))
            var remaining = 1
            while input.pos < input.size || remaining != 0 {
                try Task.checkCancellation()
                let previous = input.pos
                let produced = try buffer.withUnsafeMutableBytes { outputBytes in
                    var output = ZSTD_outBuffer(dst: outputBytes.baseAddress, size: outputBytes.count, pos: 0)
                    remaining = ZSTD_decompressStream(stream, &output, &input)
                    guard ZSTD_isError(remaining) == 0, output.pos <= bytesLeft else {
                        throw CocoaError(.coderReadCorrupt)
                    }
                    return output.pos
                }
                if produced > 0 {
                    bytesLeft -= produced
                    try visit(buffer.prefix(produced))
                } else if input.pos == previous {
                    guard allowIncompleteFinalFrame, input.pos == input.size, remaining != 0 else {
                        throw CocoaError(.coderReadCorrupt)
                    }
                    return true
                }
            }
            return false
        }
    }

    static func decodeIfNeeded(_ data: Data) throws -> Data {
        let magic = Array(data.prefix(4))
        let skippable =
            magic.count == 4 && (0x50...0x5F).contains(magic[0]) && Array(magic.dropFirst()) == [0x2A, 0x4D, 0x18]
        return magic == [0x28, 0xB5, 0x2F, 0xFD] || skippable ? try decode(data) : data
    }
}
