import XCTest
@testable import HexpadKit

/// Coverage for the additional grammars.
///
/// Each language gets one fixture that must tokenize into the four core token
/// kinds through the production path. The comment metadata and file-extension
/// mappings are asserted here so the new definitions cannot drift from the
/// editing structure the rest of the app reads.
final class AdditionalLanguageTests: XCTestCase {

    /// Tokenizes a fixture and asserts the four core token kinds plus the
    /// language-specific keyword and comment spelling.
    private func assertTokenizes(_ source: String,
                                 language: Language,
                                 keyword: String,
                                 commentPrefix: String,
                                 file: StaticString = #filePath,
                                 line: UInt = #line) throws {
        let definition = try XCTUnwrap(LexerDefinitions.definition(for: language),
                                       "\(language.rawValue) has no definition",
                                       file: file, line: line)

        // The loader silently drops uncompilable patterns, so compiled count
        // must equal the declared pattern count.
        let declaredPatterns = definition.rules.reduce(0) { $0 + $1.patterns.count }
        XCTAssertEqual(LexerDefinitionLoader.compiledRules(from: definition).count,
                       declaredPatterns,
                       "\(language.rawValue) has a pattern that does not compile",
                       file: file, line: line)

        let tokens = SyntaxTokenizer.tokenize(source, language: language)

        XCTAssertTrue(tokens.contains { $0.type == .keyword && $0.text == keyword },
                      "\(language.rawValue) fixture produced no \(keyword) keyword",
                      file: file, line: line)
        XCTAssertTrue(tokens.contains { $0.type == .comment && $0.text.hasPrefix(commentPrefix) },
                      "\(language.rawValue) fixture produced no \(commentPrefix) comment",
                      file: file, line: line)
        XCTAssertTrue(tokens.contains { $0.type == .string && $0.text.contains("hi") },
                      "\(language.rawValue) fixture produced no string token",
                      file: file, line: line)
        XCTAssertTrue(tokens.contains { $0.type == .number && $0.text == "42" },
                      "\(language.rawValue) fixture produced no number token",
                      file: file, line: line)

        // Whole-document coverage: no text is dropped or overlapped.
        XCTAssertEqual(tokens.reduce(0) { $0 + $1.range.length },
                       (source as NSString).length,
                       "\(language.rawValue) tokens do not cover the fixture",
                       file: file, line: line)
    }

    func testPerlFixtureTokenizes() throws {
        try assertTokenizes("""
        #!/usr/bin/perl
        # note
        use strict;
        my $name = "hi";
        my $count = 42;
        sub greet { return $name; }
        """,
        language: .perl,
        keyword: "my",
        commentPrefix: "#")
    }

    func testMatlabFixtureTokenizes() throws {
        try assertTokenizes("""
        % note
        function result = greet(name)
            count = 42;
            result = 'hi';
            if count > 0
                result = "ok";
            end
        end
        """,
        language: .matlab,
        keyword: "function",
        commentPrefix: "%")
    }

    func testHaskellFixtureTokenizes() throws {
        try assertTokenizes("""
        -- note
        greet :: String -> Int
        greet name = let count = 42 in count
        message = "hi"
        """,
        language: .haskell,
        keyword: "let",
        commentPrefix: "--")
    }

    func testScalaFixtureTokenizes() throws {
        try assertTokenizes("""
        // note
        object Greeter {
            def greet(name: String): String = {
                val count = 42
                "hi"
            }
        }
        """,
        language: .scala,
        keyword: "val",
        commentPrefix: "//")
    }

    func testClojureFixtureTokenizes() throws {
        try assertTokenizes("""
        ; note
        (defn greet [name]
          (let [count 42]
            (str "hi" name)))
        """,
        language: .clojure,
        keyword: "defn",
        commentPrefix: ";")
    }

    func testDartFixtureTokenizes() throws {
        try assertTokenizes("""
        // note
        class Greeter {
          final String name = "hi";
          int count = 42;
          final raw = r'C:\\temp';
        }
        """,
        language: .dart,
        keyword: "class",
        commentPrefix: "//")
    }

    func testOCamlFixtureTokenizes() throws {
        try assertTokenizes("""
        (* note *)
        let greet name =
          let count = 42 in
          "hi"
        """,
        language: .ocaml,
        keyword: "let",
        commentPrefix: "(*")
    }

    func testErlangFixtureTokenizes() throws {
        try assertTokenizes("""
        % note
        greet(Name) ->
            Count = 42,
            case Name of
                _ -> "hi"
            end.
        """,
        language: .erlang,
        keyword: "case",
        commentPrefix: "%")
    }

    func testRacketFixtureTokenizes() throws {
        try assertTokenizes("""
        ; note
        (define (greet name)
          (let ([count 42])
            (string-append "hi" name)))
        """,
        language: .racket,
        keyword: "define",
        commentPrefix: ";")
    }

    func testFSharpFixtureTokenizes() throws {
        try assertTokenizes("""
        // note
        let greet name =
            let count = 42
            sprintf "hi %s" name
        """,
        language: .fsharp,
        keyword: "let",
        commentPrefix: "//")
    }

    func testGroovyFixtureTokenizes() throws {
        try assertTokenizes("""
        // note
        class Greeter {
            def name = "hi"
            int count = 42
        }
        """,
        language: .groovy,
        keyword: "class",
        commentPrefix: "//")
    }

