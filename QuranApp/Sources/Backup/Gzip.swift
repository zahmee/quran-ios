import Compression
import Foundation

/// In-memory gzip (RFC 1952) with CRC32 verification — the backup container (spec 04 §9.1).
enum Gzip {
    private static let table: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = c & 1 != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func crc32(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for b in data { c = table[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFF_FFFF
    }

    private static func process(_ input: Data, _ op: compression_stream_operation, limit: Int) throws -> Data {
        let stream = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { stream.deallocate() }
        guard compression_stream_init(stream, op, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else { throw CocoaError(.fileReadCorruptFile) }
        defer { compression_stream_destroy(stream) }
        let chunk = 64 * 1024
        let dst = UnsafeMutablePointer<UInt8>.allocate(capacity: chunk)
        defer { dst.deallocate() }
        var out = Data()
        try input.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            stream.pointee.src_ptr = raw.bindMemory(to: UInt8.self).baseAddress ?? UnsafePointer(dst)
            stream.pointee.src_size = input.count
            while true {
                stream.pointee.dst_ptr = dst
                stream.pointee.dst_size = chunk
                let status = compression_stream_process(stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                out.append(dst, count: chunk - stream.pointee.dst_size)
                if out.count > limit { throw CocoaError(.fileReadTooLarge) }
                if status == COMPRESSION_STATUS_END { return }
                if status != COMPRESSION_STATUS_OK { throw CocoaError(.fileReadCorruptFile) }
            }
        }
        return out
    }

    static func compress(_ data: Data) throws -> Data {
        var out = Data([0x1F, 0x8B, 0x08, 0x00, 0, 0, 0, 0, 0x00, 0xFF])
        out.append(try process(data, COMPRESSION_STREAM_ENCODE, limit: .max))
        var crc = crc32(data).littleEndian, size = UInt32(truncatingIfNeeded: data.count).littleEndian
        out.append(Data(bytes: &crc, count: 4))
        out.append(Data(bytes: &size, count: 4))
        return out
    }

    /// Throws on a bad header, a truncated stream, a CRC/size mismatch, or more than `limit` bytes.
    static func decompress(_ gz: Data, limit: Int) throws -> Data {
        let d = [UInt8](gz)
        guard d.count > 18, d[0] == 0x1F, d[1] == 0x8B, d[2] == 8 else { throw CocoaError(.fileReadCorruptFile) }
        let flags = d[3]
        var offset = 10
        if flags & 0x04 != 0 { offset += 2 + Int(d[offset]) | Int(d[offset + 1]) << 8 }
        if flags & 0x08 != 0 { while offset < d.count, d[offset] != 0 { offset += 1 }; offset += 1 }
        if flags & 0x10 != 0 { while offset < d.count, d[offset] != 0 { offset += 1 }; offset += 1 }
        if flags & 0x02 != 0 { offset += 2 }
        guard offset < d.count - 8 else { throw CocoaError(.fileReadCorruptFile) }
        let body = gz.subdata(in: (gz.startIndex + offset)..<(gz.endIndex - 8))
        let out = try process(body, COMPRESSION_STREAM_DECODE, limit: limit)
        let n = d.count
        let crc = UInt32(d[n - 8]) | UInt32(d[n - 7]) << 8 | UInt32(d[n - 6]) << 16 | UInt32(d[n - 5]) << 24
        let size = UInt32(d[n - 4]) | UInt32(d[n - 3]) << 8 | UInt32(d[n - 2]) << 16 | UInt32(d[n - 1]) << 24
        guard crc == crc32(out), size == UInt32(truncatingIfNeeded: out.count) else { throw CocoaError(.fileReadCorruptFile) }
        return out
    }
}
