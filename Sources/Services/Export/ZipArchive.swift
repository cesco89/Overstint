import Compression
import Foundation

/// Errors surfaced by `ZipArchive` when encoding, validating, or decoding PKZIP 2.0 archives.
enum ZipArchiveError: Error, Sendable, Equatable {
    case invalidArchive
    case corruptHeader
    case unsupportedCompressionMethod(UInt16)
    case crcMismatch(expected: UInt32, actual: UInt32)
    case unsafeEntryPath(String)
    case compressionFailed
    case decompressionFailed
    case sizeLimitExceeded
    case duplicateEntryPath(String)
}

/// Single file entry to write into a PKZIP 2.0 archive.
struct ZipEntry: Sendable, Hashable {
    var path: String
    var data: Data
    var preferCompression: Bool
    var modifiedAt: Date

    init(
        path: String,
        data: Data,
        preferCompression: Bool = true,
        modifiedAt: Date = .now
    ) {
        self.path = path
        self.data = data
        self.preferCompression = preferCompression
        self.modifiedAt = modifiedAt
    }
}

/// Pure-Swift PKZIP 2.0 encoder/decoder using Apple's native `Compression` framework (`COMPRESSION_ZLIB` raw DEFLATE),
/// IEEE 802.3 CRC-32 checksums, UTF-8 filename flag (`0x0800`), and strict Zip-Slip path sanitization.
enum ZipArchive: Sendable {
    static let defaultMaxEntryUncompressedBytes = 128 * 1024 * 1024

    private static let localFileHeaderSignature: UInt32 = 0x04034B50
    private static let centralDirectoryHeaderSignature: UInt32 = 0x02014B50
    private static let endOfCentralDirectorySignature: UInt32 = 0x06054B50

    private static let compressionMethodStore: UInt16 = 0
    private static let compressionMethodDeflate: UInt16 = 8

    private static let encryptedFlag: UInt16 = 0x0001
    private static let dataDescriptorFlag: UInt16 = 0x0008
    private static let utf8Flag: UInt16 = 0x0800

    private static let pkzipVersionNeeded: UInt16 = 20
    private static let pkzipVersionMadeBy: UInt16 = 0x0314

    private static let gmtCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private static let crc32Table: [UInt32] = {
        (0..<256).map { index in
            var value = UInt32(index)
            for _ in 0..<8 {
                if (value & 1) != 0 {
                    value = (value >> 1) ^ 0xEDB88320
                } else {
                    value >>= 1
                }
            }
            return value
        }
    }()

    // MARK: - Public API

