import Foundation
import zlib

struct ZipArchiveEntry {
    let name: String
    let compressionMethod: UInt16
    let bitFlags: UInt16
    let compressedSize: UInt32
    let uncompressedSize: UInt32
    let localHeaderOffset: UInt32

    var isEncrypted: Bool {
        (bitFlags & 0x0001) != 0
    }
}

final class ZipArchiveReader {
    private let handle: FileHandle
    private let fileSize: UInt64
    let entries: [ZipArchiveEntry]
    private let entriesByName: [String: ZipArchiveEntry]

    init?(path: String) {
        guard let fh = FileHandle(forReadingAtPath: path) else {
            return nil
        }
        guard let endPos = try? fh.seekToEnd(), endPos >= 22 else {
            try? fh.close()
            return nil
        }

        let maxTail = UInt64(min(endPos, 65_557))
        let tailStart = endPos - maxTail
        do {
            try fh.seek(toOffset: tailStart)
        } catch {
            try? fh.close()
            return nil
        }

        guard let tailData = try? fh.read(upToCount: Int(maxTail)), tailData.count >= 22 else {
            try? fh.close()
            return nil
        }

        let tailBytes = [UInt8](tailData)
        guard let eocdPos = Self.locateEndOfCentralDirectory(in: tailBytes) else {
            try? fh.close()
            return nil
        }

        let diskNum = Self.readUInt16LE(tailBytes, at: eocdPos + 4)
        let cdDisk = Self.readUInt16LE(tailBytes, at: eocdPos + 6)
        let totalEntries = Self.readUInt16LE(tailBytes, at: eocdPos + 10)
        let cdSize = Self.readUInt32LE(tailBytes, at: eocdPos + 12)
        let cdOffset = Self.readUInt32LE(tailBytes, at: eocdPos + 16)

        if diskNum != 0 || cdDisk != 0 || totalEntries == 0xFFFF || cdSize == 0xFFFF_FFFF || cdOffset == 0xFFFF_FFFF {
            try? fh.close()
            return nil
        }

        guard UInt64(cdOffset) + UInt64(cdSize) <= endPos, cdSize <= 16_777_216 else {
            try? fh.close()
            return nil
        }

        do {
            try fh.seek(toOffset: UInt64(cdOffset))
        } catch {
            try? fh.close()
            return nil
        }

        guard let cdData = try? fh.read(upToCount: Int(cdSize)), cdData.count == Int(cdSize) else {
            try? fh.close()
            return nil
        }

        guard let parsed = Self.parseCentralDirectory([UInt8](cdData), expectedCount: Int(totalEntries)) else {
            try? fh.close()
            return nil
        }

        self.handle = fh
        self.fileSize = endPos
        self.entries = parsed

        var lookup: [String: ZipArchiveEntry] = [:]
        lookup.reserveCapacity(parsed.count)
        for item in parsed where lookup[item.name] == nil {
            lookup[item.name] = item
        }
        self.entriesByName = lookup
    }

    deinit {
        try? handle.close()
    }

    func extractEntryData(named name: String, maxBytes: Int) -> Data? {
        guard maxBytes > 0, let entry = entriesByName[name] else {
            return nil
        }
        return extractEntryData(entry, maxBytes: maxBytes)
    }

    func extractCombinedText(entryNames: [String], maxBytes: Int) -> String? {
        guard !entryNames.isEmpty, maxBytes > 0 else { return nil }
        var combined = Data()
        combined.reserveCapacity(min(maxBytes, 65_536))

        for name in entryNames {
            let remaining = maxBytes - combined.count
            if remaining <= 0 { break }
            guard let chunk = extractEntryData(named: name, maxBytes: remaining) else {
                return nil
            }
            combined.append(chunk)
            if combined.count < maxBytes {
                combined.append(0x0A)
            }
        }
        guard !combined.isEmpty else { return nil }
        return String(data: combined, encoding: .utf8) ?? String(data: combined, encoding: .isoLatin1)
    }

    private func extractEntryData(_ entry: ZipArchiveEntry, maxBytes: Int) -> Data? {
        if entry.isEncrypted || entry.compressedSize == 0xFFFF_FFFF || entry.uncompressedSize == 0xFFFF_FFFF || entry.localHeaderOffset == 0xFFFF_FFFF {
            return nil
        }
        if entry.compressedSize == 0 || entry.uncompressedSize == 0 {
            return Data()
        }

        let headerPos = UInt64(entry.localHeaderOffset)
        guard headerPos + 30 <= fileSize else { return nil }
        do {
            try handle.seek(toOffset: headerPos)
        } catch {
            return nil
        }

        guard let localHdr = try? handle.read(upToCount: 30), localHdr.count == 30 else {
            return nil
        }
        let hdrBytes = [UInt8](localHdr)
        guard Self.readUInt32LE(hdrBytes, at: 0) == 0x0403_4B50 else {
            return nil
        }

        let localNameLen = UInt64(Self.readUInt16LE(hdrBytes, at: 26))
        let localExtraLen = UInt64(Self.readUInt16LE(hdrBytes, at: 28))
        let payloadOffset = headerPos + 30 + localNameLen + localExtraLen
        guard payloadOffset + UInt64(entry.compressedSize) <= fileSize else {
            return nil
        }

        do {
            try handle.seek(toOffset: payloadOffset)
        } catch {
            return nil
        }

        switch entry.compressionMethod {
        case 0:
            let toRead = min(Int(entry.compressedSize), maxBytes)
            return try? handle.read(upToCount: toRead)
        case 8:
            return inflateDeflatedEntry(compressedSize: Int(entry.compressedSize), maxOutputBytes: maxBytes)
        default:
            return nil
        }
    }

