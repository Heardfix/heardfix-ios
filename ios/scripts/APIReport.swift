// Turns the dump of `swift-api-digester -dump-sdk` given as argument into the
// API report of api/: one line per public declaration, conformance and member,
// sorted, so that a merge request shows its API changes and the CI tells a
// removed or changed line from an added one. See scripts/api-report.sh.
import Foundation

typealias Node = [String: Any]

/// What a dump holds that is no symbol an app calls: how the compiler stores a
/// declaration, and the conformances every type has. The dump has no `async`,
/// and names a global actor such as `@MainActor` `@Custom` only.
let ignoredAttributes: Set<String> = ["Available", "DiscardableResult", "HasInitialValue", "HasStorage", "Implements", "Inlinable", "Preconcurrency", "Semantics", "Transparent"]
let ignoredConformances: Set<String> = ["Copyable", "Escapable", "SendableMetatype"]

func children(_ node: Node, _ key: String = "children") -> [Node] {
    node[key] as? [Node] ?? []
}

func string(_ node: Node, _ key: String) -> String {
    node[key] as? String ?? ""
}

/// `package` declarations, and those the compiler writes itself, which their
/// conformances already name.
func isPublic(_ node: Node) -> Bool {
    node["declKind"] != nil && node["isInternal"] as? Bool != true && node["implicit"] as? Bool != true
        && string(node, "declKind") != "Import"
}

func modifiers(_ node: Node) -> String {
    let attributes = (node["declAttributes"] as? [String] ?? []).filter { !ignoredAttributes.contains($0) }.map { "@\($0)" }
    let availability = node.keys.filter { $0.hasPrefix("intro_") }.sorted().map { "@available(\($0.dropFirst("intro_".count)) \(node[$0]!))" }
    let flags = [
        node["static"] as? Bool == true ? "static" : nil,
        node["throwing"] as? Bool == true ? "throws" : nil,
        node["funcSelfKind"].flatMap { $0 as? String == "Mutating" ? "mutating" : nil },
        node["init_kind"].flatMap { $0 as? String == "Convenience" ? "convenience" : nil },
    ].compactMap { $0 }
    return (availability + attributes + flags).map { "\($0) " }.joined()
}

func typeName(_ node: Node) -> String {
    string(node, "printedName") + (node["hasDefaultArg"] as? Bool == true ? " = default" : "")
}

/// `name(label:other:)` with the types the dump lists after the result.
func signature(_ node: Node) -> String {
    let types = children(node)
    let printedName = string(node, "printedName")
    guard let open = printedName.firstIndex(of: "(") else {
        return "\(printedName): \(types.map(typeName).joined(separator: ", "))"
    }
    let labels = printedName[printedName.index(after: open)...].dropLast().split(separator: ":", omittingEmptySubsequences: false).dropLast()
    let parameters = zip(labels, types.dropFirst()).map { "\($0): \(typeName($1))" }
    let result = types.first.map { " -> \(typeName($0))" } ?? ""
    return "\(printedName[..<open])(\(parameters.joined(separator: ", ")))\(result)"
}

func declaration(_ node: Node, path: String) -> String {
    let kind = string(node, "declKind")
    let generics = string(node, "genericSig")
    switch kind {
    case "Var":
        let accessors = children(node, "accessors").map { string($0, "accessorKind") }.joined(separator: " ")
        let binding = node["isLet"] as? Bool == true ? "let" : "var"
        return "\(modifiers(node))\(binding) \(path): \(children(node).first.map(typeName) ?? "") { \(accessors) }"
    case "Func", "Constructor", "Subscript", "EnumElement":
        return "\(modifiers(node))\(kind.lowercased()) \(path.dropLast(string(node, "printedName").count))\(signature(node))\(generics)"
    default:
        let aliased = kind == "TypeAlias" ? children(node).first.map { " = \(typeName($0))" } ?? "" : ""
        let rawType = node["enumRawTypeName"].map { ": \($0)" } ?? ""
        return "\(modifiers(node))\(kind.lowercased()) \(path)\(generics)\(rawType)\(aliased)"
    }
}

/// A type, then its conformances and its members, each line naming the type.
func lines(_ node: Node, parent: String) -> [String] {
    let name = string(node, "printedName")
    let path = parent.isEmpty ? name : "\(parent).\(name)"
    let conformances = children(node, "conformances").map { string($0, "printedName") }.filter { !ignoredConformances.contains($0) }
    let members = children(node).filter(isPublic).sorted { string($0, "printedName") < string($1, "printedName") }
    return [declaration(node, path: path)]
        + conformances.sorted().map { "\(path) conforms to \($0)" }
        + members.flatMap { lines($0, parent: path) }
}

let dump = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))) as! Node
let root = dump["ABIRoot"] as! Node
let declarations = children(root).filter(isPublic).sorted { string($0, "printedName") < string($1, "printedName") }
print(declarations.flatMap { lines($0, parent: string(root, "name")) }.joined(separator: "\n"))
