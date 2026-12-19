import Foundation

/// Encoding detective for detecting file encoding from raw bytes
public final class EncodingDetective {

    /// Notepad++-style "Character sets" menu table: groups in menu order, each
    /// holding the encodings that group exposes. Titles are used both as the
    /// menu item names and as the canonical names resolved by `nsEncoding(from:)`.
    public static let characterSets: [(group: String, charsets: [(title: String, rawValue: UInt)])] = [
        ("Western European", [
            ("ISO 8859-1", String.Encoding.isoLatin1.rawValue),
            ("ISO 8859-15", 2147484175),
            ("Windows-1252", String.Encoding.windowsCP1252.rawValue),
            ("OEM 437", 2147484672),
            ("OEM 850", 2147484688),
            ("OEM 860", 2147484693),
            ("OEM 861", 2147484694),
            ("OEM 862", 2147484695),
            ("OEM 863", 2147484696),
            ("OEM 865", 2147484698)
        ]),
        ("Central European", [
            ("ISO 8859-2", String.Encoding.isoLatin2.rawValue),
            ("OEM 852", 2147484690),
            ("Windows-1250", String.Encoding.windowsCP1250.rawValue)
        ]),
        ("Baltic", [
            ("ISO 8859-4", 2147484164),
            ("ISO 8859-13", 2147484173),
            ("OEM 775", 2147484678),
            ("Windows-1257", 2147484935)
        ]),
        ("Cyrillic", [
            ("ISO 8859-5", 2147484165),
            ("KOI8-R", 2147486210),
            ("KOI8-U", 2147486216),
            ("OEM 855", 2147484691),
            ("OEM 866", 2147484699),
            ("Windows-1251", String.Encoding.windowsCP1251.rawValue)
        ]),
        ("Greek", [
            ("ISO 8859-7", 2147484167),
            ("OEM 737", 2147484677),
            ("OEM 869", 2147484700),
            ("Windows-1253", String.Encoding.windowsCP1253.rawValue)
        ]),
        ("Turkish", [
            ("ISO 8859-9", 2147484169),
            ("ISO 8859-3", 2147484163),
            ("OEM 857", 2147484692),
            ("Windows-1254", String.Encoding.windowsCP1254.rawValue)
        ]),
        ("Hebrew", [
            ("ISO 8859-8", 2147484168),
            ("OEM 862", 2147484695),
            ("Windows-1255", 2147484933)
        ]),
        ("Arabic", [
            ("ISO 8859-6", 2147484166),
            ("Windows-1256", 2147484934)
        ]),
        ("North European", [
            ("OEM 861", 2147484694),
            ("OEM 865", 2147484698)
        ]),
        ("Vietnamese", [
            ("Windows-1258", 2147484936)
        ]),
        ("Thai", [
            ("TIS-620", 2147484701)
        ]),
        ("Japanese", [
            ("Shift-JIS", String.Encoding.shiftJIS.rawValue),
            ("Shift-JIS X0213", 2147486209)
        ]),
        ("Korean", [
            ("Windows 949", 2147484706),
            ("EUC-KR", 2147486016)
        ]),
        ("Chinese", [
            ("Big5", 2147486211),
            ("GB2312", 2147486000),
            ("GBK", 2147484705),
            ("GB18030", 2147485234)
        ])
    ]

    /// Detect the encoding of raw data
    public static func detect(_ data: Data) -> String {
        guard data.count > 2 else {
            return "UTF-8"
        }

        // Check for BOM
        if let bom = detectBOM(of: data) {
            return bom
        }

        // No BOM: fall back to a UTF-16 null-byte density heuristic
        if likelyUTF16WithoutBOM(data) {
            return "UTF-16"
        }

        // Try strict UTF-8 first
        if isValidUTF8(data) {
            return "UTF-8"
        }

        // Strict UTF-8 failed; look for high-byte patterns typical of CP1252/Latin-1
        if isPossiblyCP1252(data) {
            return "Windows-1252"
        }

        // Fallback: assume UTF-8 (may have replacement characters)
        return "UTF-8"
    }

