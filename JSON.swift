import Foundation

enum JSON: Equatable {
    struct Member: Equatable {
        let key: String
        var value: JSON
    }

    case object([Member])
    case array([JSON])
    case scalar(String)

    init?(_ data: Data) {
        guard (try? JSONSerialization.jsonObject(with: data)) != nil else { return nil }
        var reader = Reader(bytes: Array(data))
        guard let value = reader.value(), reader.isAtEnd else { return nil }
        self = value
    }

    init(_ text: String) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        self = .scalar(String(decoding: (try? encoder.encode(text)) ?? Data("\"\"".utf8), as: UTF8.self))
    }

    var string: String? {
        guard case .scalar(let token) = self, token.hasPrefix("\"") else { return nil }
        return try? JSONDecoder().decode(String.self, from: Data(token.utf8))
    }

    var members: [Member]? {
        if case .object(let members) = self { members } else { nil }
    }

    var items: [JSON]? {
        if case .array(let items) = self { items } else { nil }
    }

    subscript(key: String) -> JSON? {
        get { members?.first { $0.key == key }?.value }
        set {
            guard var members else { return }
            let index = members.firstIndex { $0.key == key }
            switch (index, newValue) {
            case (let index?, let value?): members[index].value = value
            case (let index?, nil): members.remove(at: index)
            case (nil, let value?): members.append(Member(key: key, value: value))
            case (nil, nil): break
            }
            self = .object(members)
        }
    }

    func text(indent: String = "") -> String {
        let inner = indent + "  "
        switch self {
        case .scalar(let token): return token
        case .array(let items):
            guard !items.isEmpty else { return "[]" }
            return "[\n" + items.map { inner + $0.text(indent: inner) }.joined(separator: ",\n") + "\n\(indent)]"
        case .object(let members):
            guard !members.isEmpty else { return "{}" }
            let lines = members.map { "\(inner)\(JSON($0.key).text()): \($0.value.text(indent: inner))" }
            return "{\n" + lines.joined(separator: ",\n") + "\n\(indent)}"
        }
    }
}

private struct Reader {
    let bytes: [UInt8]
    var index = 0

    var isAtEnd: Bool {
        mutating get { skipSpace(); return index == bytes.count }
    }

    mutating func skipSpace() {
        while index < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[index]) { index += 1 }
    }

    mutating func take(_ character: Character) -> Bool {
        skipSpace()
        guard index < bytes.count, bytes[index] == character.asciiValue else { return false }
        index += 1
        return true
    }

    mutating func value() -> JSON? {
        if take("{") { return object() }
        if take("[") { return array() }
        return token().map(JSON.scalar)
    }

    mutating func object() -> JSON? {
        var members: [JSON.Member] = []
        if take("}") { return .object(members) }
        repeat {
            guard let key = token().map(JSON.scalar)?.string, take(":"), let value = value() else { return nil }
            members.append(JSON.Member(key: key, value: value))
        } while take(",")
        return take("}") ? .object(members) : nil
    }

    mutating func array() -> JSON? {
        var items: [JSON] = []
        if take("]") { return .array(items) }
        repeat {
            guard let value = value() else { return nil }
            items.append(value)
        } while take(",")
        return take("]") ? .array(items) : nil
    }

    mutating func token() -> String? {
        skipSpace()
        let start = index
        if index < bytes.count, bytes[index] == UInt8(ascii: "\"") {
            index += 1
            while index < bytes.count, bytes[index] != UInt8(ascii: "\"") {
                index += bytes[index] == UInt8(ascii: "\\") ? 2 : 1
            }
            guard index < bytes.count else { return nil }
            index += 1
        } else {
            let ends = Array(",:{}[]\" \t\n\r".utf8)
            while index < bytes.count, !ends.contains(bytes[index]) { index += 1 }
        }
        return index > start ? String(decoding: bytes[start..<index], as: UTF8.self) : nil
    }
}
