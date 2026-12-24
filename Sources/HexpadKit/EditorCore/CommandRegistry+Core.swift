import Foundation

extension CommandRegistry {
    public static func defaultToolCommands(now: @escaping () -> Date = Date.init) -> [EditorCommand] {
        hashToolCommands() + dateToolCommands(now: now)
    }

    private static func hashToolCommands() -> [EditorCommand] {
        hashDigestCommands() + hashPerLineCommands()
    }

    private static func hashDigestCommands() -> [EditorCommand] {
        [
            EditorCommand(
                identifier: "hash-md5",
                title: "MD5",
                execute: { text, selection in
                    HashCommandOps.insert(HashKit.md5, text: text, selection: selection)
                },
                applicability: { _ in true }
            ),
            EditorCommand(
                identifier: "hash-sha1",
                title: "SHA-1",
                execute: { text, selection in
                    HashCommandOps.insert(HashKit.sha1, text: text, selection: selection)
                },
                applicability: { _ in true }
            ),
            EditorCommand(
                identifier: "hash-sha256",
                title: "SHA-256",
                execute: { text, selection in
                    HashCommandOps.insert(HashKit.sha256, text: text, selection: selection)
                },
                applicability: { _ in true }
            ),
            EditorCommand(
                identifier: "hash-sha512",
                title: "SHA-512",
                execute: { text, selection in
                    HashCommandOps.insert(HashKit.sha512, text: text, selection: selection)
                },
                applicability: { _ in true }
            )
        ]
    }

    private static func hashPerLineCommands() -> [EditorCommand] {
        [
            EditorCommand(
                identifier: "hash-md5-per-line",
                title: "MD5 Per-line",
                execute: { text, selection in
                    HashCommandOps.insert({ HashKit.digestPerLine($0, HashKit.md5) },
                                         text: text,
                                         selection: selection)
                },
                applicability: CommandApplicability.hasHashableLine
            ),
            EditorCommand(
                identifier: "hash-sha1-per-line",
                title: "SHA-1 Per-line",
                execute: { text, selection in
                    HashCommandOps.insert({ HashKit.digestPerLine($0, HashKit.sha1) },
                                         text: text,
                                         selection: selection)
                },
                applicability: CommandApplicability.hasHashableLine
            ),
            EditorCommand(
                identifier: "hash-sha256-per-line",
                title: "SHA-256 Per-line",
                execute: { text, selection in
                    HashCommandOps.insert({ HashKit.digestPerLine($0, HashKit.sha256) },
                                         text: text,
                                         selection: selection)
                },
                applicability: CommandApplicability.hasHashableLine
            ),
            EditorCommand(
                identifier: "hash-sha512-per-line",
                title: "SHA-512 Per-line",
                execute: { text, selection in
                    HashCommandOps.insert({ HashKit.digestPerLine($0, HashKit.sha512) },
                                         text: text,
                                         selection: selection)
                },
                applicability: CommandApplicability.hasHashableLine
            )
        ]
    }

    private static func dateToolCommands(now: @escaping () -> Date) -> [EditorCommand] {
        [
            EditorCommand(
                identifier: "insert-date",
                title: "Short Date",
                execute: { text, selection in
                    HashCommandOps.insertAtCaret(DateTimeInsert.shortDate(now()),
                                                 text: text,
                                                 selection: selection)
                }
            ),
            EditorCommand(
                identifier: "insert-time",
                title: "Short Time",
                execute: { text, selection in
                    HashCommandOps.insertAtCaret(DateTimeInsert.shortTime(now()),
                                                 text: text,
                                                 selection: selection)
                }
            ),
            EditorCommand(
                identifier: "insert-datetime",
                title: "Full Date+Time",
                execute: { text, selection in
                    HashCommandOps.insertAtCaret(
                        DateTimeInsert.formatted(now(), pattern: "yyyy-MM-dd HH:mm:ss"),
                        text: text,
                        selection: selection
                    )
                }
            )
        ]
    }

