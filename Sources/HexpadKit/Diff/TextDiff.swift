import Foundation

/// How one aligned display row of a line diff relates the old and new text.
public enum DiffRowKind: Equatable {
    case equal
    case insert
    case delete
    case replace
}

/// One aligned row of a line diff. Line numbers are 1-based and text is `nil`
/// on a side the row does not cover.
public struct DiffDisplayRow: Equatable {
    public let kind: DiffRowKind
    public let oldLine: Int?
    public let newLine: Int?
    public let oldText: String?
    public let newText: String?

    public init(kind: DiffRowKind,
                oldLine: Int? = nil,
                newLine: Int? = nil,
                oldText: String? = nil,
                newText: String? = nil) {
        self.kind = kind
        self.oldLine = oldLine
        self.newLine = newLine
        self.oldText = oldText
        self.newText = newText
    }
}

/// The aligned rows of a line diff, or an empty truncated result.
public struct DiffModel: Equatable {
    public let rows: [DiffDisplayRow]
    public let isTruncated: Bool

    public init(rows: [DiffDisplayRow], isTruncated: Bool) {
        self.rows = rows
        self.isTruncated = isTruncated
    }
}

/// Kit-only line diff engine.
///
/// Lines are split on LF only, matching ``LineIndex``. The diff is a line-level
/// Myers shortest edit script (insert and delete only) computed in linear space;
/// adjacent delete and insert blocks are then paired into replacement rows.
public enum TextDiff {
    /// Inputs whose UTF-8 size exceeds this are not diffed.
    public static let maxSourceBytes = 2_000_000
    /// Inputs with more lines than this are not diffed.
    public static let maxLines = 20_000
    /// Edit scripts longer than this are not diffed.
    public static let maxEditDistance = 200_000

    /// Diffs two texts line by line, truncating when either input is too large.
    public static func diff(old: String, new: String) -> DiffModel {
        guard old.utf8.count <= maxSourceBytes,
              new.utf8.count <= maxSourceBytes else {
            return DiffModel(rows: [], isTruncated: true)
        }

        let oldLines = old.components(separatedBy: "\n")
        let newLines = new.components(separatedBy: "\n")
        guard oldLines.count <= maxLines,
              newLines.count <= maxLines else {
            return DiffModel(rows: [], isTruncated: true)
        }

        let edits = LineDiff(old: oldLines, new: newLines).editScript()
        let editDistance = edits.reduce(0) { $0 + ($1 == .equal ? 0 : 1) }
        guard editDistance <= maxEditDistance else {
            return DiffModel(rows: [], isTruncated: true)
        }

        return DiffModel(rows: displayRows(edits, oldLines: oldLines, newLines: newLines),
                         isTruncated: false)
    }
}

/// One step of a shortest edit script over lines.
private enum LineEdit {
    case equal
    case delete
    case insert
}

private struct RangePair {
    var oldStart: Int
    var oldEnd: Int
    var newStart: Int
    var newEnd: Int
}

private enum DiffTask {
    case range(RangePair)
    case equal(count: Int)
}

/// Line-level Myers diff in linear space, using an explicit stack of regions.
private struct LineDiff {
    let old: [String]
    let new: [String]

    func editScript() -> [LineEdit] {
        var edits: [LineEdit] = []
        var tasks: [DiffTask] = [.range(RangePair(oldStart: 0, oldEnd: old.count, newStart: 0, newEnd: new.count))]
        while let task = tasks.popLast() {
            switch task {
            case .equal(let count):
                appendRange(.equal, count: count, to: &edits)
            case .range(let pair):
                process(pair, tasks: &tasks, edits: &edits)
            }
        }
        return edits
    }

    private func process(_ pair: RangePair, tasks: inout [DiffTask], edits: inout [LineEdit]) {
        let (middle, suffix) = stripCommon(pair, edits: &edits)

        if middle.oldStart == middle.oldEnd {
            appendRange(.insert, count: middle.newEnd - middle.newStart, to: &edits)
            appendRange(.equal, count: suffix, to: &edits)
            return
        }
        if middle.newStart == middle.newEnd {
            appendRange(.delete, count: middle.oldEnd - middle.oldStart, to: &edits)
            appendRange(.equal, count: suffix, to: &edits)
            return
        }

        guard let split = middleSplit(middle),
              split.old != middle.oldStart || split.new != middle.newStart,
              split.old != middle.oldEnd || split.new != middle.newEnd else {
            // No usable split: keep a valid (if not minimal) script.
            appendRange(.delete, count: middle.oldEnd - middle.oldStart, to: &edits)
            appendRange(.insert, count: middle.newEnd - middle.newStart, to: &edits)
            appendRange(.equal, count: suffix, to: &edits)
            return
        }

        tasks.append(.equal(count: suffix))
        tasks.append(.range(RangePair(oldStart: split.old, oldEnd: middle.oldEnd,
                                      newStart: split.new, newEnd: middle.newEnd)))
        tasks.append(.range(RangePair(oldStart: middle.oldStart, oldEnd: split.old,
                                      newStart: middle.newStart, newEnd: split.new)))
    }

