import CoreFoundation
import Foundation

enum JSONValue: Sendable, Equatable {
    case string(String)
    case number(String)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    var string: String? {
        switch self {
        case .string(let value):
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        case .number(let value):
            return value
        case .bool(let value):
            return value ? "1" : "0"
        default:
            return nil
        }
    }

    var object: [String: JSONValue]? {
        if case .object(let object) = self { return object }
        return nil
    }

    var array: [JSONValue]? {
        if case .array(let array) = self { return array }
        return nil
    }

    subscript(key: String) -> JSONValue? {
        object?[key]
    }

    static func parse(_ data: Data) throws -> JSONValue {
        let object = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        return convert(object)
    }

    static func convert(_ any: Any) -> JSONValue {
        if any is NSNull { return .null }
        if let string = any as? String { return .string(string) }
        if let number = any as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return .bool(number.boolValue)
            }
            return .number(canonicalNumber(number))
        }
        if let dictionary = any as? [String: Any] {
            return .object(dictionary.mapValues(convert))
        }
        if let array = any as? [Any] {
            return .array(array.map(convert))
        }
        return .null
    }

    private static func canonicalNumber(_ number: NSNumber) -> String {
        let double = number.doubleValue
        if double.rounded() == double, abs(double) < 9_007_199_254_740_992 {
            return String(number.int64Value)
        }
        return String(double)
    }
}

enum XtreamText {
    static func decode(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if trimmed.contains(" ") || trimmed.contains("\n") { return trimmed }
        guard let data = Data(base64Encoded: trimmed),
              let text = String(data: data, encoding: .utf8),
              !text.isEmpty,
              text.unicodeScalars.allSatisfy({ scalar in
                  scalar.value == 9 || scalar.value == 10 || scalar.value == 13 || scalar.value >= 32
              })
        else { return trimmed }
        return text
    }

    static func durationSeconds(_ raw: String?) -> Int? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        if let seconds = Int(trimmed) { return seconds }
        if let seconds = Double(trimmed), seconds.isFinite { return Int(seconds) }
        let parts = trimmed.split(separator: ":").compactMap { Int($0) }
        if parts.count == 3 { return parts[0] * 3600 + parts[1] * 60 + parts[2] }
        if parts.count == 2 { return parts[0] * 60 + parts[1] }
        return nil
    }
}