    /// The Edit > Insert > Date Time commands, in menu order.
    ///
    /// These mirror Notepad++'s three Insert > Date Time entries. The two fixed
    /// styles read `now` when they execute, so a replayed macro inserts a fresh
    /// timestamp. The customized command accepts the user's format pattern as
    /// its macro-style parameter; the app passes the live Settings value, and a
    /// plain replay without one falls back to
    /// ``DateTimeInsert/defaultCustomPattern``.
    ///
    /// - Parameter now: Clock read by the commands at execution time.
    public static func defaultDateCommands(now: @escaping () -> Date = Date.init) -> [EditorCommand] {
        [
            EditorCommand(
                identifier: "insert-datetime-short",
                title: "Date Time (short)",
                execute: { text, selection in
                    HashCommandOps.insertAtCaret(DateTimeInsert.shortStyle(now()),
                                                 text: text,
                                                 selection: selection)
                }
            ),
            EditorCommand(
                identifier: "insert-datetime-long",
                title: "Date Time (long)",
                execute: { text, selection in
                    HashCommandOps.insertAtCaret(DateTimeInsert.longStyle(now()),
                                                 text: text,
                                                 selection: selection)
                }
            ),
            EditorCommand(
                identifier: "insert-datetime-custom",
                title: "Date Time (customized)",
                execute: { text, selection in
                    HashCommandOps.insertAtCaret(
                        DateTimeInsert.customized(now(), pattern: DateTimeInsert.defaultCustomPattern),
                        text: text,
                        selection: selection
                    )
                },
                parameterizedExecute: { pattern in
                    { text, selection in
                        HashCommandOps.insertAtCaret(DateTimeInsert.customized(now(), pattern: pattern),
                                                     text: text,
                                                     selection: selection)
                    }
                }
            )
        ]
    }

    /// The bulk line-operation commands, in menu order.
    ///
    /// Each command transforms the selection when there is one and the whole
    /// buffer otherwise, matching the app's original Line Ops menu behavior.
    public static func defaultLineOpCommands() -> [EditorCommand] {
        lineOpSortCommands() + lineOpCleanupCommands()
    }

    private static func lineOpSortCommands() -> [EditorCommand] {
        lineOpSortCommandsA() + lineOpSortCommandsB()
    }

    private static func lineOpSortCommandsA() -> [EditorCommand] {
        lineOpSortCommandsABase() + lineOpSortCommandsALexicographic()
    }

    private static func lineOpSortCommandsABase() -> [EditorCommand] {
        [
            EditorCommand(
                identifier: "sort-lines-ascending",
                title: "Sort Lines A-Z",
                execute: { text, selection in
                    LineCommandOps.applying(LineOps.sortAscending, text: text, selection: selection)
                },
                applicability: CommandApplicability.sortLinesAscendingChanges
            ),
            EditorCommand(
                identifier: "sort-lines-descending",
                title: "Sort Lines Z-A",
                execute: { text, selection in
                    LineCommandOps.applying(LineOps.sortDescending, text: text, selection: selection)
                },
                applicability: CommandApplicability.sortLinesDescendingChanges
            ),
            EditorCommand(
                identifier: "remove-duplicate-lines",
                title: "Remove Duplicate Lines",
                execute: { text, selection in
                    LineCommandOps.applying(LineOps.removeDuplicates, text: text, selection: selection)
                },
                applicability: CommandApplicability.lineOpHasDuplicateLines
            ),
            EditorCommand(
                identifier: "remove-blank-lines",
                title: "Remove Blank Lines",
                execute: { text, selection in
                    LineCommandOps.applying(LineOps.removeBlankLines, text: text, selection: selection)
                },
                applicability: CommandApplicability.lineOpHasBlankLine
            )
        ]
    }

    private static func lineOpSortCommandsALexicographic() -> [EditorCommand] {
        [
            EditorCommand(
                identifier: "sort-lines-lexicographically-ascending",
                title: "Sort Lines Lexicographically Ascending",
                execute: { text, selection in
                    LineCommandOps.applying(LineOps.sortLinesLexicographicallyAscending,
                                            text: text, selection: selection)
                },
                applicability: CommandApplicability.sortLinesLexicographicallyAscendingChanges
            ),
            EditorCommand(
                identifier: "sort-lines-lexicographically-descending",
                title: "Sort Lines Lexicographically Descending",
                execute: { text, selection in
                    LineCommandOps.applying(LineOps.sortLinesLexicographicallyDescending,
                                            text: text, selection: selection)
                },
                applicability: CommandApplicability.sortLinesLexicographicallyDescendingChanges
            )
        ]
    }

    private static func lineOpSortCommandsB() -> [EditorCommand] {
        [
            EditorCommand(
                identifier: "insert-blank-line-above",
                title: "Insert Blank Line Above Current",
                execute: { text, selection in
                    LineOps.insertBlankLineAbove(text, selection: selection)
                },
                applicability: { _ in true }
            ),
            EditorCommand(
                identifier: "insert-blank-line-below",
                title: "Insert Blank Line Below Current",
                execute: { text, selection in
                    LineOps.insertBlankLineBelow(text, selection: selection)
                },
                applicability: { _ in true }
            ),
            EditorCommand(
                identifier: "reverse-line-order",
                title: "Reverse Line Order",
                execute: { text, selection in
                    LineCommandOps.applying(LineOps.reverseLines, text: text, selection: selection)
                },
                applicability: CommandApplicability.lineOpReverseChanges
            )
        ]
    }

