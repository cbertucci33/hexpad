import Foundation

extension CommandApplicability {

    // MARK: - Case targets

    /// The clamped selection a selection-only case command transforms, or `nil`
    /// when the selection is empty (``LineOps/transformCase``).
    static func lineCaseTarget(_ state: DocumentState) -> String? {
        let nsText = state.text as NSString
        let clamped = LineOps.clamped(state.selection, in: nsText)
        guard clamped.length > 0 else { return nil }
        return nsText.substring(with: clamped)
    }

    /// The text a Convert Case command transforms: the selection when non-empty,
    /// otherwise the word at the caret.
    static func caseTarget(_ state: DocumentState) -> String? {
        guard let target = CaseOps.targetRange(state.text, selection: state.selection) else {
            return nil
        }
        return (state.text as NSString).substring(with: target)
    }

    // MARK: - Character scans

    static func hasLowercase(_ text: String) -> Bool {
        text.rangeOfCharacter(from: .lowercaseLetters) != nil
    }

    static func hasUppercase(_ text: String) -> Bool {
        text.rangeOfCharacter(from: .uppercaseLetters) != nil
    }

    /// Whether the text has a letter that can change case.
    static func hasCasedLetter(_ text: String) -> Bool {
        hasLowercase(text) || hasUppercase(text)
    }

    // MARK: - Case command wrappers

    /// Text-menu UPPERCASE/LOWERCASE: selection-only, empty selection is a no-op.
    static func lineSelectionUppercaseChanges(_ state: DocumentState) -> Bool {
        guard let target = lineCaseTarget(state) else { return false }
        return hasLowercase(target)
    }

    static func lineSelectionLowercaseChanges(_ state: DocumentState) -> Bool {
        guard let target = lineCaseTarget(state) else { return false }
        return hasUppercase(target)
    }

    /// Convert Case commands: selection or word at caret.
    static func caseUppercaseChanges(_ state: DocumentState) -> Bool {
        guard let target = caseTarget(state) else { return false }
        return hasLowercase(target)
    }

    static func caseLowercaseChanges(_ state: DocumentState) -> Bool {
        guard let target = caseTarget(state) else { return false }
        return hasUppercase(target)
    }

    static func caseHasCasedTarget(_ state: DocumentState) -> Bool {
        guard let target = caseTarget(state) else { return false }
        return hasCasedLetter(target)
    }

    static func caseProperChanges(_ state: DocumentState, blend: Bool) -> Bool {
        guard let target = caseTarget(state) else { return false }
        return properCaseChanges(target, blend: blend)
    }

    static func caseSentenceChanges(_ state: DocumentState, blend: Bool) -> Bool {
        guard let target = caseTarget(state) else { return false }
        return sentenceCaseChanges(target, blend: blend)
    }

    // MARK: - Proper case

    /// Whether Proper Case would change `text`.
    private static func properCaseChanges(_ text: String, blend: Bool) -> Bool {
        if hasNonASCII(text) {
            let full = NSRange(location: 0, length: text.utf16.count)
            let result = blend ? CaseOps.properCaseBlend(text, selection: full)
                               : CaseOps.properCase(text, selection: full)
            return result.text != text
        }
        return withUnits(text) { buffer in
            properCaseChangesASCII(buffer, blend: blend)
        }
    }

    private static func properCaseChangesASCII(_ buffer: UnsafeBufferPointer<UInt16>,
                                               blend: Bool) -> Bool {
        var runActive = false
        var first = true
        var runAllUpper = true
        var firstIsLower = false
        var upperAfterFirst = false
        guard let base = buffer.baseAddress else { return false }
        var index = 0
        while index < buffer.count {
            let byte = base[index]
            index += 1
            let isUpper = byte >= 0x41 && byte <= 0x5A
            let isLower = byte >= 0x61 && byte <= 0x7A
            if isUpper || isLower {
                if !runActive {
                    runActive = true
                    first = true
                    runAllUpper = true
                    upperAfterFirst = false
                }
                if first {
                    firstIsLower = isLower
                    if isLower { runAllUpper = false }
                    first = false
                } else if isUpper {
                    upperAfterFirst = true
                } else {
                    runAllUpper = false
                }
            } else if runActive {
                if properRunChanges(blend: blend, runAllUpper: runAllUpper,
                                    firstIsLower: firstIsLower, upperAfterFirst: upperAfterFirst) {
                    return true
                }
                runActive = false
            }
        }
        return runActive && properRunChanges(blend: blend, runAllUpper: runAllUpper,
                                             firstIsLower: firstIsLower,
                                             upperAfterFirst: upperAfterFirst)
    }

