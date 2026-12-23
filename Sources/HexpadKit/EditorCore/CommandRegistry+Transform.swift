import Foundation

extension CommandRegistry {
    static func transformToolCommands() -> [EditorCommand] {
        transformEncodingCommands() + transformHexCommands()
    }

    static func transformEncodingCommands() -> [EditorCommand] {
        [
            EditorCommand(
                identifier: "transform-base64-encode",
                title: "Base64 Encode",
                execute: { TransformCommandOps.apply(TransformKit.base64Encode, text: $0, selection: $1) },
                applicability: { _ in true }
            ),
            EditorCommand(
                identifier: "transform-base64-decode",
                title: "Base64 Decode",
                execute: { TransformCommandOps.apply(TransformKit.base64Decode, text: $0, selection: $1) },
                applicability: { _ in true }
            ),
            EditorCommand(
                identifier: "transform-url-encode",
                title: "URL Encode",
                execute: { TransformCommandOps.apply(TransformKit.urlEncode, text: $0, selection: $1) },
                applicability: { _ in true }
            ),
            EditorCommand(
                identifier: "transform-url-decode",
                title: "URL Decode",
                execute: { TransformCommandOps.apply(TransformKit.urlDecode, text: $0, selection: $1) },
                applicability: { _ in true }
            )
        ]
    }

    static func transformHexCommands() -> [EditorCommand] {
        [
            EditorCommand(
                identifier: "transform-ascii-to-hex",
                title: "ASCII to Hex",
                execute: { TransformCommandOps.apply(TransformKit.asciiToHex, text: $0, selection: $1) },
                applicability: { _ in true }
            ),
            EditorCommand(
                identifier: "transform-hex-to-ascii",
                title: "Hex to ASCII",
                execute: { TransformCommandOps.apply(TransformKit.hexToAscii, text: $0, selection: $1) },
                applicability: { _ in true }
            )
        ]
    }
}
