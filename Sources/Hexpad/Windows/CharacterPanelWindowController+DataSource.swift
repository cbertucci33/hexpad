import AppKit

extension CharacterPanelWindowController {
    private static var codePointRanges: [ClosedRange<UInt32>] {
        [
            0x0020...0x007E,
            0x00A0...0x00FF,
            0x2010...0x2027,
            0x2190...0x21FF,
            0x2200...0x22FF,
            0x25A0...0x25FF,
            0x2600...0x26FF
        ]
    }

    static func unicodeName(for scalar: UnicodeScalar) -> String {
        String(scalar).applyingTransform(.toUnicodeName, reverse: false) ?? String(scalar)
    }

    static func unicodeName(for character: Character) -> String {
        guard let scalar = character.unicodeScalars.first else { return String(character) }
        return unicodeName(for: scalar)
    }

    static func characters(for font: NSFont) -> [CharacterEntry] {
        var result: [CharacterEntry] = []
        var seen = Set<Character>()
        for range in codePointRanges {
            for value in range {
                guard let scalar = UnicodeScalar(value) else { continue }
                let character = Character(scalar)
                guard !seen.contains(character) else { continue }
                seen.insert(character)
                result.append(CharacterEntry(character: character, name: unicodeName(for: scalar)))
            }
        }
        return result
    }

    // Aliases for the grid data source.
    static func characterEntries(for font: NSFont) -> [CharacterEntry] { characters(for: font) }
    static func allCharacters(for font: NSFont) -> [CharacterEntry] { characters(for: font) }
    static func gridCharacters(for font: NSFont) -> [CharacterEntry] { characters(for: font) }
    static func characterList(for font: NSFont) -> [CharacterEntry] { characters(for: font) }
}
