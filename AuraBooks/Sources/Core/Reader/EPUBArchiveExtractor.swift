import Foundation

enum EPUBExtractionError: LocalizedError {
    case unreadableArchive
    case invalidZipStructure
    case unsupportedCompression(UInt16)
    case decompressionFailed

    var errorDescription: String? {
        switch self {
        case .unreadableArchive:
            return "无法读取 EPUB 文件，请确认文件完整。"
        case .invalidZipStructure:
            return "EPUB 压缩容器结构损坏。"
        case .unsupportedCompression(let method):
            return "不支持的 ZIP 压缩算法（method \(method)）。"
        case .decompressionFailed:
            return "EPUB 内容解压失败。"
        }
    }
}

struct EPUBArchiveExtractor {
    private static let markerFileName = ".extracted_v1"

    static func extractIfNeeded(epubURL: URL, bookId: UUID) throws -> URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let cacheDir = caches
            .appendingPathComponent("EPUBCache", isDirectory: true)
            .appendingPathComponent(bookId.uuidString, isDirectory: true)
        let markerURL = cacheDir.appendingPathComponent(markerFileName)

        if FileManager.default.fileExists(atPath: markerURL.path) {
            return cacheDir
        }

        if FileManager.default.fileExists(atPath: cacheDir.path) {
            try? FileManager.default.removeItem(at: cacheDir)
        }
        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)

        guard let data = try? Data(contentsOf: epubURL, options: .mappedIfSafe),
              data.count >= 22 else {
            throw EPUBExtractionError.unreadableArchive
        }

        try data.withUnsafeBytes { rawBuffer in
            let bytes = rawBuffer.bindMemory(to: UInt8.self)
            guard let eocdOffset = findEOCD(in: bytes) else {
                throw EPUBExtractionError.invalidZipStructure
            }

            let entryCount = Int(readUInt16(bytes, at: eocdOffset + 10))
            let cdSize = Int(readUInt32(bytes, at: eocdOffset + 12))
            let cdOffset = Int(readUInt32(bytes, at: eocdOffset + 16))

            guard cdOffset >= 0, cdSize >= 0, cdOffset + cdSize <= bytes.count else {
                throw EPUBExtractionError.invalidZipStructure
            }

            var cursor = cdOffset
            var processed = 0

            while cursor + 46 <= cdOffset + cdSize && processed < entryCount {
                guard bytes[cursor] == 0x50,
                      bytes[cursor + 1] == 0x4B,
                      bytes[cursor + 2] == 0x01,
                      bytes[cursor + 3] == 0x02 else {
                    break
                }

                let compressionMethod = readUInt16(bytes, at: cursor + 10)
                let compressedSize = Int(readUInt32(bytes, at: cursor + 20))
                let uncompressedSize = Int(readUInt32(bytes, at: cursor + 24))
                let fileNameLen = Int(readUInt16(bytes, at: cursor + 28))
                let extraLen = Int(readUInt16(bytes, at: cursor + 30))
                let commentLen = Int(readUInt16(bytes, at: cursor + 32))
                let localHeaderOffset = Int(readUInt32(bytes, at: cursor + 42))

                let nameStart = cursor + 46
                let nameEnd = nameStart + fileNameLen
                guard nameEnd <= bytes.count else {
                    throw EPUBExtractionError.invalidZipStructure
                }

                let nameSlice = data.subdata(in: nameStart..<nameEnd)
                let rawName = String(data: nameSlice, encoding: .utf8)
                    ?? String(data: nameSlice, encoding: .isoLatin1)
                    ?? ""

                cursor = nameEnd + extraLen + commentLen
                processed += 1

                let isDirectory = rawName.hasSuffix("/") || rawName.hasSuffix("\\")
                guard !isDirectory, let destURL = safeDestinationURL(for: rawName, inside: cacheDir) else {
                    continue
                }

                guard localHeaderOffset >= 0,
                      localHeaderOffset + 30 <= bytes.count,
                      bytes[localHeaderOffset] == 0x50,
                      bytes[localHeaderOffset + 1] == 0x4B,
                      bytes[localHeaderOffset + 2] == 0x03,
                      bytes[localHeaderOffset + 3] == 0x04 else {
                    continue
                }

                let localNameLen = Int(readUInt16(bytes, at: localHeaderOffset + 26))
                let localExtraLen = Int(readUInt16(bytes, at: localHeaderOffset + 28))
                let payloadStart = localHeaderOffset + 30 + localNameLen + localExtraLen
                let payloadEnd = payloadStart + compressedSize

                guard payloadStart >= 0, payloadEnd <= bytes.count, payloadStart <= payloadEnd else {
                    throw EPUBExtractionError.invalidZipStructure
                }

                let compressedPayload = data.subdata(in: payloadStart..<payloadEnd)
                let outputData: Data

                if compressionMethod == 0 {
                    outputData = compressedPayload
                } else if compressionMethod == 8 {
                    if uncompressedSize == 0 || compressedPayload.isEmpty {
                        outputData = Data()
                    } else {
                        outputData = try decompressDeflate(compressedPayload)
                    }
                } else {
                    throw EPUBExtractionError.unsupportedCompression(compressionMethod)
                }

                let parentDir = destURL.deletingLastPathComponent()
                if !FileManager.default.fileExists(atPath: parentDir.path) {
                    try FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)
                }
                try outputData.write(to: destURL, options: .atomic)
            }
        }

        try Data("ok".utf8).write(to: markerURL, options: .atomic)
        return cacheDir
    }

    private static func decompressDeflate(_ payload: Data) throws -> Data {
        do {
            return try (payload as NSData).decompressed(using: .zlib) as Data
        } catch {
            if payload.count > 6 && payload.first == 0x78 {
                let stripped = payload.subdata(in: 2..<(payload.count - 4))
                if let retried = try? (stripped as NSData).decompressed(using: .zlib) as Data {
                    return retried
                }
            }
            throw EPUBExtractionError.decompressionFailed
        }
    }

    private static func findEOCD(in bytes: UnsafeBufferPointer<UInt8>) -> Int? {
        let minOffset = max(0, bytes.count - 65557)
        var idx = bytes.count - 22
        while idx >= minOffset {
            if bytes[idx] == 0x50,
               bytes[idx + 1] == 0x4B,
               bytes[idx + 2] == 0x05,
               bytes[idx + 3] == 0x06 {
                return idx
            }
            idx -= 1
        }
        return nil
    }

    private static func safeDestinationURL(for rawName: String, inside root: URL) -> URL? {
        let components = rawName
            .replacingOccurrences(of: "\\", with: "/")
            .split(separator: "/")
            .map(String.init)
            .filter { !$0.isEmpty && $0 != "." && $0 != ".." }

        guard !components.isEmpty else { return nil }
        var url = root
        for comp in components {
            url.appendPathComponent(comp)
        }
        return url
    }

    private static func readUInt16(_ bytes: UnsafeBufferPointer<UInt8>, at offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private static func readUInt32(_ bytes: UnsafeBufferPointer<UInt8>, at offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }
}
