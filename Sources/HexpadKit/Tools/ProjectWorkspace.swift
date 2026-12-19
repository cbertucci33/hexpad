import Foundation

public enum ProjectWorkspaceError: Error, Equatable {
    case invalidXML
}

/// A node in a project workspace tree: either a container (folder) or a file leaf.
public final class ProjectNode: Equatable {
    public let id: UUID
    public var name: String
    /// Absolute or relative file path; nil for containers.
    public var path: String?
    public var children: [ProjectNode]
    public var isContainer: Bool

    public init(id: UUID = UUID(),
                name: String,
                path: String? = nil,
                children: [ProjectNode] = [],
                isContainer: Bool) {
        self.id = id
        self.name = name
        self.path = path
        self.children = children
        self.isContainer = isContainer
    }

    public static func == (lhs: ProjectNode, rhs: ProjectNode) -> Bool {
        lhs.name == rhs.name
            && lhs.path == rhs.path
            && lhs.isContainer == rhs.isContainer
            && lhs.children == rhs.children
    }

    /// Deep copy with fresh node identities preserved as-is (same ids) for structural moves,
    /// or callers can pass new ids. Default copies keep ids.
    public func deepCopy() -> ProjectNode {
        let rootCopy = ProjectNode(id: id,
                                   name: name,
                                   path: path,
                                   children: [],
                                   isContainer: isContainer)
        var stack: [(original: ProjectNode, copy: ProjectNode)] = [(self, rootCopy)]
        while let pair = stack.popLast() {
            pair.copy.children = pair.original.children.map {
                ProjectNode(id: $0.id,
                            name: $0.name,
                            path: $0.path,
                            children: [],
                            isContainer: $0.isContainer)
            }
            for (originalChild, copiedChild) in zip(pair.original.children, pair.copy.children).reversed() {
                stack.append((originalChild, copiedChild))
            }
        }
        return rootCopy
    }
}

/// A Notepad++-style project workspace (`.wkspc`) holding a tree of containers and file paths.
public struct ProjectWorkspace: Equatable {
    public var name: String
    public var roots: [ProjectNode]

    public init(name: String = "Project", roots: [ProjectNode] = []) {
        self.name = name
        self.roots = roots
    }

    // MARK: - Parse

    public static func parse(xml: String) throws -> ProjectWorkspace {
        guard let data = xml.data(using: .utf8) else {
            throw ProjectWorkspaceError.invalidXML
        }
        return try parse(data: data)
    }

    public static func parse(data: Data) throws -> ProjectWorkspace {
        let parser = XMLParser(data: data)
        let delegate = ParserDelegate()
        parser.delegate = delegate
        parser.shouldProcessNamespaces = false
        parser.shouldReportNamespacePrefixes = false
        let ok = parser.parse()
        if let result = delegate.result {
            return result
        }
        _ = ok
        throw ProjectWorkspaceError.invalidXML
    }

    // MARK: - Serialize

    public func xmlDocument() -> String {
        var lines: [String] = []
        lines.append("<?xml version=\"1.0\" encoding=\"UTF-8\"?>")
        lines.append("<project name=\"\(Self.escapeAttribute(name))\">")
        for node in roots {
            lines.append(contentsOf: Self.serialize(node: node, indent: 1))
        }
        lines.append("</project>")
        return lines.joined(separator: "\n") + "\n"
    }

    private static func serialize(node: ProjectNode, indent: Int) -> [String] {
        var lines: [String] = []
        enum Item {
            case node(ProjectNode, Int)
            case closeContainer(String)
        }
        var stack: [Item] = [.node(node, indent)]
        while let item = stack.popLast() {
            switch item {
            case .node(let current, let depth):
                let pad = String(repeating: "    ", count: depth)
                if current.isContainer {
                    lines.append("\(pad)<container name=\"\(escapeAttribute(current.name))\">")
                    stack.append(.closeContainer(pad))
                    for child in current.children.reversed() {
                        stack.append(.node(child, depth + 1))
                    }
                } else {
                    let path = escapeAttribute(current.path ?? current.name)
                    lines.append("\(pad)<file name=\"\(path)\"/>")
                }
            case .closeContainer(let pad):
                lines.append("\(pad)</container>")
            }
        }
        return lines
    }

    private static func escapeAttribute(_ value: String) -> String {
        var result = ""
        result.reserveCapacity(value.count)
        for ch in value {
            switch ch {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            case "'": result += "&apos;"
            default: result.append(ch)
            }
        }
        return result
    }

    // MARK: - File IO

    public static func load(from url: URL) throws -> ProjectWorkspace {
        let data = try Data(contentsOf: url)
        return try parse(data: data)
    }

    public func save(to url: URL) throws {
        let data = Data(xmlDocument().utf8)
        try data.write(to: url, options: .atomic)
    }

    // MARK: - Queries

    /// Flattened file paths in display order.
    public var allFilePaths: [String] {
        var result: [String] = []
        var stack: [ProjectNode] = Array(roots.reversed())
        while let node = stack.popLast() {
            if node.isContainer {
                for child in node.children.reversed() {
                    stack.append(child)
                }
            } else if let path = node.path {
                result.append(path)
            }
        }
        return result
    }

    public func node(withID id: UUID) -> ProjectNode? {
        var stack: [ProjectNode] = Array(roots.reversed())
        while let node = stack.popLast() {
            if node.id == id { return node }
            for child in node.children.reversed() {
                stack.append(child)
            }
        }
        return nil
    }