    private static func properRunChanges(blend: Bool,
                                         runAllUpper: Bool,
                                         firstIsLower: Bool,
                                         upperAfterFirst: Bool) -> Bool {
        if blend && runAllUpper { return false }
        return firstIsLower || upperAfterFirst
    }

    // MARK: - Sentence case

    /// Whether Sentence Case would change `text`.
    private static func sentenceCaseChanges(_ text: String, blend: Bool) -> Bool {
        if hasNonASCII(text) {
            let full = NSRange(location: 0, length: text.utf16.count)
            let result = blend ? CaseOps.sentenceCaseBlend(text, selection: full)
                               : CaseOps.sentenceCase(text, selection: full)
            return result.text != text
        }
        return withUnits(text) { buffer in
            sentenceCaseChangesASCII(buffer, blend: blend)
        }
    }

    private struct SentenceRunState {
        var startsSentence = true
        var runActive = false
        var first = true
        var runAllUpper = true
        var firstIsLower = false
        var anyUpper = false
        var upperAfterFirst = false
    }

    private static func sentenceCaseChangesASCII(_ buffer: UnsafeBufferPointer<UInt16>,
                                                 blend: Bool) -> Bool {
        guard let base = buffer.baseAddress else { return false }
        var state = SentenceRunState()
        var index = 0
        while index < buffer.count {
            let byte = base[index]
            index += 1
            if isASCIILetter(byte) {
                accumulateLetter(byte, into: &state)
            } else {
                if state.runActive, runChanged(blend: blend, state: &state) { return true }
                if isSentenceTerminator(byte) { state.startsSentence = true }
            }
        }
        return state.runActive && runChanged(blend: blend, state: &state)
    }

    private static func isASCIILetter(_ byte: UInt16) -> Bool {
        (byte >= 0x41 && byte <= 0x5A) || (byte >= 0x61 && byte <= 0x7A)
    }

    private static func accumulateLetter(_ byte: UInt16, into state: inout SentenceRunState) {
        let isUpper = byte >= 0x41 && byte <= 0x5A
        let isLower = byte >= 0x61 && byte <= 0x7A
        if !state.runActive {
            state.runActive = true
            state.first = true
            state.runAllUpper = true
            state.anyUpper = false
            state.upperAfterFirst = false
        }
        if state.first {
            state.firstIsLower = isLower
            if isLower { state.runAllUpper = false }
            state.first = false
        } else if isUpper {
            state.upperAfterFirst = true
        } else {
            state.runAllUpper = false
        }
        if isUpper { state.anyUpper = true }
    }

    private static func runChanged(blend: Bool, state: inout SentenceRunState) -> Bool {
        let changed = sentenceRunChanges(blend: blend,
                                         startsSentence: state.startsSentence,
                                         runAllUpper: state.runAllUpper,
                                         firstIsLower: state.firstIsLower,
                                         anyUpper: state.anyUpper,
                                         upperAfterFirst: state.upperAfterFirst)
        state.runActive = false
        state.startsSentence = false
        return changed
    }

    // swiftlint:disable:next function_parameter_count
    private static func sentenceRunChanges(blend: Bool,
                                           startsSentence: Bool,
                                           runAllUpper: Bool,
                                           firstIsLower: Bool,
                                           anyUpper: Bool,
                                           upperAfterFirst: Bool) -> Bool {
        if blend && runAllUpper { return false }
        if startsSentence { return firstIsLower || upperAfterFirst }
        return anyUpper
    }

    private static func isSentenceTerminator(_ byte: UInt16) -> Bool {
        byte == 0x2E || byte == 0x21 || byte == 0x3F
            || byte == 0x0A || byte == 0x0D || byte == 0x0B || byte == 0x0C
    }

    private static func hasNonASCII(_ text: String) -> Bool {
        withUnits(text) { hasNonASCIIUnit($0) }
    }
}