    private func inflateDeflatedEntry(compressedSize: Int, maxOutputBytes: Int) -> Data? {
        var stream = z_stream()
        let initStatus = inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        guard initStatus == Z_OK else { return nil }
        defer { inflateEnd(&stream) }

        var output = Data()
        output.reserveCapacity(min(maxOutputBytes, 32_768))
        var outChunk = [UInt8](repeating: 0, count: min(32_768, maxOutputBytes))
        var compressedRemaining = compressedSize

        while compressedRemaining > 0 && output.count < maxOutputBytes {
            let readSize = min(compressedRemaining, 32_768)
            guard let inData = try? handle.read(upToCount: readSize), !inData.isEmpty else {
                break
            }
            compressedRemaining -= inData.count

            var streamEnded = false
            var failed = false

            inData.withUnsafeBytes { rawIn in
                guard let inBase = rawIn.bindMemory(to: Bytef.self).baseAddress else {
                    failed = true
                    return
                }
                stream.next_in = UnsafeMutablePointer<Bytef>(mutating: inBase)
                stream.avail_in = uInt(inData.count)

                while stream.avail_in > 0 && output.count < maxOutputBytes {
                    let writableCap = min(outChunk.count, maxOutputBytes - output.count)
                    let status: Int32 = outChunk.withUnsafeMutableBytes { rawOut in
                        let outBase = rawOut.bindMemory(to: Bytef.self).baseAddress!
                        stream.next_out = outBase
                        stream.avail_out = uInt(writableCap)
                        return inflate(&stream, Z_NO_FLUSH)
                    }

                    let produced = writableCap - Int(stream.avail_out)
                    if produced > 0 {
                        output.append(outChunk, count: produced)
                    }

                    if status == Z_STREAM_END {
                        streamEnded = true
                        break
                    }
                    if status != Z_OK && status != Z_BUF_ERROR {
                        failed = true
                        break
                    }
                    if produced == 0 && stream.avail_out > 0 {
                        break
                    }
                }
            }

            if failed { return nil }
            if streamEnded { break }
        }

        return output
    }

    private static func locateEndOfCentralDirectory(in bytes: [UInt8]) -> Int? {
        guard bytes.count >= 22 else { return nil }
        var idx = bytes.count - 22
        while idx >= 0 {
            if bytes[idx] == 0x50 && bytes[idx + 1] == 0x4B && bytes[idx + 2] == 0x05 && bytes[idx + 3] == 0x06 {
                let commentLen = Int(readUInt16LE(bytes, at: idx + 20))
                if idx + 22 + commentLen <= bytes.count {
                    return idx
                }
            }
            idx -= 1
        }
        return nil
    }

    private static func parseCentralDirectory(_ bytes: [UInt8], expectedCount: Int) -> [ZipArchiveEntry]? {
        var out: [ZipArchiveEntry] = []
        out.reserveCapacity(min(expectedCount, 512))
        var pos = 0

        while pos + 46 <= bytes.count && out.count < expectedCount {
            guard readUInt32LE(bytes, at: pos) == 0x0201_4B50 else {
                return nil
            }
            let flags = readUInt16LE(bytes, at: pos + 8)
            let method = readUInt16LE(bytes, at: pos + 10)
            let compSize = readUInt32LE(bytes, at: pos + 20)
            let uncompSize = readUInt32LE(bytes, at: pos + 24)
            let nameLen = Int(readUInt16LE(bytes, at: pos + 28))
            let extraLen = Int(readUInt16LE(bytes, at: pos + 30))
            let commentLen = Int(readUInt16LE(bytes, at: pos + 32))
            let localOffset = readUInt32LE(bytes, at: pos + 42)

            let nameStart = pos + 46
            let nextPos = nameStart + nameLen + extraLen + commentLen
            guard nextPos <= bytes.count else {
                return nil
            }

            if nameLen > 0 {
                let nameSlice = Data(bytes[nameStart..<(nameStart + nameLen)])
                let name = String(data: nameSlice, encoding: .utf8)
                    ?? String(data: nameSlice, encoding: .isoLatin1)
                    ?? ""
                if !name.isEmpty {
                    out.append(
                        ZipArchiveEntry(
                            name: name,
                            compressionMethod: method,
                            bitFlags: flags,
                            compressedSize: compSize,
                            uncompressedSize: uncompSize,
                            localHeaderOffset: localOffset
                        )
                    )
                }
            }
            pos = nextPos
        }

        return out
    }

    private static func readUInt16LE(_ bytes: [UInt8], at offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private static func readUInt32LE(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }
}