    // MARK: - BOM detection

    /// Detects a byte order mark at the start of `data`.
    /// Returns the encoding name of the detected BOM (e.g. "UTF-8", "UTF-16LE"),
    /// or nil when no BOM is present.
    public static func detectBOM(of data: Data) -> String? {
        if data.count >= 4 && data.prefix(4) == Data([0x00, 0x00, 0xFE, 0xFF]) {
            return "UTF-32BE"
        }
        if data.count >= 4 && data.prefix(4) == Data([0xFF, 0xFE, 0x00, 0x00]) {
            return "UTF-32LE"
        }
        if data.count >= 2 && data.prefix(2) == Data([0xFE, 0xFF]) {
            return "UTF-16BE"
        }
        if data.count >= 2 && data.prefix(2) == Data([0xFF, 0xFE]) {
            return "UTF-16LE"
        }
        if data.count >= 3 && data.prefix(3) == Data([0xEF, 0xBB, 0xBF]) {
            return "UTF-8"
        }
        return nil
    }

    /// Returns true when `data` begins with a UTF-8 byte order mark.
    public static func hasUTF8BOM(_ data: Data) -> Bool {
        data.count >= 3 && data.prefix(3) == Data([0xEF, 0xBB, 0xBF])
    }

    /// Returns true when `data` begins with a UTF-16 little-endian byte order mark.
    public static func hasUTF16LEBOM(_ data: Data) -> Bool {
        data.count >= 2 && data.prefix(2) == Data([0xFF, 0xFE])
    }

    /// Returns true when `data` begins with a UTF-16 big-endian byte order mark.
    public static func hasUTF16BEBOM(_ data: Data) -> Bool {
        data.count >= 2 && data.prefix(2) == Data([0xFE, 0xFF])
    }

    // MARK: - BOM stripping

    /// The byte order mark `encoding` should be written with, or nil when the
    /// encoding is BOM-less or is a native-order name (`"UTF-16"`, `"UTF-32"`)
    /// whose Foundation encoder already emits one.
    ///
    /// Used by `DocumentModel` to re-emit the BOM of a file that was opened
    /// with one: the editor buffer never contains a BOM, because it is
    /// stripped during decode.
    public static func bomBytes(for encoding: String) -> Data? {
        switch normalizedName(encoding) {
        case "UTF8": return Data([0xEF, 0xBB, 0xBF])
        case "UTF16LE": return Data([0xFF, 0xFE])
        case "UTF16BE": return Data([0xFE, 0xFF])
        case "UTF32LE": return Data([0xFF, 0xFE, 0x00, 0x00])
        case "UTF32BE": return Data([0x00, 0x00, 0xFE, 0xFF])
        default: return nil
        }
    }

    /// Decodes raw file bytes the way the editor should see them: a leading
    /// BOM is removed so the buffer starts at the first real character, then
    /// the remaining bytes are decoded with `encoding`.
    ///
    /// Returns nil when the bytes are not valid for `encoding`.
    public static func decodeForEditing(_ data: Data, as encoding: String) -> String? {
        let body = strippingBOM(from: data)
        let nsEncoding = String.Encoding(rawValue: nsEncoding(from: encoding))
        return String(data: body, encoding: nsEncoding)
    }

    /// Removes a leading byte order mark from `data`, returning the cleaned bytes.
    /// Returns the original data when no BOM is present.
    public static func strippingBOM(from data: Data) -> Data {
        guard let bom = detectBOM(of: data) else { return data }
        let bytes = Array(data)
        var start = 0
        switch bom {
        case "UTF-8":
            start = 3
        case "UTF-16LE", "UTF-16BE":
            start = 2
        case "UTF-32LE", "UTF-32BE":
            start = 4
        default:
            return data
        }
        var stripped = [UInt8]()
        var index = start
        while index < bytes.count {
            stripped.append(bytes[index])
            index += 1
        }
        return Data(stripped)
    }