    // MARK: - Mutations

    @discardableResult
    public mutating func addContainer(named name: String, to parentID: UUID?) -> ProjectNode {
        let node = ProjectNode(name: name, path: nil, children: [], isContainer: true)
        insert(node: node, to: parentID)
        return node
    }

    @discardableResult
    public mutating func addFile(path: String, to parentID: UUID?) -> ProjectNode {
        let name = URL(fileURLWithPath: path).lastPathComponent
        let node = ProjectNode(name: name.isEmpty ? path : name,
                               path: path,
                               children: [],
                               isContainer: false)
        insert(node: node, to: parentID)
        return node
    }

    @discardableResult
    public mutating func remove(id: UUID) -> Bool {
        Self.removeNode(id: id, from: &roots)
    }

    @discardableResult
    public mutating func rename(id: UUID, to newName: String) -> Bool {
        guard let node = node(withID: id) else { return false }
        node.name = newName
        return true
    }

    @discardableResult
    public mutating func moveUp(id: UUID) -> Bool {
        move(id: id, offset: -1)
    }

    @discardableResult
    public mutating func moveDown(id: UUID) -> Bool {
        move(id: id, offset: 1)
    }

    // MARK: - Helpers

    private mutating func insert(node newNode: ProjectNode, to parentID: UUID?) {
        guard let parentID, let parent = node(withID: parentID), parent.isContainer else {
            roots.append(newNode)
            return
        }
        parent.children.append(newNode)
    }

    @discardableResult
    private static func removeNode(id: UUID, from nodes: inout [ProjectNode]) -> Bool {
        if let idx = nodes.firstIndex(where: { $0.id == id }) {
            nodes.remove(at: idx)
            return true
        }
        var stack: [ProjectNode] = Array(nodes.reversed())
        while let node = stack.popLast() {
            if let idx = node.children.firstIndex(where: { $0.id == id }) {
                node.children.remove(at: idx)
                return true
            }
            for child in node.children.reversed() {
                stack.append(child)
            }
        }
        return false
    }

    @discardableResult
    private mutating func move(id: UUID, offset: Int) -> Bool {
        if Self.moveInArray(id: id, offset: offset, nodes: &roots) {
            return true
        }
        for node in roots {
            if Self.moveInDescendants(id: id, offset: offset, node: node) {
                return true
            }
        }
        return false
    }

    private static func moveInDescendants(id: UUID, offset: Int, node: ProjectNode) -> Bool {
        var stack: [ProjectNode] = [node]
        while let current = stack.popLast() {
            if moveInArray(id: id, offset: offset, nodes: &current.children) {
                return true
            }
            for child in current.children.reversed() {
                stack.append(child)
            }
        }
        return false
    }

    @discardableResult
    private static func moveInArray(id: UUID, offset: Int, nodes: inout [ProjectNode]) -> Bool {
        guard let idx = nodes.firstIndex(where: { $0.id == id }) else { return false }
        let newIndex = idx + offset
        guard nodes.indices.contains(newIndex) else { return false }
        let item = nodes.remove(at: idx)
        nodes.insert(item, at: newIndex)
        return true
    }
}

// MARK: - XMLParser delegate

private final class ParserDelegate: NSObject, XMLParserDelegate {
    var result: ProjectWorkspace?
    private var stack: [ProjectNode] = []
    private var roots: [ProjectNode] = []
    private var projectName: String?
    private var sawProject = false
    private var isValid = true

    func parser(_ parser: XMLParser,
                didStartElement elementName: String,
                namespaceURI: String?,
                qualifiedName qName: String?,
                attributes attributeDict: [String: String] = [:]) {
        guard isValid else { return }
        switch elementName {
        case "project":
            if sawProject {
                // Nested project is malformed for our shape.
                isValid = false
                return
            }
            sawProject = true
            projectName = attributeDict["name"] ?? "Project"
        case "container":
            guard sawProject else { isValid = false; return }
            let name = attributeDict["name"] ?? "Folder"
            let node = ProjectNode(name: name, path: nil, children: [], isContainer: true)
            stack.append(node)
        case "file":
            guard sawProject else { isValid = false; return }
            guard let path = attributeDict["name"], !path.isEmpty else {
                // Skip file entries without a name attribute.
                return
            }
            let name = URL(fileURLWithPath: path).lastPathComponent
            let node = ProjectNode(name: name.isEmpty ? path : name,
                                   path: path,
                                   children: [],
                                   isContainer: false)
            if let parent = stack.last {
                parent.children.append(node)
            } else {
                roots.append(node)
            }
        default:
            // Unknown elements are skipped (but their children may still be seen;
            // we just don't create nodes for them).
            break
        }
    }

    func parser(_ parser: XMLParser,
                didEndElement elementName: String,
                namespaceURI: String?,
                qualifiedName qName: String?) {
        guard isValid else { return }
        switch elementName {
        case "container":
            guard let node = stack.popLast() else { return }
            if let parent = stack.last {
                parent.children.append(node)
            } else {
                roots.append(node)
            }
        case "project":
            if sawProject {
                result = ProjectWorkspace(name: projectName ?? "Project", roots: roots)
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) {
        isValid = false
        result = nil
    }

    func parser(_ parser: XMLParser, validationErrorOccurred validationError: Error) {
        isValid = false
        result = nil
    }
}
