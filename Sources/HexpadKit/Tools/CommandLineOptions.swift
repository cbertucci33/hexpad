import Foundation

/// Parsed command-line options for a Hexpad launch.
///
/// Flags follow the Notepad++ single-dash style (`-l 42`, `-ro`). This is a
/// pure value type: ``parse(_:)`` only inspects the argument array, and the
/// app layer decides what each field does (help exits before launch, the
/// session flags steer restore/save, `-ro`/`-l`/`-c` are applied to files
/// opened from ``files``).
public struct CommandLineOptions: Equatable {
    /// `-h` / `--help`: print ``usage`` and exit before the app starts.
    public var help: Bool
    /// `-l <line>`: 1-based line to move the caret to, when given.
    public var line: Int?
    /// `-c <column>`: 1-based column, applied together with ``line``.
    public var column: Int?
    /// `-ro`: open command-line files read-only.
    public var readOnly: Bool
    /// `-nosession`: do not restore or save the session for this launch.
    public var noSession: Bool
    /// `-openSession <path>`: restore the session file at this path instead
    /// of the automatically saved session.
    public var openSessionPath: String?
    /// Every argument that is not a flag: file paths to open at launch.
    public var files: [String]

    public init(help: Bool = false,
                line: Int? = nil,
                column: Int? = nil,
                readOnly: Bool = false,
                noSession: Bool = false,
                openSessionPath: String? = nil,
                files: [String] = []) {
        self.help = help
        self.line = line
        self.column = column
        self.readOnly = readOnly
        self.noSession = noSession
        self.openSessionPath = openSessionPath
        self.files = files
    }

    /// Parses a full `CommandLine.arguments` array (index 0, the program
    /// name, is skipped).
    ///
    /// Recognised flags are `-h`/`--help`, `-l <line>`, `-c <column>`,
    /// `-ro`, `-nosession` and `-openSession <path>`. A missing or invalid
    /// value for `-l`/`-c`/`-openSession` is ignored (the flag then has no
    /// effect) and its would-be value token is consumed rather than treated
    /// as a file. Unknown `-flags` are ignored; every other argument that
    /// does not start with `-` is a file path.
    public static func parse(_ arguments: [String]) -> CommandLineOptions {
        var options = CommandLineOptions()
        guard arguments.count > 1 else { return options }

        var index = 1
        while index < arguments.count {
            let argument = arguments[index]
            if !apply(argument, arguments: arguments, at: &index, to: &options),
               !argument.hasPrefix("-") {
                // Not a recognised flag and not a flag at all: a file path.
                options.files.append(argument)
            }
            // Unknown -flags are ignored on purpose.
            index += 1
        }
        return options
    }

    /// Applies one recognised flag. Returns false when `argument` is not a
    /// flag this parser knows, leaving the caller to treat it as a file.
    private static func apply(_ argument: String,
                              arguments: [String],
                              at index: inout Int,
                              to options: inout CommandLineOptions) -> Bool {
        switch argument {
        case "-h", "--help":
            options.help = true
        case "-l":
            if let value = consumePositiveInt(arguments, at: &index) {
                options.line = value
            }
        case "-c":
            if let value = consumePositiveInt(arguments, at: &index) {
                options.column = value
            }
        case "-ro":
            options.readOnly = true
        case "-nosession":
            options.noSession = true
        case "-openSession":
            consumeOpenSessionPath(arguments, at: &index, into: &options)
        default:
            return false
        }
        return true
    }

    /// Consumes the token after `-openSession` when it is a path rather than
    /// another flag.
    private static func consumeOpenSessionPath(_ arguments: [String],
                                               at index: inout Int,
                                               into options: inout CommandLineOptions) {
        guard index + 1 < arguments.count else { return }
        let candidate = arguments[index + 1]
        guard !candidate.hasPrefix("-") else { return }
        options.openSessionPath = candidate
        index += 1
    }

    /// Reads the token after the flag at `index` as a positive (1-based)
    /// integer. A non-flag token is consumed even when it is not a valid
    /// positive integer, so `-l abc file.txt` leaves `file.txt` as the only
    /// file. A following flag (or the end of the arguments) is left alone
    /// and simply yields no value.
    private static func consumePositiveInt(_ arguments: [String], at index: inout Int) -> Int? {
        guard index + 1 < arguments.count else { return nil }
        let candidate = arguments[index + 1]
        guard !candidate.hasPrefix("-") else { return nil }
        index += 1
        guard let value = Int(candidate), value >= 1 else { return nil }
        return value
    }

    /// One-line-per-flag help text, with example invocations.
    public static var usage: String {
        """
        Usage: Hexpad [options] [file...]

          -h, --help            Show this help and exit
          -l <line>             Go to 1-based line <line> in the opened file
          -c <column>           Go to 1-based column <column> (used with -l)
          -ro                   Open files read-only
          -nosession            Do not restore or save the session for this launch
          -openSession <path>   Open the session file at <path> instead of the saved session

        Examples:
          Hexpad -l 42 path/to/file.swift
          Hexpad -l 10 -c 5 -ro file.txt
          Hexpad -h
          open -a Hexpad --args -l 42 path/to/file.swift
          open -a Hexpad --args -nosession file.txt
        """
    }
}
