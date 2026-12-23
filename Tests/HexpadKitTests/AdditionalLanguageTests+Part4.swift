import XCTest
@testable import HexpadKit

extension AdditionalLanguageTests {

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
