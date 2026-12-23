import XCTest
@testable import HexpadKit

extension AdditionalLanguageTests {

    func testMSSQLFixtureTokenizes() throws {
        try assertTokenizes("""
        -- note
        SELECT name FROM t WHERE id = 42 AND label = 'hi'
        """,
        language: .mssql,
        keyword: "SELECT",
        commentPrefix: "--")
    }

    func testNSISFixtureTokenizes() throws {
        try assertTokenizes("""
        # note
        Section test
          MessageBox "hi"
          IntOp 42
        SectionEnd
        """,
        language: .nsis,
        keyword: "Section",
        commentPrefix: "#")
    }

    func testNncrontabFixtureTokenizes() throws {
        try assertTokenizes("""
        # note
        MAILTO = "hi"
        SHELL = 42
        """,
        language: .nncrontab,
        keyword: "MAILTO",
        commentPrefix: "#")
    }

    func testOScriptFixtureTokenizes() throws {
        try assertTokenizes("""
        // note
        Function test
          If count > 42
            Object value = "hi"
          EndIf
        End
        """,
        language: .oscript,
        keyword: "Function",
        commentPrefix: "//")
    }

    func testPurebasicFixtureTokenizes() throws {
        try assertTokenizes("""
        ; note
        Procedure test
          If count > 42
            Print "hi"
          EndIf
        EndProcedure
        """,
        language: .purebasic,
        keyword: "Procedure",
        commentPrefix: ";")
    }

    func testPostScriptFixtureTokenizes() throws {
        try assertTokenizes("""
        % note
        dup 42 def
        "hi"
        """,
        language: .postscript,
        keyword: "dup",
        commentPrefix: "%")
    }

    func testREBOLFixtureTokenizes() throws {
        try assertTokenizes("""
        ; note
        if count > 42 [print "hi"]
        """,
        language: .rebol,
        keyword: "if",
        commentPrefix: ";")
    }

    func testRakuFixtureTokenizes() throws {
        try assertTokenizes("""
        # note
        sub test
          if count > 42
            say "hi"
        """,
        language: .raku,
        keyword: "sub",
        commentPrefix: "#")
    }

    func testRegistryFixtureTokenizes() throws {
        try assertTokenizes("""
        ; note
        REGEDIT4
        "hi" = dword:42
        """,
        language: .registry,
        keyword: "REGEDIT4",
        commentPrefix: ";")
    }

    func testResourceFileFixtureTokenizes() throws {
        try assertTokenizes("""
        // note
        MENU test
          MENUITEM "hi"
          CAPTION 42
        """,
        language: .resourcefile,
        keyword: "MENU",
        commentPrefix: "//")
    }

    func testSRecordFixtureTokenizes() throws {
        try assertTokenizes("""
        ; note
        S0
        "hi" 42
        """,
        language: .srecord,
        keyword: "S0",
        commentPrefix: ";")
    }

    func testSASFixtureTokenizes() throws {
        try assertTokenizes("""
        // note
        data test
          if count > 42 then
            put "hi"
          run
        """,
        language: .sas,
        keyword: "data",
        commentPrefix: "//")
    }

    func testSmalltalkFixtureTokenizes() throws {
        try assertTokenizes("""
        // note
        self test
          ifTrue count > 42
          display "hi"
        """,
        language: .smalltalk,
        keyword: "self",
        commentPrefix: "//")
    }
}
