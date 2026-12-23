import XCTest
@testable import HexpadKit

extension AdditionalLanguageTests {

    func testActionScriptFixtureTokenizes() throws {
        try assertTokenizes("""
        // note
        package demo {
            public var count: int = 42;
            return "hi";
        }
        """,
        language: .actionscript,
        keyword: "package",
        commentPrefix: "//")
    }

    func testASN1FixtureTokenizes() throws {
        try assertTokenizes("""
        -- note
        Demo DEFINITIONS ::= BEGIN
          Seq ::= SEQUENCE {
            name PrintableString,
            count INTEGER
          }
          label UTF8String ::= "hi"
          value INTEGER ::= 42
        END
        """,
        language: .asn1,
        keyword: "SEQUENCE",
        commentPrefix: "--")
    }

    func testASPFixtureTokenizes() throws {
        try assertTokenizes("""
        ' note
        Dim count
        If count > 42 Then
          Response.Write("hi")
        End If
        """,
        language: .asp,
        keyword: "Dim",
        commentPrefix: "'")
    }

    func testAssemblyFixtureTokenizes() throws {
        try assertTokenizes("""
        ; note
        section .data
          msg db "hi"
          count equ 42
          mov eax, count
        """,
        language: .assembly,
        keyword: "mov",
        commentPrefix: ";")
    }

    func testAutoItFixtureTokenizes() throws {
        try assertTokenizes("""
        ; note
        If count > 42 Then
          MsgBox(0, "", "hi")
        EndIf
        """,
        language: .autoit,
        keyword: "If",
        commentPrefix: ";")
    }

    func testAviSynthFixtureTokenizes() throws {
        try assertTokenizes("""
        # note
        function test(clip c) {
          return 42
        }
        x = "hi"
        """,
        language: .avisynth,
        keyword: "function",
        commentPrefix: "#")
    }

    func testBaanCFixtureTokenizes() throws {
        try assertTokenizes("""
        | note
        function test(long count) {
          if count > 42 then
            return "hi"
          endif
        }
        """,
        language: .baanc,
        keyword: "if",
        commentPrefix: "|")
    }

    func testBlitzbasicFixtureTokenizes() throws {
        try assertTokenizes("""
        ; note
        Function Demo()
          If count > 42 Then
            Return "hi"
          EndIf
        End Function
        """,
        language: .blitzbasic,
        keyword: "If",
        commentPrefix: ";")
    }

    func testCOBOLFixtureTokenizes() throws {
        try assertTokenizes("""
        * note
        IDENTIFICATION DIVISION.
        PROGRAM-ID. Demo.
        DATA DIVISION.
        WORKING-STORAGE SECTION.
        01 count PIC 9(2) VALUE 42.
        PROCEDURE DIVISION.
            DISPLAY "hi".
        """,
        language: .cobol,
        keyword: "DISPLAY",
        commentPrefix: "*")
    }

    func testCSoundFixtureTokenizes() throws {
        try assertTokenizes("""
        ; note
        instr 1
          if count > 42 then
            outs "hi"
          endif
        endin
        """,
        language: .csound,
        keyword: "instr",
        commentPrefix: ";")
    }

    func testCoffeeScriptFixtureTokenizes() throws {
        try assertTokenizes("""
        # note
        if count > 42 then
          console.log "hi"
        """,
        language: .coffeescript,
        keyword: "if",
        commentPrefix: "#")
    }

    func testESCRIPTFixtureTokenizes() throws {
        try assertTokenizes("""
        // note
        if count > 42
          print "hi"
        endif
        """,
        language: .escript,
        keyword: "if",
        commentPrefix: "//")
    }

    func testErrorListFixtureTokenizes() throws {
        try assertTokenizes("""
        // note
        error: expected "hi" at 42
        """,
        language: .errorlist,
        keyword: "error",
        commentPrefix: "//")
    }
}
