import XCTest
@testable import HexpadKit

/// Unit tests for the call-tip API: `FunctionSignature` (its
/// `displayText`) and `CompletionDefinitions.overloads(for:language:)`.
final class CallTipDefinitionsTests: XCTestCase {

    // MARK: - displayText

    func testDisplayTextFormatsPartsAndOmitsNil() {
        let signature = FunctionSignature(
            name: "foo",
            returnType: "Int",
            parameters: ["x: Int", "y: Int"],
            description: "Adds")
        XCTAssertEqual(signature.displayText, "Int foo(x: Int, y: Int) Adds")

        // nil returnType and nil description, no parameters.
        let minimal = FunctionSignature(name: "foo")
        XCTAssertEqual(minimal.displayText, "foo()")
    }

    // MARK: - overloads lookup

    func testOverloadsLookupIsCaseInsensitivePerLanguage() {
        // Uppercase query resolves to the same overloads as lowercase.
        let upperSwift = CompletionDefinitions.overloads(for: "PRINT", language: .swift)
        let lowerSwift = CompletionDefinitions.overloads(for: "print", language: .swift)
        XCTAssertFalse(upperSwift.isEmpty)
        XCTAssertEqual(upperSwift, lowerSwift)

        // Same case-insensitive behavior in Python.
        let upperPython = CompletionDefinitions.overloads(for: "PRINT", language: .python)
        let lowerPython = CompletionDefinitions.overloads(for: "print", language: .python)
        XCTAssertFalse(upperPython.isEmpty)
        XCTAssertEqual(upperPython, lowerPython)

        // `.plain` has no signature table.
        XCTAssertTrue(CompletionDefinitions.overloads(for: "print", language: .plain).isEmpty)
        // Unknown names return no overloads.
        XCTAssertTrue(CompletionDefinitions.overloads(for: "definitelyNotAFunction", language: .swift).isEmpty)
    }

    // MARK: - known overloads carry parameters and descriptions

    func testKnownOverloadsHaveParametersAndDescriptions() {
        let swiftPrint = CompletionDefinitions.overloads(for: "print", language: .swift)
        XCTAssertGreaterThanOrEqual(swiftPrint.count, 2)
        for signature in swiftPrint {
            XCTAssertFalse(signature.parameters.isEmpty,
                            "expected non-empty parameters for \(signature.name)")
            let description = signature.description ?? ""
            XCTAssertFalse(description.isEmpty,
                            "expected non-empty description for \(signature.name)")
        }

        let cPrintf = CompletionDefinitions.overloads(for: "printf", language: .cLanguage)
        XCTAssertFalse(cPrintf.isEmpty)
        let hasFormatParameter = cPrintf.contains { $0.parameters.contains("format") }
        XCTAssertTrue(hasFormatParameter)
    }
}
