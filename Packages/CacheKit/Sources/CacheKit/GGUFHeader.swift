import Foundation

/// Reads string and integer metadata from the start of a GGUF file.
/// Input may be cut off or malformed; parsing then stops and keeps what was read so far.
struct GGUFHeader {
    private var strings: [String: String] = [:]
    private var integers: [String: Int] = [:]

    func string(_ key: String) -> String? { strings[key] }
    func integer(_ key: String) -> Int? { integers[key] }

    init?(data: Data) {
        var reader = ByteReader(data: data)
        guard reader.bytes(4) == Data("GGUF".utf8), let version = reader.integer(UInt32.self), version >= 2,
              reader.integer(UInt64.self) != nil, let count = reader.integer(UInt64.self) else { return nil }
        for _ in 0..<min(count, 100_000) {
            guard let key = reader.string(), let type = reader.integer(UInt32.self), read(key, type, &reader) else { return }
        }
    }

    private mutating func read(_ key: String, _ type: UInt32, _ reader: inout ByteReader) -> Bool {
        switch type {
        case 8:
            guard let value = reader.string() else { return false }
            strings[key] = value
        case 9:
            return skipArray(&reader)
        default:
            let value: Int? = switch type {
            case 0: reader.integer(UInt8.self).map(Int.init)
            case 1: reader.integer(Int8.self).map(Int.init)
            case 2: reader.integer(UInt16.self).map(Int.init)
            case 3: reader.integer(Int16.self).map(Int.init)
            case 4: reader.integer(UInt32.self).map(Int.init)
            case 5: reader.integer(Int32.self).map(Int.init)
            case 10: reader.integer(UInt64.self).flatMap(Int.init(exactly:))
            case 11: reader.integer(Int64.self).map(Int.init)
            default: nil
            }
            if let value { integers[key] = value; return true }
            guard let width = Self.width(type) else { return false }
            return reader.skip(width)
        }
        return true
    }

    private func skipArray(_ reader: inout ByteReader) -> Bool {
        guard let type = reader.integer(UInt32.self), let count = reader.integer(UInt64.self) else { return false }
        if type == 8 {
            for _ in 0..<count { guard reader.skipString() else { return false } }
            return true
        }
        guard let width = Self.width(type), let total = Int(exactly: count) else { return false }
        let (length, overflow) = total.multipliedReportingOverflow(by: width)
        return !overflow && reader.skip(length)
    }

    private static func width(_ type: UInt32) -> Int? {
        switch type {
        case 0, 1, 7: 1
        case 2, 3: 2
        case 4, 5, 6: 4
        case 10, 11, 12: 8
        default: nil
        }
    }
}

private struct ByteReader {
    let data: Data
    private var offset = 0

    init(data: Data) { self.data = data }

    mutating func skip(_ count: Int) -> Bool {
        guard count >= 0, count <= data.count - offset else { return false }
        offset += count
        return true
    }

    mutating func bytes(_ count: Int) -> Data? {
        let start = data.startIndex + offset
        return skip(count) ? data[start..<start + count] : nil
    }

    mutating func integer<T: FixedWidthInteger>(_: T.Type) -> T? {
        guard let raw = bytes(MemoryLayout<T>.size) else { return nil }
        return raw.withUnsafeBytes { T(littleEndian: $0.loadUnaligned(as: T.self)) }
    }

    mutating func string() -> String? {
        guard let length = integer(UInt64.self).flatMap(Int.init(exactly:)), let raw = bytes(length) else { return nil }
        return String(decoding: raw, as: UTF8.self)
    }

    mutating func skipString() -> Bool {
        guard let length = integer(UInt64.self).flatMap(Int.init(exactly:)) else { return false }
        return skip(length)
    }
}
