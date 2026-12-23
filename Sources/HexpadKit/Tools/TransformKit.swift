import Foundation

/// Pure text transforms behind the Tools > Transform commands.
///
/// Each function either returns the transformed text or `nil` when the input
/// is not valid for that transform, so command callers can leave the document
/// unchanged on failure.
public enum TransformKit {

    // MARK: - Base64

    /// Encodes the UTF-8 bytes of `input` as base64.
    public static func base64Encode(_ input: String) -> String? {
        Data(input.utf8).base64EncodedString()
    }

    /// Decodes base64 `input` into a UTF-8 string.
    ///
    /// Returns `nil` when `input` is not valid base64 or the decoded bytes are
    /// not valid UTF-8.
    public static func base64Decode(_ input: String) -> String? {
        guard let data = Data(base64Encoded: input) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    // MARK: - URL

    /// Percent-encodes `input` as an RFC 3986 query value.
    ///
    /// Only the unreserved characters `A-Z a-z 0-9 - . _ ~` stay as-is;
    /// everything else becomes a UTF-8 percent sequence. A space encodes as
    /// `%20`, not `+`.
    public static func urlEncode(_ input: String) -> String? {
        input.addingPercentEncoding(withAllowedCharacters: urlQueryAllowed)
    }

    /// Decodes percent escapes in `input`.
    ///
    /// Returns `nil` when a percent sequence is malformed or the decoded bytes
    /// are not valid UTF-8. A literal `+` is left alone: this decodes RFC 3986
    /// escapes, not form data.
    public static func urlDecode(_ input: String) -> String? {
        input.removingPercentEncoding
    }

    // MARK: - ASCII/Hex

    /// Formats the UTF-8 bytes of `input` as lowercase hexadecimal without
    /// separators.
    public static func asciiToHex(_ input: String) -> String? {
        input.utf8.map { String(format: "%02x", $0) }.joined()
    }

    /// Parses hexadecimal `input` back into a UTF-8 string.
    ///
    /// Whitespace and punctuation separators are ignored, so `"48 65 6c 6c 6f"`,
    /// `"48:65:6c:6c:6f"` and `"48656c6c6f"` all decode to `"Hello"`. Returns
    /// `nil` for an odd number of hex digits, a non-hex letter or digit, or
    /// bytes that are not valid UTF-8.
    public static func hexToAscii(_ input: String) -> String? {
        var nibbles: [UInt8] = []
        for scalar in input.unicodeScalars {
            if let nibble = hexNibble(scalar) {
                nibbles.append(nibble)
            } else if !isHexSeparator(scalar) {
                return nil
            }
        }
        guard nibbles.count.isMultiple(of: 2) else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(nibbles.count / 2)
        var index = 0
        while index < nibbles.count {
            bytes.append(nibbles[index] << 4 | nibbles[index + 1])
            index += 2
        }
        return String(bytes: bytes, encoding: .utf8)
    }

    // MARK: - Helpers

    /// The RFC 3986 unreserved characters (section 2.3).
    private static let urlQueryAllowed: CharacterSet = {
        var allowed = CharacterSet()
        allowed.insert(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return allowed
    }()

    private static func hexNibble(_ scalar: Unicode.Scalar) -> UInt8? {
        switch scalar {
        case "0"..."9": return UInt8(scalar.value - 0x30)
        case "a"..."f": return UInt8(scalar.value - 0x61 + 10)
        case "A"..."F": return UInt8(scalar.value - 0x41 + 10)
        default: return nil
        }
    }

    /// Whitespace and punctuation separate hex pairs; anything else is an error.
    private static func isHexSeparator(_ scalar: Unicode.Scalar) -> Bool {
        CharacterSet.whitespacesAndNewlines.contains(scalar)
            || !CharacterSet.alphanumerics.contains(scalar)
    }
}