    /// Computes the IEEE 802.3 CRC-32 checksum (`0xEDB88320`) for `data`.
    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        data.withUnsafeBytes { rawBuffer in
            for byte in rawBuffer {
                let tableIndex = Int((crc ^ UInt32(byte)) & 0xFF)
                crc = (crc >> 8) ^ crc32Table[tableIndex]
            }
        }
        return crc ^ 0xFFFFFFFF
    }

    /// Validates an archive entry path against Zip-Slip traversal, absolute paths, NUL bytes, backslashes, and trailing slashes.
    static func validateEntryPath(_ raw: String) throws -> String {
        guard !raw.isEmpty,
              !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !raw.hasPrefix("/"),
              !raw.hasSuffix("/"),
              !raw.contains("\\"),
              !raw.contains("\0")
        else {
            throw ZipArchiveError.unsafeEntryPath(raw)
        }

        let segments = raw.split(separator: "/", omittingEmptySubsequences: false)
        guard !segments.isEmpty else {
            throw ZipArchiveError.unsafeEntryPath(raw)
        }

        for segment in segments {
            if segment.isEmpty || segment == "." || segment == ".." {
                throw ZipArchiveError.unsafeEntryPath(raw)
            }
        }

        return segments.map(String.init).joined(separator: "/")
    }

    /// Encodes `entries` into an in-memory PKZIP 2.0 archive using STORE (`0`) and raw DEFLATE (`8`).
    static func encode(entries: [ZipEntry]) throws -> Data {
        guard entries.count <= Int(UInt16.max) else {
            throw ZipArchiveError.sizeLimitExceeded
        }

        struct CentralRecord {
            let method: UInt16
            let dosTime: UInt16
            let dosDate: UInt16
            let crc: UInt32
            let compressedSize: UInt32
            let uncompressedSize: UInt32
            let localHeaderOffset: UInt32
            let nameData: Data
        }

        var archive = Data()
        var centralRecords: [CentralRecord] = []
        centralRecords.reserveCapacity(entries.count)
        var seenPaths = Set<String>()

        for entry in entries {
            let path = try validateEntryPath(entry.path)
            guard seenPaths.insert(path).inserted else {
                throw ZipArchiveError.duplicateEntryPath(path)
            }

            let nameData = Data(path.utf8)
            guard nameData.count <= Int(UInt16.max),
                  entry.data.count <= Int(UInt32.max),
                  archive.count <= Int(UInt32.max)
            else {
                throw ZipArchiveError.sizeLimitExceeded
            }

            let localHeaderOffset = UInt32(archive.count)
            let uncompressedCRC = crc32(entry.data)
            let uncompressedSize = UInt32(entry.data.count)

            let method: UInt16
            let payload: Data
            if entry.data.isEmpty || !entry.preferCompression {
                method = compressionMethodStore
                payload = entry.data
            } else {
                let compressed = try deflateRaw(entry.data)
                if compressed.count < entry.data.count {
                    method = compressionMethodDeflate
                    payload = compressed
                } else {
                    method = compressionMethodStore
                    payload = entry.data
                }
            }

            guard payload.count <= Int(UInt32.max) else {
                throw ZipArchiveError.sizeLimitExceeded
            }
            let compressedSize = UInt32(payload.count)
            let (dosTime, dosDate) = dosTimeAndDate(for: entry.modifiedAt)

            // Local File Header (30 bytes + UTF-8 filename)
            appendLE(localFileHeaderSignature, to: &archive)
            appendLE(pkzipVersionNeeded, to: &archive)
            appendLE(utf8Flag, to: &archive)
            appendLE(method, to: &archive)
            appendLE(dosTime, to: &archive)
            appendLE(dosDate, to: &archive)
            appendLE(uncompressedCRC, to: &archive)
            appendLE(compressedSize, to: &archive)
            appendLE(uncompressedSize, to: &archive)
            appendLE(UInt16(nameData.count), to: &archive)
            appendLE(UInt16(0), to: &archive)
            archive.append(nameData)
            archive.append(payload)

            centralRecords.append(
                CentralRecord(
                    method: method,
                    dosTime: dosTime,
                    dosDate: dosDate,
                    crc: uncompressedCRC,
                    compressedSize: compressedSize,
                    uncompressedSize: uncompressedSize,
                    localHeaderOffset: localHeaderOffset,
                    nameData: nameData
                )
            )
        }

        guard archive.count <= Int(UInt32.max) else {
            throw ZipArchiveError.sizeLimitExceeded
        }
        let centralDirectoryOffset = UInt32(archive.count)

        for record in centralRecords {
            // Central Directory File Header (46 bytes + UTF-8 filename)
            appendLE(centralDirectoryHeaderSignature, to: &archive)
            appendLE(pkzipVersionMadeBy, to: &archive)
            appendLE(pkzipVersionNeeded, to: &archive)
            appendLE(utf8Flag, to: &archive)
            appendLE(record.method, to: &archive)
            appendLE(record.dosTime, to: &archive)
            appendLE(record.dosDate, to: &archive)
            appendLE(record.crc, to: &archive)
            appendLE(record.compressedSize, to: &archive)
            appendLE(record.uncompressedSize, to: &archive)
            appendLE(UInt16(record.nameData.count), to: &archive)
            appendLE(UInt16(0), to: &archive)
            appendLE(UInt16(0), to: &archive)
            appendLE(UInt16(0), to: &archive)
            appendLE(UInt16(0), to: &archive)
            appendLE(UInt32(0), to: &archive)
            appendLE(record.localHeaderOffset, to: &archive)
            archive.append(record.nameData)
        }

        let centralDirectoryByteCount = archive.count - Int(centralDirectoryOffset)
        guard centralDirectoryByteCount <= Int(UInt32.max) else {
            throw ZipArchiveError.sizeLimitExceeded
        }

        let totalEntries = UInt16(centralRecords.count)
        // End of Central Directory Record (22 bytes)
        appendLE(endOfCentralDirectorySignature, to: &archive)
        appendLE(UInt16(0), to: &archive)
        appendLE(UInt16(0), to: &archive)
        appendLE(totalEntries, to: &archive)
        appendLE(totalEntries, to: &archive)
        appendLE(UInt32(centralDirectoryByteCount), to: &archive)
        appendLE(centralDirectoryOffset, to: &archive)
        appendLE(UInt16(0), to: &archive)

        return archive
    }

    /// Decodes a PKZIP 2.0 archive buffer into `[validatedRelativePath: Data]`, checking sizes, paths, and CRC-32 checksums.
    static func decode(
        data: Data,
        maxEntryUncompressedBytes: Int = defaultMaxEntryUncompressedBytes
    ) throws -> [String: Data] {
        guard maxEntryUncompressedBytes >= 0 else {
            throw ZipArchiveError.sizeLimitExceeded
        }

        let eocdOffset = try findEndOfCentralDirectoryOffset(in: data)
        let diskNumber = try readUInt16LE(from: data, at: eocdOffset + 4)
        let centralDirStartDisk = try readUInt16LE(from: data, at: eocdOffset + 6)
        let entriesOnDisk = try readUInt16LE(from: data, at: eocdOffset + 8)
        let totalEntries = try readUInt16LE(from: data, at: eocdOffset + 10)
        let centralDirSize = try readUInt32LE(from: data, at: eocdOffset + 12)
        let centralDirOffset = try readUInt32LE(from: data, at: eocdOffset + 16)

        guard diskNumber == 0,
              centralDirStartDisk == 0,
              entriesOnDisk == totalEntries,
              totalEntries != UInt16.max,
              centralDirSize != UInt32.max,
              centralDirOffset != UInt32.max
        else {
            throw ZipArchiveError.invalidArchive
        }

        let cdStart = Int(centralDirOffset)
        let cdEnd = cdStart + Int(centralDirSize)
        guard cdStart >= 0, cdEnd <= eocdOffset else {
            throw ZipArchiveError.corruptHeader
        }

        var result: [String: Data] = [:]
        result.reserveCapacity(Int(totalEntries))
        var cursor = cdStart

        for _ in 0..<Int(totalEntries) {
            guard cursor + 46 <= cdEnd else {
                throw ZipArchiveError.corruptHeader
            }

            let cdSignature = try readUInt32LE(from: data, at: cursor)
            guard cdSignature == centralDirectoryHeaderSignature else {
                throw ZipArchiveError.corruptHeader
            }

            let cdFlags = try readUInt16LE(from: data, at: cursor + 8)
            guard (cdFlags & encryptedFlag) == 0 else {
                throw ZipArchiveError.corruptHeader
            }

            let cdMethod = try readUInt16LE(from: data, at: cursor + 10)
            let cdCRC = try readUInt32LE(from: data, at: cursor + 16)
            let cdCompressedSize = try readUInt32LE(from: data, at: cursor + 20)
            let cdUncompressedSize = try readUInt32LE(from: data, at: cursor + 24)
            let nameLen = Int(try readUInt16LE(from: data, at: cursor + 28))
            let extraLen = Int(try readUInt16LE(from: data, at: cursor + 30))
            let commentLen = Int(try readUInt16LE(from: data, at: cursor + 32))
            let localHeaderOffset = Int(try readUInt32LE(from: data, at: cursor + 42))

            let nameStart = cursor + 46
            let nextCursor = nameStart + nameLen + extraLen + commentLen
            guard nextCursor <= cdEnd else {
                throw ZipArchiveError.corruptHeader
            }

            let nameSlice = slice(data, offset: nameStart, length: nameLen)
            let rawPath: String
            if (cdFlags & utf8Flag) != 0 {
                guard let utf8Path = String(data: nameSlice, encoding: .utf8) else {
                    throw ZipArchiveError.corruptHeader
                }
                rawPath = utf8Path
            } else if let utf8Path = String(data: nameSlice, encoding: .utf8) {
                rawPath = utf8Path
            } else if let latin1Path = String(data: nameSlice, encoding: .isoLatin1) {
                rawPath = latin1Path
            } else {
                throw ZipArchiveError.corruptHeader
            }

            let validatedPath = try validateEntryPath(rawPath)
            guard result[validatedPath] == nil else {
                throw ZipArchiveError.duplicateEntryPath(validatedPath)
            }

            // Read and cross-check Local File Header
            guard localHeaderOffset >= 0, localHeaderOffset + 30 <= cdStart else {
                throw ZipArchiveError.corruptHeader
            }
            let lfhSignature = try readUInt32LE(from: data, at: localHeaderOffset)
            guard lfhSignature == localFileHeaderSignature else {
                throw ZipArchiveError.corruptHeader
            }

            let lfhFlags = try readUInt16LE(from: data, at: localHeaderOffset + 6)
            guard (lfhFlags & encryptedFlag) == 0 else {
                throw ZipArchiveError.corruptHeader
            }
            let lfhMethod = try readUInt16LE(from: data, at: localHeaderOffset + 8)
            let lfhCRC = try readUInt32LE(from: data, at: localHeaderOffset + 14)
            let lfhCompressedSize = try readUInt32LE(from: data, at: localHeaderOffset + 18)
            let lfhUncompressedSize = try readUInt32LE(from: data, at: localHeaderOffset + 22)
            let lfhNameLen = Int(try readUInt16LE(from: data, at: localHeaderOffset + 26))
            let lfhExtraLen = Int(try readUInt16LE(from: data, at: localHeaderOffset + 28))

            if cdMethod != compressionMethodStore && cdMethod != compressionMethodDeflate {
                throw ZipArchiveError.unsupportedCompressionMethod(cdMethod)
            }
            if lfhMethod != compressionMethodStore && lfhMethod != compressionMethodDeflate {
                throw ZipArchiveError.unsupportedCompressionMethod(lfhMethod)
            }
            guard lfhMethod == cdMethod else {
                throw ZipArchiveError.corruptHeader
            }

            let usesDataDescriptor = (cdFlags & dataDescriptorFlag) != 0
                || (lfhFlags & dataDescriptorFlag) != 0
            if !usesDataDescriptor {
                guard lfhCompressedSize == cdCompressedSize,
                      lfhUncompressedSize == cdUncompressedSize
                else {
                    throw ZipArchiveError.corruptHeader
                }
            }

            let expectedUncompressedCount = Int(cdUncompressedSize)
            guard expectedUncompressedCount <= maxEntryUncompressedBytes else {
                throw ZipArchiveError.sizeLimitExceeded
            }

            let compressedByteCount = Int(cdCompressedSize)
            let payloadOffset = localHeaderOffset + 30 + lfhNameLen + lfhExtraLen
            guard payloadOffset >= 0, payloadOffset + compressedByteCount <= cdStart else {
                throw ZipArchiveError.corruptHeader
            }

            let compressedPayload = slice(data, offset: payloadOffset, length: compressedByteCount)
            let entryData: Data
            switch cdMethod {
            case compressionMethodStore:
                guard cdCompressedSize == cdUncompressedSize else {
                    throw ZipArchiveError.corruptHeader
                }
                entryData = compressedPayload
            case compressionMethodDeflate:
                entryData = try inflateRaw(
                    compressedPayload,
                    maxOutputBytes: maxEntryUncompressedBytes
                )
            default:
                throw ZipArchiveError.unsupportedCompressionMethod(cdMethod)
            }

            guard entryData.count == expectedUncompressedCount else {
                throw ZipArchiveError.corruptHeader
            }

            let actualCRC = crc32(entryData)
            if actualCRC != cdCRC {
                throw ZipArchiveError.crcMismatch(expected: cdCRC, actual: actualCRC)
            }
            if !usesDataDescriptor, actualCRC != lfhCRC {
                throw ZipArchiveError.crcMismatch(expected: lfhCRC, actual: actualCRC)
            }

            result[validatedPath] = entryData
            cursor = nextCursor
        }

        guard cursor == cdEnd else {
            throw ZipArchiveError.corruptHeader
        }

        return result
    }

    /// Encodes `entries` and writes the resulting PKZIP 2.0 archive atomically to `url`.
    static func writeArchive(entries: [ZipEntry], to url: URL) throws {
        let data = try encode(entries: entries)
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    /// Reads and decodes a PKZIP 2.0 archive from `url`.
    static func readArchive(
        from url: URL,
        maxEntryUncompressedBytes: Int = defaultMaxEntryUncompressedBytes
    ) throws -> [String: Data] {
        let data = try Data(contentsOf: url)
        return try decode(data: data, maxEntryUncompressedBytes: maxEntryUncompressedBytes)
    }

    // MARK: - Compression Helpers (Raw RFC 1951 DEFLATE via COMPRESSION_ZLIB)

    private static func deflateRaw(_ data: Data) throws -> Data {
        guard !data.isEmpty else { return Data() }

        var stream = compression_stream()
        let initStatus = compression_stream_init(&stream, COMPRESSION_STREAM_ENCODE, COMPRESSION_ZLIB)
        guard initStatus != COMPRESSION_STATUS_ERROR else {
            throw ZipArchiveError.compressionFailed
        }
        defer {
            _ = compression_stream_destroy(&stream)
        }

        let scratchSize = 64 * 1024
        var scratch = [UInt8](repeating: 0, count: scratchSize)
        var output = Data()

        try data.withUnsafeBytes { inputRawBuffer in
            guard let srcBase = inputRawBuffer.bindMemory(to: UInt8.self).baseAddress else {
                throw ZipArchiveError.compressionFailed
            }
            stream.src_ptr = srcBase
            stream.src_size = data.count

            try scratch.withUnsafeMutableBufferPointer { dstBuffer in
                guard let dstBase = dstBuffer.baseAddress else {
                    throw ZipArchiveError.compressionFailed
                }

                while true {
                    stream.dst_ptr = dstBase
                    stream.dst_size = scratchSize

                    let status = compression_stream_process(
                        &stream,
                        Int32(COMPRESSION_STREAM_FINALIZE.rawValue)
                    )
                    let produced = scratchSize - stream.dst_size
                    if produced > 0 {
                        output.append(dstBase, count: produced)
                    }

                    switch status {
                    case COMPRESSION_STATUS_OK:
                        if produced == 0 && stream.src_size == 0 {
                            throw ZipArchiveError.compressionFailed
                        }
                    case COMPRESSION_STATUS_END:
                        return
                    default:
                        throw ZipArchiveError.compressionFailed
                    }
                }
            }
        }

        return output
    }

    private static func inflateRaw(_ data: Data, maxOutputBytes: Int) throws -> Data {
        guard !data.isEmpty else {
            throw ZipArchiveError.decompressionFailed
        }
        guard maxOutputBytes >= 0 else {
            throw ZipArchiveError.sizeLimitExceeded
        }

        var stream = compression_stream()
        let initStatus = compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB)
        guard initStatus != COMPRESSION_STATUS_ERROR else {
            throw ZipArchiveError.decompressionFailed
        }
        defer {
            _ = compression_stream_destroy(&stream)
        }

        let scratchSize = 64 * 1024
        var scratch = [UInt8](repeating: 0, count: scratchSize)
        var output = Data()

        try data.withUnsafeBytes { inputRawBuffer in
            guard let srcBase = inputRawBuffer.bindMemory(to: UInt8.self).baseAddress else {
                throw ZipArchiveError.decompressionFailed
            }
            stream.src_ptr = srcBase
            stream.src_size = data.count

            try scratch.withUnsafeMutableBufferPointer { dstBuffer in
                guard let dstBase = dstBuffer.baseAddress else {
                    throw ZipArchiveError.decompressionFailed
                }

                while true {
                    stream.dst_ptr = dstBase
                    stream.dst_size = scratchSize

                    let previousSrcSize = stream.src_size
                    let status = compression_stream_process(
                        &stream,
                        Int32(COMPRESSION_STREAM_FINALIZE.rawValue)
                    )
                    let produced = scratchSize - stream.dst_size
                    if produced > 0 {
                        guard output.count <= maxOutputBytes - produced else {
                            throw ZipArchiveError.sizeLimitExceeded
                        }
                        output.append(dstBase, count: produced)
                    }

                    switch status {
                    case COMPRESSION_STATUS_OK:
                        if produced == 0 && stream.src_size == previousSrcSize {
                            throw ZipArchiveError.decompressionFailed
                        }
                    case COMPRESSION_STATUS_END:
                        return
                    default:
                        throw ZipArchiveError.decompressionFailed
                    }
                }
            }
        }

        return output
    }

    // MARK: - Binary PKZIP Helpers

    private static func findEndOfCentralDirectoryOffset(in data: Data) throws -> Int {
        let minEOCDSize = 22
        let maxCommentSize = 65_535
        guard data.count >= minEOCDSize else {
            throw ZipArchiveError.invalidArchive
        }

        let lowestCandidate = max(0, data.count - minEOCDSize - maxCommentSize)
        var offset = data.count - minEOCDSize
        while offset >= lowestCandidate {
            if let sig = try? readUInt32LE(from: data, at: offset),
               sig == endOfCentralDirectorySignature
            {
                let commentLength = Int(try readUInt16LE(from: data, at: offset + 20))
                if offset + minEOCDSize + commentLength == data.count {
                    return offset
                }
            }
            offset -= 1
        }

        throw ZipArchiveError.invalidArchive
    }

    private static func dosTimeAndDate(for date: Date) -> (UInt16, UInt16) {
        let components = gmtCalendar.dateComponents(
            [.year, .month, .day, .hour, .minute, .second],
            from: date
        )
        let year = min(2107, max(1980, components.year ?? 1980))
        let month = min(12, max(1, components.month ?? 1))
        let day = min(31, max(1, components.day ?? 1))
        let hour = min(23, max(0, components.hour ?? 0))
        let minute = min(59, max(0, components.minute ?? 0))
        let second = min(59, max(0, components.second ?? 0))

        let dosTime = UInt16((hour << 11) | (minute << 5) | (second / 2))
        let dosDate = UInt16(((year - 1980) << 9) | (month << 5) | day)
        return (dosTime, dosDate)
    }

    private static func appendLE(_ value: UInt16, to data: inout Data) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private static func appendLE(_ value: UInt32, to data: inout Data) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private static func readUInt16LE(from data: Data, at offset: Int) throws -> UInt16 {
        guard offset >= 0, offset + 2 <= data.count else {
            throw ZipArchiveError.corruptHeader
        }
        let idx = data.startIndex + offset
        return UInt16(data[idx]) | (UInt16(data[idx + 1]) << 8)
    }

    private static func readUInt32LE(from data: Data, at offset: Int) throws -> UInt32 {
        guard offset >= 0, offset + 4 <= data.count else {
            throw ZipArchiveError.corruptHeader
        }
        let idx = data.startIndex + offset
        let b0 = UInt32(data[idx])
        let b1 = UInt32(data[idx + 1]) << 8
        let b2 = UInt32(data[idx + 2]) << 16
        let b3 = UInt32(data[idx + 3]) << 24
        return b0 | b1 | b2 | b3
    }

    private static func slice(_ data: Data, offset: Int, length: Int) -> Data {
        let start = data.startIndex + offset
        let end = start + length
        return Data(data[start..<end])
    }
}