    // MARK: - Encoding heuristics

    /// Strictly validates `data` as UTF-8 (rejects overlong encodings, surrogates, and code points above U+10FFFF).
    public static func isValidUTF8(_ data: Data) -> Bool {
        let bytes = Array(data)
        var index = 0
        while index < bytes.count {
            var lowerBound: UInt8 = 0x80
            var upperBound: UInt8 = 0xBF
            guard let length = sequenceLength(for: bytes[index],
                                              lowerBound: &lowerBound,
                                              upperBound: &upperBound) else {
                return false
            }
            let endIndex = index + 1 + length
            if endIndex > bytes.count { return false }
            if !continuationBytesAreValid(bytes,
                                          from: index + 1,
                                          length: length,
                                          lowerBound: lowerBound,
                                          upperBound: upperBound) {
                return false
            }
            index = endIndex
        }
        return true
    }

    /// Number of continuation bytes a UTF-8 sequence starting with `first`
    /// needs, or nil for an invalid lead byte. Tightens the legal range of the
    /// first continuation byte for leads that could encode overlong forms,
    /// surrogates or code points above U+10FFFF.
    private static func sequenceLength(for first: UInt8,
                                       lowerBound: inout UInt8,
                                       upperBound: inout UInt8) -> Int? {
        switch first {
        case 0x00...0x7F:
            return 0
        case 0xC2...0xDF:
            return 1
        case 0xE0:
            lowerBound = 0xA0
            return 2
        case 0xE1...0xEC, 0xEE...0xEF:
            return 2
        case 0xED:
            upperBound = 0x9F
            return 2
        case 0xF0:
            lowerBound = 0x90
            return 3
        case 0xF1...0xF3:
            return 3
        case 0xF4:
            upperBound = 0x8F
            return 3
        default:
            // 0x80...0xC1 are continuation bytes or overlong leads; 0xF5... are invalid.
            return nil
        }
    }

    /// Checks the `length` continuation bytes starting at `start` against the
    /// standard 0x80...0xBF range, with `lowerBound`/`upperBound` narrowing the
    /// first one when the lead byte requires it.
    private static func continuationBytesAreValid(_ bytes: [UInt8],
                                                  from start: Int,
                                                  length: Int,
                                                  lowerBound: UInt8,
                                                  upperBound: UInt8) -> Bool {
        guard length > 0 else { return true }
        let firstContinuation = bytes[start]
        if firstContinuation < lowerBound || firstContinuation > upperBound { return false }
        var offset = 2
        while offset <= length {
            let continuation = bytes[start + offset - 1]
            if continuation < 0x80 || continuation > 0xBF { return false }
            offset += 1
        }
        return true
    }

    /// Heuristic: returns true when strict UTF-8 validation failed but the data
    /// contains high-byte patterns (0x80...0xFF) typical of single-byte legacy
    /// encodings such as Windows-1252 / Latin-1.
    public static func isPossiblyCP1252(_ data: Data) -> Bool {
        guard !isValidUTF8(data) else { return false }
        return Array(data).contains { $0 >= 0x80 }
    }

    /// Heuristic: returns true when null-byte density in the leading bytes
    /// suggests UTF-16 encoding without a BOM.
    public static func likelyUTF16WithoutBOM(_ data: Data) -> Bool {
        let sampleCount = min(data.count, 64)
        guard sampleCount >= 4 else { return false }
        var nulls = 0
        var total = 0
        for byte in data {
            if total >= sampleCount { break }
            if byte == 0 { nulls += 1 }
            total += 1
        }
        guard total > 0 else { return false }
        // UTF-16 encodes each ASCII character as two bytes (char + NUL for LE, NUL + char for BE),
        // so roughly half of the sampled bytes are null terminators.
        return nulls * 4 > total
    }
}
