import Foundation

/// Lightweight pure-Swift PalmDB / PalmDOC (non-DRM MOBI & PRC) text extractor.
struct MOBITextExtractor {
    static func extractPlainText(from url: URL) -> String? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              data.count >= 80 else {
            return nil
        }

        return data.withUnsafeBytes { rawBuf -> String? in
            let bytes = rawBuf.bindMemory(to: UInt8.self)
            let recordCount = Int(readUInt16BE(bytes, at: 76))
            guard recordCount >= 2, 78 + recordCount * 8 <= bytes.count else {
                return nil
            }

            var offsets: [Int] = []
            offsets.reserveCapacity(recordCount)
            for i in 0..<recordCount {
                let off = Int(readUInt32BE(bytes, at: 78 + i * 8))
                offsets.append(off)
            }

            let rec0Start = offsets[0]
            let rec0End = offsets[1]
            guard rec0Start >= 0, rec0End > rec0Start + 16, rec0End <= bytes.count else {
                return nil
            }

            let compression = readUInt16BE(bytes, at: rec0Start)
            let textRecordCount = Int(readUInt16BE(bytes, at: rec0Start + 8))
            let encryptionType = readUInt16BE(bytes, at: rec0Start + 12)

            // Bail cleanly on encrypted/DRM or unsupported HuffCDic MOBI
            guard encryptionType == 0, compression == 1 || compression == 2 else {
                return nil
            }

            let maxRec = min(1 + textRecordCount, offsets.count)
            guard maxRec > 1 else { return nil }

            var assembled = Data()
            for r in 1..<maxRec {
                let start = offsets[r]
                let end = (r + 1 < offsets.count) ? offsets[r + 1] : bytes.count
                guard start >= 0, end > start, end <= bytes.count else { continue }
                let slice = data.subdata(in: start..<end)
                if compression == 1 {
                    assembled.append(slice)
                } else {
                    assembled.append(decompressPalmDOC(slice))
                }
            }

            guard !assembled.isEmpty else { return nil }
            let rawText = TextBookParser.decodeAndCleanText(data: assembled)
            let stripped = stripMOBIHTML(rawText)
            return stripped.isEmpty ? nil : stripped
        }
    }

    private static func decompressPalmDOC(_ input: Data) -> Data {
        var out = Data()
        out.reserveCapacity(input.count * 2)
        let bytes = [UInt8](input)
        var i = 0

        while i < bytes.count {
            let c = bytes[i]
            i += 1
            if c == 0 {
                out.append(0)
            } else if c <= 8 {
                let count = Int(c)
                let end = min(i + count, bytes.count)
                if i < end {
                    out.append(contentsOf: bytes[i..<end])
                }
                i = end
            } else if c <= 0x7F {
                out.append(c)
            } else if c >= 0xC0 {
                out.append(0x20)
                out.append(c ^ 0x80)
            } else {
                guard i < bytes.count else { break }
                let next = bytes[i]
                i += 1
                let combined = (Int(c) << 8) | Int(next)
                let distance = (combined >> 3) & 0x07FF
                let length = (combined & 0x07) + 3
                guard distance > 0, distance <= out.count else { continue }
                for _ in 0..<length {
                    let srcIdx = out.count - distance
                    if srcIdx >= 0 && srcIdx < out.count {
                        out.append(out[srcIdx])
                    }
                }
            }
        }
        return out
    }

    private static func stripMOBIHTML(_ html: String) -> String {
        var text = html
        text = text.replacingOccurrences(of: "<mbp:pagebreak[^>]*>", with: "\n\n", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "</p>", with: "\n\n", options: .caseInsensitive)
        text = text.replacingOccurrences(of: "</h[1-6]>", with: "\n\n", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        return text
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func readUInt16BE(_ bytes: UnsafeBufferPointer<UInt8>, at offset: Int) -> UInt16 {
        (UInt16(bytes[offset]) << 8) | UInt16(bytes[offset + 1])
    }

    private static func readUInt32BE(_ bytes: UnsafeBufferPointer<UInt8>, at offset: Int) -> UInt32 {
        (UInt32(bytes[offset]) << 24)
            | (UInt32(bytes[offset + 1]) << 16)
            | (UInt32(bytes[offset + 2]) << 8)
            | UInt32(bytes[offset + 3])
    }
}
