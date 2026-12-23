import XCTest
@testable import HexpadKit

extension AdditionalLanguageTests {

    func testEscapeSequenceANSIFixtureTokenizes() throws {
        try assertTokenizes("""
        # note
        H "hi" 42
        """,
        language: .escapeSequenceANSI,
        keyword: "H",
        commentPrefix: "#")
    }

    func testForthFixtureTokenizes() throws {
        try assertTokenizes("""
        \\ note
        dup
        "hi" 42
        """,
        language: .forth,
        keyword: "dup",
        commentPrefix: "\\")
    }

    func testFreebasicFixtureTokenizes() throws {
        try assertTokenizes("""
        ' note
        Dim count
        If count > 42 Then
          Print "hi"
        EndIf
        """,
        language: .freebasic,
        keyword: "Dim",
        commentPrefix: "'")
    }

    func testGDScriptFixtureTokenizes() throws {
        try assertTokenizes("""
        # note
        func test(count):
          if count > 42:
            print("hi")
        """,
        language: .gdscript,
        keyword: "func",
        commentPrefix: "#")
    }

    func testGui4CliFixtureTokenizes() throws {
        try assertTokenizes("""
        // note
        window test
          button "hi"
          xpos 42
        """,
        language: .gui4cli,
        keyword: "window",
        commentPrefix: "//")
    }

    func testHollywoodFixtureTokenizes() throws {
        try assertTokenizes("""
        // note
        If count > 42 Then
          Print("hi")
        EndIf
        """,
        language: .hollywood,
        keyword: "If",
        commentPrefix: "//")
    }

    func testInnoSetupFixtureTokenizes() throws {
        try assertTokenizes("""
        ; note
        [Setup]
        AppName = "hi"
        Version = 42
        """,
        language: .innosetup,
        keyword: "Setup",
        commentPrefix: ";")
    }

    func testIntelHEXFixtureTokenizes() throws {
        try assertTokenizes("""
        ; note
        :00000001FF
        "hi"
        42
        """,
        language: .intelhex,
        keyword: ":00000001FF",
        commentPrefix: ";")
    }

    func testJSON5FixtureTokenizes() throws {
        try assertTokenizes("""
        // note
        true: "hi"
        count: 42,
        """,
        language: .json5,
        keyword: "true",
        commentPrefix: "//")
    }

    func testJSPFixtureTokenizes() throws {
        try assertTokenizes("""
        // note
        page import
        String name = "hi"
        int count = 42
        """,
        language: .jsp,
        keyword: "page",
        commentPrefix: "//")
    }

    func testKIXtartFixtureTokenizes() throws {
        try assertTokenizes("""
        ; note
        If count > 42
          "hi"
        EndIf
        """,
        language: .kixtart,
        keyword: "If",
        commentPrefix: ";")
    }

    func testMMIXALFixtureTokenizes() throws {
        try assertTokenizes("""
        % note
        ADD $1, "hi", 42
        """,
        language: .mmixal,
        keyword: "ADD",
        commentPrefix: "%")
    }

    func testMSDOSStyleFixtureTokenizes() throws {
        try assertTokenizes("""
        ; note
        ═
        "hi" 42
        """,
        language: .msdosstyle,
        keyword: "═",
        commentPrefix: ";")
    }
}