    func testNimFixtureTokenizes() throws {
        try assertTokenizes("""
        # note
        proc greet(name: string): string =
          let count = 42
          result = "hi"
        """,
        language: .nim,
        keyword: "proc",
        commentPrefix: "#")
    }

    func testZigFixtureTokenizes() throws {
        try assertTokenizes("""
        // note
        const Greeter = struct {
            count: i32 = 42,
        };
        fn greet(name: []const u8) []const u8 {
            return "hi";
        }
        """,
        language: .zig,
        keyword: "const",
        commentPrefix: "//")
    }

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

    func testSpiceFixtureTokenizes() throws {
        try assertTokenizes("""
        * note
        subckt test
          model diode "hi"
          tran 42
        """,
        language: .spice,
        keyword: "subckt",
        commentPrefix: "*")
    }

    func testStructuredTextFixtureTokenizes() throws {
        try assertTokenizes("""
        // note
        IF count > 42 THEN
          out := "hi"
        END_IF
        """,
        language: .structuredtext,
        keyword: "IF",
        commentPrefix: "//")
    }

    func testTCLFixtureTokenizes() throws {
        try assertTokenizes("""
        # note
        proc test
          if count > 42
            puts "hi"
        """,
        language: .tcl,
        keyword: "proc",
        commentPrefix: "#")
    }

    func testTeXFixtureTokenizes() throws {
        try assertTokenizes("""
        % note
        \\begin{demo}
        "hi" 42
        """,
        language: .tex,
        keyword: "\\begin",
        commentPrefix: "%")
    }

    func testTektronixExtendedHEXFixtureTokenizes() throws {
        try assertTokenizes("""
        ; note
        %%
        "hi" 42
        """,
        language: .tektronixhex,
        keyword: "%%",
        commentPrefix: ";")
    }

    func testVisualBasicFixtureTokenizes() throws {
        try assertTokenizes("""
        ' note
        Dim count As Integer
        If count > 42 Then
          Console.WriteLine "hi"
        End If
        """,
        language: .visualbasic,
        keyword: "Dim",
        commentPrefix: "'")
    }

    func testVisualPrologFixtureTokenizes() throws {
        try assertTokenizes("""
        % note
        class test
          clauses
            go(42) :- "hi".
        """,
        language: .visualprolog,
        keyword: "class",
        commentPrefix: "%")
    }

    func testTxt2TagsFixtureTokenizes() throws {
        try assertTokenizes("""
        % note
        %!include "hi"
        42
        """,
        language: .txt2tags,
        keyword: "%!include",
        commentPrefix: "%")
    }

    func testNewFileExtensionsMapToLanguages() {
        let expected: [(String, Language)] = [
            ("script.pl", .perl), ("Module.pm", .perl),
            ("plot.m", .matlab), ("solver.matlab", .matlab),
            ("Main.hs", .haskell),
            ("Main.scala", .scala),
            ("core.clj", .clojure), ("ui.cljs", .clojure), ("shared.cljc", .clojure),
            ("main.dart", .dart),
            ("main.ml", .ocaml), ("main.mli", .ocaml),
            ("server.erl", .erlang), ("server.hrl", .erlang),
            ("main.rkt", .racket),
            ("Program.fs", .fsharp), ("Types.fsi", .fsharp), ("Script.fsx", .fsharp),
            ("build.gradle", .groovy), ("app.groovy", .groovy),
            ("main.nim", .nim), ("config.nims", .nim),
            ("main.zig", .zig), ("Main.as", .actionscript),
            ("Main.asn", .asn1),
            ("Main.asp", .asp),
            ("Main.asm", .assembly), ("Main.au3", .autoit),
            ("Main.avs", .avisynth),
            ("Main.bc", .baanc),
            ("Main.bb", .blitzbasic),
            ("Main.cob", .cobol),
            ("Main.orc", .csound),
            ("Main.coffee", .coffeescript), ("Main.es", .escript), ("Main.err", .errorlist),
            ("Main.ansi", .escapeSequenceANSI),
            ("Main.fth", .forth), ("Main.bas", .freebasic),
            ("Main.gd", .gdscript), ("Main.gui", .gui4cli),
            ("Main.hws", .hollywood), ("Main.iss", .innosetup),
            ("Main.hex", .intelhex), ("Main.json5", .json5),
            ("Main.jsp", .jsp),
            ("Main.kix", .kixtart),
            ("Main.mms", .mmixal), ("Main.nfo", .msdosstyle),
            ("Main.tsql", .mssql),
            ("Main.nsi", .nsis),
            ("Main.cron", .nncrontab), (
            "Main.os", .oscript), ("Main.ps", .postscript), ("Main.pb", .purebasic),
            ("Main.reb", .rebol), ("Main.raku", .raku), ("Main.reg", .registry), (
            "Main.rc", .resourcefile), ("Main.s19", .srecord), (
            "Main.sas", .sas),
            ("Main.st", .smalltalk), ("Main.sp", .spice),
            ("Main.stx", .structuredtext),
            ("Main.tcl", .tcl), ("Main.sty", .tex),
            ("Main.tek", .tektronixhex), (
            "Main.vb", .visualbasic),
            ("Main.pro", .visualprolog),
            ("Main.t2t", .txt2tags)
        ]

        for (name, language) in expected {
            XCTAssertEqual(Language.fromFileName(name), language,
                           "\(name) should map to \(language.rawValue)")
        }
    }
}