    private static func lineOpCleanupCommands() -> [EditorCommand] {
        lineOpCleanupACommands() + lineOpCleanupBCommands()
    }

    private static func lineOpCleanupACommands() -> [EditorCommand] {
        [
            EditorCommand(
                identifier: "sort-lines-integer-ascending",
                title: "Sort Lines as Integers Ascending",
                execute: { text, selection in
                    LineCommandOps.applying(LineOps.sortLinesIntegerAscending, text: text, selection: selection)
                },
                applicability: { state in
                    LineOps.sortLinesIntegerWouldChange(CommandApplicability.lineOpSource(state),
                                                        ascending: true)
                }
            ),
            EditorCommand(
                identifier: "sort-lines-integer-descending",
                title: "Sort Lines as Integers Descending",
                execute: { text, selection in
                    LineCommandOps.applying(LineOps.sortLinesIntegerDescending, text: text, selection: selection)
                },
                applicability: { state in
                    LineOps.sortLinesIntegerWouldChange(CommandApplicability.lineOpSource(state),
                                                        ascending: false)
                }
            ),
            EditorCommand(
                identifier: "sort-lines-decimal-ascending",
                title: "Sort Lines as Decimal Numbers Ascending (Dot)",
                execute: { text, selection in
                    LineCommandOps.applying(LineOps.sortLinesDecimalAscending, text: text, selection: selection)
                },
                applicability: { state in
                    LineOps.sortLinesDecimalWouldChange(CommandApplicability.lineOpSource(state),
                                                        ascending: true)
                }
            ),
            EditorCommand(
                identifier: "sort-lines-decimal-descending",
                title: "Sort Lines as Decimal Numbers Descending (Dot)",
                execute: { text, selection in
                    LineCommandOps.applying(LineOps.sortLinesDecimalDescending, text: text, selection: selection)
                },
                applicability: { state in
                    LineOps.sortLinesDecimalWouldChange(CommandApplicability.lineOpSource(state),
                                                        ascending: false)
                }
            )
        ]
    }

    private static func lineOpCleanupBCommands() -> [EditorCommand] {
        [
            EditorCommand(
                identifier: "remove-consecutive-duplicate-lines",
                title: "Remove Consecutive Duplicate Lines",
                execute: { text, selection in
                    LineCommandOps.applying(LineOps.removeConsecutiveDuplicateLines, text: text, selection: selection)
                },
                applicability: CommandApplicability.lineOpHasConsecutiveDuplicates
            ),
            EditorCommand(
                identifier: "remove-empty-lines-with-whitespace",
                title: "Remove empty lines (Containing Blank characters)",
                execute: { text, selection in
                    LineCommandOps.applying(LineOps.removeEmptyLinesWithWhitespace, text: text, selection: selection)
                },
                applicability: CommandApplicability.lineOpHasBlankLine
            ),
            EditorCommand(
                identifier: "trim-trailing-space",
                title: "Trim Trailing Space",
                execute: { text, selection in
                    LineCommandOps.applying(LineOps.trimTrailingSpace, text: text, selection: selection)
                },
                applicability: CommandApplicability.lineOpHasTrailingSpaceOrTab
            ),
            EditorCommand(
                identifier: "trim-leading-space",
                title: "Trim Leading Space",
                execute: { text, selection in
                    LineCommandOps.applying(LineOps.trimLeadingSpace, text: text, selection: selection)
                },
                applicability: CommandApplicability.lineOpHasLeadingSpaceOrTab
            ),
            EditorCommand(
                identifier: "trim-leading-and-trailing-space",
                title: "Trim Leading and Trailing Spaces",
                execute: { text, selection in
                    LineCommandOps.applying(LineOps.trimLeadingAndTrailingSpace, text: text, selection: selection)
                },
                applicability: { state in
                    CommandApplicability.lineOpHasLeadingSpaceOrTab(state)
                        || CommandApplicability.lineOpHasTrailingSpaceOrTab(state)
                }
            )
        ]
    }

    /// The rest of the N++ Line Operations from the docs review, in N++ menu
    /// order. Kept in their own group so the pinned ``lineOpCommands`` list (and
    /// ``allCommands``, which includes it) remains byte-for-byte unchanged;
    /// lookup through ``command(for:)`` still finds every entry.
    ///
    /// The Split Lines command has no view state in the Kit, so it uses a
    /// documented fallback wrap column of 80 and accepts an integer macro
    /// parameter to override it (see `LineOps.splitLines(_:atColumn:)`).
}
