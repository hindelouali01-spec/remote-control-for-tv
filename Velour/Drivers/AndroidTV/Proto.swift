import Foundation

/// Just enough Protocol Buffers to speak the Android TV Remote v2 protocol
/// (no code generation, no dependencies).
struct ProtoWriter {
    private(set) var data = Data()

    mutating func varint(_ value: UInt64) {
        var v = value
        while v >= 0x80 {
            data.append(UInt8(v & 0x7F) | 0x80)
            v >>= 7
        }
        data.append(UInt8(v))
    }

    mutating func field(_ number: Int, varint value: UInt64) {
        varint(UInt64(number << 3 | 0))
        varint(value)
    }

    mutating func field(_ number: Int, int value: Int) {
        // Negative int32 values are sign-extended to 64 bits in protobuf.
        field(number, varint: UInt64(bitPattern: Int64(value)))
    }

    mutating func field(_ number: Int, bytes value: Data) {
        varint(UInt64(number << 3 | 2))
        varint(UInt64(value.count))
        data.append(value)
    }

    mutating func field(_ number: Int, string value: String) {
        field(number, bytes: Data(value.utf8))
    }

    mutating func field(_ number: Int, message build: (inout ProtoWriter) -> Void) {
        var inner = ProtoWriter()
        build(&inner)
        field(number, bytes: inner.data)
    }

    /// Length-delimited frame as used on the wire (varint length + message).
    var framed: Data {
        var w = ProtoWriter()
        w.varint(UInt64(data.count))
        return w.data + data
    }
}

enum ProtoValue {
    case varint(UInt64)
    case bytes(Data)
    case fixed64(UInt64)
    case fixed32(UInt32)

    var uint: UInt64? { if case .varint(let v) = self { return v } else { return nil } }
    var int: Int? { uint.map { Int(Int64(bitPattern: $0)) } }
    var data: Data? { if case .bytes(let d) = self { return d } else { return nil } }
    var string: String? { data.flatMap { String(data: $0, encoding: .utf8) } }
    var message: ProtoMessage? { data.flatMap(ProtoMessage.init) }
}

struct ProtoMessage {
    private(set) var fields: [(Int, ProtoValue)] = []

    init?(_ data: Data) {
        let bytes = [UInt8](data)
        var i = 0
        func readVarint() -> UInt64? {
            var result: UInt64 = 0
            var shift: UInt64 = 0
            while i < bytes.count {
                let b = bytes[i]; i += 1
                result |= UInt64(b & 0x7F) << shift
                if b & 0x80 == 0 { return result }
                shift += 7
                if shift > 63 { return nil }
            }
            return nil
        }
        while i < bytes.count {
            guard let key = readVarint() else { return nil }
            let number = Int(key >> 3)
            switch key & 7 {
            case 0:
                guard let v = readVarint() else { return nil }
                fields.append((number, .varint(v)))
            case 1:
                guard i + 8 <= bytes.count else { return nil }
                var v: UInt64 = 0
                for k in 0..<8 { v |= UInt64(bytes[i + k]) << (8 * UInt64(k)) }
                i += 8
                fields.append((number, .fixed64(v)))
            case 2:
                guard let len = readVarint(), i + Int(len) <= bytes.count else { return nil }
                fields.append((number, .bytes(Data(bytes[i..<i + Int(len)]))))
                i += Int(len)
            case 5:
                guard i + 4 <= bytes.count else { return nil }
                var v: UInt32 = 0
                for k in 0..<4 { v |= UInt32(bytes[i + k]) << (8 * UInt32(k)) }
                i += 4
                fields.append((number, .fixed32(v)))
            default:
                return nil
            }
        }
    }

    subscript(_ number: Int) -> ProtoValue? {
        fields.first { $0.0 == number }?.1
    }

    func has(_ number: Int) -> Bool { self[number] != nil }
}

/// Splits a TCP byte stream into varint-length-prefixed messages.
struct ProtoFrameBuffer {
    private var buffer = Data()

    mutating func append(_ data: Data) -> [Data] {
        buffer.append(data)
        var out: [Data] = []
        while true {
            let bytes = [UInt8](buffer)
            var len: UInt64 = 0, shift: UInt64 = 0, i = 0, complete = false
            while i < bytes.count && i < 10 {
                let b = bytes[i]; i += 1
                len |= UInt64(b & 0x7F) << shift
                if b & 0x80 == 0 { complete = true; break }
                shift += 7
            }
            guard complete, bytes.count >= i + Int(len) else { break }
            out.append(Data(bytes[i..<i + Int(len)]))
            buffer = Data(bytes[(i + Int(len))...])
        }
        return out
    }
}