    private func stripCommon(_ pair: RangePair, edits: inout [LineEdit]) -> (RangePair, Int) {
        var pair = pair
        while pair.oldStart < pair.oldEnd && pair.newStart < pair.newEnd
            && old[pair.oldStart] == new[pair.newStart] {
            edits.append(.equal)
            pair.oldStart += 1
            pair.newStart += 1
        }
        let oldAfterPrefix = pair.oldEnd
        while pair.oldEnd > pair.oldStart && pair.newEnd > pair.newStart
            && old[pair.oldEnd - 1] == new[pair.newEnd - 1] {
            pair.oldEnd -= 1
            pair.newEnd -= 1
        }
        return (pair, oldAfterPrefix - pair.oldEnd)
    }

    private func appendRange(_ edit: LineEdit, count: Int, to edits: inout [LineEdit]) {
        for _ in 0..<count {
            edits.append(edit)
        }
    }

    /// Finds the middle snake of an optimal path through two differing regions.
    private func middleSplit(_ pair: RangePair) -> (old: Int, new: Int)? {
        let oldCount = pair.oldEnd - pair.oldStart
        let newCount = pair.newEnd - pair.newStart
        let maxDistance = (oldCount + newCount + 1) / 2
        var state = BisectState(old: old, new: new, pair: pair)
        for distance in 0..<maxDistance {
            if let split = state.extendForward(distance: distance) {
                return split
            }
            if let split = state.extendReverse(distance: distance) {
                return split
            }
        }
        return nil
    }
}

/// Forward and reverse furthest-reaching-path state for one Myers bisection.
private struct BisectState {
    let old: [String]
    let new: [String]
    let pair: RangePair
    let oldCount: Int
    let newCount: Int
    let offset: Int
    let delta: Int
    let hasOddDelta: Bool
    var forward: [Int]
    var reverse: [Int]
    var forwardStart = 0
    var forwardEnd = 0
    var reverseStart = 0
    var reverseEnd = 0

    init(old: [String], new: [String], pair: RangePair) {
        self.old = old
        self.new = new
        self.pair = pair
        let oldCount = pair.oldEnd - pair.oldStart
        let newCount = pair.newEnd - pair.newStart
        let maxDistance = (oldCount + newCount + 1) / 2
        let offset = maxDistance + 1
        let delta = oldCount - newCount
        var forward = [Int](repeating: -1, count: 2 * maxDistance + 2)
        var reverse = forward
        forward[offset + 1] = 0
        reverse[offset + 1] = 0
        self.oldCount = oldCount
        self.newCount = newCount
        self.offset = offset
        self.delta = delta
        self.hasOddDelta = delta % 2 != 0
        self.forward = forward
        self.reverse = reverse
    }

    /// Advances the forward path one diagonal and reports an overlap.
    mutating func extendForward(distance: Int) -> (old: Int, new: Int)? {
        var diagonal = -distance + forwardStart
        while diagonal <= distance - forwardEnd {
            let index = offset + diagonal
            let start = furthestX(onDiagonal: diagonal, distance: distance, vector: forward)
            let snake = forwardSnake(oldPosition: start, newPosition: start - diagonal)
            forward[index] = snake.old
            if snake.old > oldCount {
                forwardEnd += 2
            } else if snake.new > newCount {
                forwardStart += 2
            } else if hasOddDelta,
                      let split = forwardOverlap(diagonal: diagonal,
                                                 oldPosition: snake.old,
                                                 newPosition: snake.new) {
                return split
            }
            diagonal += 2
        }
        return nil
    }

    /// Advances the reverse path one diagonal and reports an overlap.
    mutating func extendReverse(distance: Int) -> (old: Int, new: Int)? {
        var diagonal = -distance + reverseStart
        while diagonal <= distance - reverseEnd {
            let index = offset + diagonal
            let start = furthestX(onDiagonal: diagonal, distance: distance, vector: reverse)
            let snake = reverseSnake(oldPosition: start, newPosition: start - diagonal)
            reverse[index] = snake.old
            if snake.old > oldCount {
                reverseEnd += 2
            } else if snake.new > newCount {
                reverseStart += 2
            } else if !hasOddDelta,
                      let split = reverseOverlap(diagonal: diagonal, oldPosition: snake.old) {
                return split
            }
            diagonal += 2
        }
        return nil
    }

