import Foundation

/// Language identifier
public enum Language: String, CaseIterable, Identifiable {
    case plain = "Plain Text"
    case json = "JSON"
    case python = "Python"
    case javascript = "JavaScript"
    case typescript = "TypeScript"
    case html = "HTML"
    case css = "CSS"
    case markdown = "Markdown"
    case xml = "XML"
    case shell = "Shell"
    case swift = "Swift"
    // N++ top-20 breadth (appended in declaration order; earlier cases keep
    // their raw values and positions).
    case cLanguage = "C"
    case cpp = "C++"
    case csharp = "C#"
    case java = "Java"
    case kotlin = "Kotlin"
    case ruby = "Ruby"
    case goLanguage = "Go"
    case rust = "Rust"
    case php = "PHP"
    case sql = "SQL"
    case yaml = "YAML"
    case toml = "TOML"
    case ini = "INI"
    case lua = "Lua"
    case rLanguage = "R"
    // Additional grammar breadth (appended in declaration order; earlier
    // cases keep their raw values and positions).
    case perl = "Perl"
    case matlab = "MATLAB"
    case haskell = "Haskell"
    case scala = "Scala"
    case clojure = "Clojure"
    case dart = "Dart"
    case ocaml = "OCaml"
    case erlang = "Erlang"
    // Additional language batch (appended in declaration order; earlier cases
    // keep their raw values and positions).
    case racket = "Racket"
    case fsharp = "F#"
    case groovy = "Groovy"
    case nim = "Nim"
    case zig = "Zig"
    // Additional language batch (appended in declaration order; earlier cases
    // keep their raw values and positions).
    case batch = "Batch"
    case cmake = "CMake"
    case makefile = "Makefile"
    case powershell = "PowerShell"
    case latex = "LaTeX"
    // Additional language batch (appended in declaration order; earlier cases
    // keep their raw values and positions).
    case objectivec = "Objective-C"
    case pascal = "Pascal"
    case ada = "Ada"
    case diff = "Diff"
    case properties = "Properties"
    // Additional language batch (appended in declaration order; earlier cases
    // keep their raw values and positions).
    case dLanguage = "D"
    case fortran = "Fortran"
    case lisp = "Lisp"
    case scheme = "Scheme"
    case verilog = "Verilog"
    case vhdl = "VHDL"
    case innosetup = "Inno Setup"
    case actionscript = "ActionScript"
    case autoit = "AutoIt"
    case mssql = "Microsoft Transact-SQL"
    case tcl = "TCL"
    case gdscript = "GDScript"
    case purebasic = "Purebasic"
    case blitzbasic = "Blitzbasic"
    case visualbasic = "Visual Basic"
    case coffeescript = "CoffeeScript"
    case asp = "ASP"
    case asn1 = "ASN.1"
    case assembly = "Assembly"
    case avisynth = "AviSynth"
    case baanc = "BaanC"
    case cobol = "COBOL"
    case csound = "CSound"
    case errorlist = "ErrorList"
    case escript = "ESCRIPT"
    case escapeSequenceANSI = "Escape Sequence (ANSI)"
    case freebasic = "Freebasic"
    case forth = "Forth"
    case gui4cli = "Gui4Cli"
    case hollywood = "Hollywood"
    case intelhex = "Intel HEX"
    case json5 = "JSON5"
    case jsp = "JSP"
    case kixtart = "KIXtart"
    case msdosstyle = "MS-DOS Style"
    case mmixal = "MMIXAL"
    case nsis = "NSIS"
    case nncrontab = "Nncrontab"
    case oscript = "OScript"
    case postscript = "PostScript"
    case rebol = "REBOL"
    case raku = "Raku"
    case registry = "Registry"
    case resourcefile = "Resource file"
    case srecord = "S-Record"
    case sas = "SAS"
    case spice = "Spice"
    case smalltalk = "Smalltalk"
    case tex = "TeX"
    case structuredtext = "Structured Text"
    case tektronixhex = "Tektronix extended HEX"
    case visualprolog = "Visual Prolog"
    case txt2tags = "txt2tags"

    public var id: String { rawValue }

    public static func fromFileName(_ name: String) -> Language {
        FileNameLanguageResolver.language(for: name)
    }
}

/// Maps file names to languages.
///
/// The rules are kept outside `Language` so the enum stays a compact list of
/// cases. Suffix rules are checked in declaration order and the first match
/// wins, exactly like the switch this table replaced.
private enum FileNameLanguageResolver {