    /// Furthest x reachable on `diagonal` from the previous distance's vector.
    private func furthestX(onDiagonal diagonal: Int, distance: Int, vector: [Int]) -> Int {
        let index = offset + diagonal
        if diagonal == -distance {
            return vector[index + 1]
        }
        if diagonal == distance {
            return vector[index - 1] + 1
        }
        if vector[index - 1] < vector[index + 1] {
            return vector[index + 1]
        }
        return vector[index - 1] + 1
    }

    /// Extends a forward snake over equal lines.
    private func forwardSnake(oldPosition: Int, newPosition: Int) -> (old: Int, new: Int) {
        var oldPosition = oldPosition
        var newPosition = newPosition
        while oldPosition < oldCount && newPosition < newCount
            && old[pair.oldStart + oldPosition] == new[pair.newStart + newPosition] {
            oldPosition += 1
            newPosition += 1
        }
        return (oldPosition, newPosition)
    }

    /// Extends a reverse snake over equal lines, walking from the ends.
    private func reverseSnake(oldPosition: Int, newPosition: Int) -> (old: Int, new: Int) {
        var oldPosition = oldPosition
        var newPosition = newPosition
        while oldPosition < oldCount && newPosition < newCount
            && old[pair.oldEnd - oldPosition - 1] == new[pair.newEnd - newPosition - 1] {
            oldPosition += 1
            newPosition += 1
        }
        return (oldPosition, newPosition)
    }

    /// Checks whether the forward path has met the reverse path.
    private func forwardOverlap(diagonal: Int,
                                oldPosition: Int,
                                newPosition: Int) -> (old: Int, new: Int)? {
        let reverseIndex = offset + delta - diagonal
        guard reverseIndex >= 0, reverseIndex < reverse.count,
              reverse[reverseIndex] != -1 else {
            return nil
        }
        guard oldPosition >= oldCount - reverse[reverseIndex] else {
            return nil
        }
        return (pair.oldStart + oldPosition, pair.newStart + newPosition)
    }

    /// Checks whether the reverse path has met the forward path.
    private func reverseOverlap(diagonal: Int, oldPosition: Int) -> (old: Int, new: Int)? {
        let forwardIndex = offset + delta - diagonal
        guard forwardIndex >= 0, forwardIndex < forward.count,
              forward[forwardIndex] != -1 else {
            return nil
        }
        let forwardX = forward[forwardIndex]
        let forwardY = offset + forwardX - forwardIndex
        guard forwardX >= oldCount - oldPosition else {
            return nil
        }
        return (pair.oldStart + forwardX, pair.newStart + forwardY)
    }
}

// MARK: - Display rows

extension TextDiff {
    /// Aligns an edit script into display rows, pairing change blocks.
    private static func displayRows(_ edits: [LineEdit],
                                    oldLines: [String],
                                    newLines: [String]) -> [DiffDisplayRow] {
        var rows: [DiffDisplayRow] = []
        var oldLine = 1
        var newLine = 1
        var index = 0

        while index < edits.count {
            if edits[index] == .equal {
                rows.append(DiffDisplayRow(kind: .equal, oldLine: oldLine, newLine: newLine,
                                           oldText: oldLines[oldLine - 1],
                                           newText: newLines[newLine - 1]))
                oldLine += 1
                newLine += 1
                index += 1
                continue
            }

            var deletes: [Int] = []
            var inserts: [Int] = []
            while index < edits.count && edits[index] != .equal {
                if edits[index] == .delete {
                    deletes.append(oldLine)
                    oldLine += 1
                } else {
                    inserts.append(newLine)
                    newLine += 1
                }
                index += 1
            }

            let paired = min(deletes.count, inserts.count)
            for pair in 0..<paired {
                rows.append(DiffDisplayRow(kind: .replace, oldLine: deletes[pair],
                                           newLine: inserts[pair],
                                           oldText: oldLines[deletes[pair] - 1],
                                           newText: newLines[inserts[pair] - 1]))
            }
            for extra in paired..<deletes.count {
                rows.append(DiffDisplayRow(kind: .delete, oldLine: deletes[extra],
                                           oldText: oldLines[deletes[extra] - 1]))
            }
            for extra in paired..<inserts.count {
                rows.append(DiffDisplayRow(kind: .insert, newLine: inserts[extra],
                                           newText: newLines[inserts[extra] - 1]))
            }
        }
        return rows
    }
}