    /// Extension rules in priority order.
    private static let suffixRules: [(suffixes: [String], language: Language)] = [
        ([".json"], .json),
        ([".py"], .python),
        ([".js", ".jsx"], .javascript),
        ([".ts", ".tsx"], .typescript),
        ([".html", ".htm"], .html),
        ([".css"], .css),
        ([".md"], .markdown),
        ([".xml"], .xml),
        ([".sh", ".bash", ".zsh"], .shell),
        ([".swift"], .swift),
        ([".c", ".h"], .cLanguage),
        ([".cpp", ".cc", ".hpp", ".cxx"], .cpp),
        ([".cs"], .csharp),
        ([".java"], .java),
        ([".kt", ".kts"], .kotlin),
        ([".rb"], .ruby),
        ([".go"], .goLanguage),
        ([".rs"], .rust),
        ([".php"], .php),
        ([".sql"], .sql),
        ([".yaml", ".yml"], .yaml),
        ([".toml"], .toml),
        ([".ini", ".cfg", ".conf"], .ini),
        ([".lua"], .lua),
        ([".r"], .rLanguage),
        // `.m` is shared with Objective-C, which has no extension mapping in
        // this table, so MATLAB takes it. A disambiguating sniff would be
        // needed to hand `.m` back to Objective-C.
        ([".m", ".matlab"], .matlab),
        ([".pl", ".pm"], .perl),
        ([".hs", ".lhs"], .haskell),
        ([".scala", ".sc"], .scala),
        ([".clj", ".cljs", ".cljc"], .clojure),
        ([".dart"], .dart),
        ([".ml", ".mli"], .ocaml),
        ([".erl", ".hrl"], .erlang),
        ([".rkt"], .racket),
        ([".fs", ".fsi", ".fsx"], .fsharp),
        ([".groovy", ".gradle"], .groovy),
        ([".nim", ".nims"], .nim),
        ([".zig"], .zig),
        ([".bat", ".cmd"], .batch),
        ([".cmake", "cmakelists.txt"], .cmake),
        ([".mk"], .makefile),
        ([".ps1", ".psm1"], .powershell),
        ([".tex", ".latex"], .latex),
        // `.m` remains MATLAB's (see the MATLAB entry above), so Objective-C
        // is reachable only through the unambiguous `.mm` extension.
        ([".mm"], .objectivec),
        ([".pas", ".dpr", ".lpr"], .pascal),
        ([".adb", ".ads"], .ada),
        ([".diff", ".patch"], .diff),
        ([".properties"], .properties),
        ([".d"], .dLanguage),
        ([".f90", ".f95", ".f03", ".f08"], .fortran),
        ([".lisp", ".lsp"], .lisp),
        ([".scm", ".ss"], .scheme),
        ([".v"], .verilog),
        ([".vhd", ".vhdl"], .vhdl),
        ([".tsql"], .mssql),
        ([".tcl"], .tcl),
        ([".iss"], .innosetup),
        ([".as"], .actionscript),
        ([".gd"], .gdscript),
        ([".au3"], .autoit),
        ([".pb", ".pbi"], .purebasic),
        ([".bb"], .blitzbasic),
        ([".vb", ".vbs"], .visualbasic),
        ([".coffee"], .coffeescript),
        ([".asp"], .asp),
        ([".asn", ".asn1"], .asn1),
        ([".asm", ".s", ".inc"], .assembly),
        ([".avs", ".avsi"], .avisynth),
        ([".bc"], .baanc),
        ([".cob", ".cbl", ".cpy"], .cobol),
        ([".orc", ".sco", ".csd"], .csound),
        ([".err"], .errorlist),
        ([".es"], .escript),
        ([".ansi", ".ans"], .escapeSequenceANSI),
        ([".bas", ".bi"], .freebasic),
        ([".fs", ".fth", ".forth"], .forth),
        ([".gui"], .gui4cli),
        ([".hws"], .hollywood),
        ([".hex", ".ihex", ".ihx"], .intelhex),
        ([".json5"], .json5),
        ([".jsp", ".jspf"], .jsp),
        ([".kix"], .kixtart),
        ([".nfo", ".diz"], .msdosstyle),
        ([".mms"], .mmixal),
        ([".nsi", ".nsh"], .nsis),
        ([".cron", ".crontab"], .nncrontab),
        ([".os"], .oscript),
        ([".ps", ".eps"], .postscript),
        ([".reb", ".r3"], .rebol),
        ([".raku", ".rakumod", ".p6", ".pl6"], .raku),
        ([".reg"], .registry),
        ([".rc", ".rc2", ".rc3"], .resourcefile),
        ([".s19", ".s28", ".s37", ".mot"], .srecord),
        ([".sas"], .sas),
        ([".sp", ".cir", ".ckt"], .spice),
        ([".st"], .smalltalk),
        ([".tex", ".sty", ".cls"], .tex),
        ([".st", ".stx"], .structuredtext),
        ([".tek"], .tektronixhex),
        ([".pro", ".cl", ".vip"], .visualprolog),
        ([".t2t"], .txt2tags)
    ]

    static func language(for name: String) -> Language {
        let lower = name.lowercased()
        for rule in suffixRules where rule.suffixes.contains(where: lower.hasSuffix) {
            return rule.language
        }
        return exactNameLanguage(for: lower, originalName: name) ?? .plain
    }

    /// Script names and Make's canonical filenames, which carry no extension.
    private static func exactNameLanguage(for lower: String, originalName: String) -> Language? {
        if lower == "sconstruct" || lower == "sconscript" || lower == "wscript" { return .python }
        if lower == "rakefile" || lower == "vagrantfile" { return .ruby }
        if lower == "crontab" { return .shell }
        // Make's canonical filenames are matched case-sensitively against the
        // original name; only the extension match is case-insensitive.
        if originalName.hasSuffix("Makefile") || originalName.hasSuffix("GNUmakefile") {
            return .makefile
        }
        return nil
    }
}
