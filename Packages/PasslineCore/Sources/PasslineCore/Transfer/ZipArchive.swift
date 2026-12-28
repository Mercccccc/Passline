import Compression
import Foundation

/// Zero-dependency ZIP reader & writer supporting STORED (0) and DEFLATE (8) via Apple's Compression framework.
/// Used for both reading Apple Wallet `.pkpass` archives and creating/reading `.travelpack` share bundles.
public enum ZipArchive {
    public enum ZipError: Error, LocalizedError {
        case invalidArchive
        case unsupportedCompressionMethod(UInt16)
        case decompressionFailed
        case entryNotFound(String)

        public var errorDescription: String? {
            switch self {
            case .invalidArchive:
                return String(localized: "Invalid archive format.", bundle: .module)
            case .unsupportedCompressionMethod(let m):
                let method = Int(m)
                return String(localized: "Unsupported compression method (\(method)).", bundle: .module)
            case .decompressionFailed:
                return String(localized: "Decompression failed.", bundle: .module)
            case .entryNotFound(let name):
                return String(localized: "File not found: \(name)", bundle: .module)
            }
        }
    }

    public struct Entry: Sendable {
        public let path: String
        public let data: Data

        public init(path: String, data: Data) {
            self.path = path
            self.data = data
        }
    }

    // MARK: - Reading

    public static func readEntries(from archiveData: Data) throws -> [String: Data] {
        let bytes = [UInt8](archiveData)
        let count = bytes.count
        guard count >= 22 else { throw ZipError.invalidArchive }

        // Locate End of Central Directory (EOCD) signature 0x06054b50
        let minEOCD = max(0, count - 65_557)
        var eocdOffset: Int?
        var i = count - 22
        while i >= minEOCD {
            if bytes[i] == 0x50 && bytes[i + 1] == 0x4B && bytes[i + 2] == 0x05 && bytes[i + 3] == 0x06 {
                eocdOffset = i
                break
            }
            i -= 1
        }
        guard let eocd = eocdOffset else { throw ZipError.invalidArchive }

        let totalEntries = Int(readUInt16(bytes, at: eocd + 10))
        let cdOffset = Int(readUInt32(bytes, at: eocd + 16))
        guard cdOffset >= 0 && cdOffset < count else { throw ZipError.invalidArchive }

        var result: [String: Data] = [:]
        var cursor = cdOffset

        for _ in 0..<totalEntries {
            guard cursor + 46 <= count,
                  readUInt32(bytes, at: cursor) == 0x02014B50 else {
                throw ZipError.invalidArchive
            }
            let method = readUInt16(bytes, at: cursor + 10)
            let compressedSize = Int(readUInt32(bytes, at: cursor + 20))
            let uncompressedSize = Int(readUInt32(bytes, at: cursor + 24))
            let nameLen = Int(readUInt16(bytes, at: cursor + 28))
            let extraLen = Int(readUInt16(bytes, at: cursor + 30))
            let commentLen = Int(readUInt16(bytes, at: cursor + 32))
            let localHeaderOffset = Int(readUInt32(bytes, at: cursor + 42))

            let nameStart = cursor + 46
            guard nameStart + nameLen <= count else { throw ZipError.invalidArchive }
            let path = String(bytes: bytes[nameStart..<(nameStart + nameLen)], encoding: .utf8) ?? ""
            cursor = nameStart + nameLen + extraLen + commentLen

            // Skip directories
            if path.hasSuffix("/") { continue }

            guard localHeaderOffset + 30 <= count,
                  readUInt32(bytes, at: localHeaderOffset) == 0x04034B50 else {
                throw ZipError.invalidArchive
            }
            let localNameLen = Int(readUInt16(bytes, at: localHeaderOffset + 26))
            let localExtraLen = Int(readUInt16(bytes, at: localHeaderOffset + 28))
            let dataStart = localHeaderOffset + 30 + localNameLen + localExtraLen
            let dataEnd = dataStart + compressedSize
            guard dataStart >= 0 && dataEnd <= count else { throw ZipError.invalidArchive }

            let rawSlice = Data(bytes[dataStart..<dataEnd])
            switch method {
            case 0:
                result[path] = rawSlice
            case 8:
                result[path] = try inflateRaw(rawSlice, expectedSize: max(uncompressedSize, 64))
            default:
                throw ZipError.unsupportedCompressionMethod(method)
            }
        }
        return result
    }

    // MARK: - Writing (STORED or DEFLATE)

    public static func createArchive(entries: [Entry]) -> Data {
        var archive = Data()
        var centralDirectory = Data()

        for entry in entries {
            let nameData = Data(entry.path.utf8)
            let uncompressed = entry.data
            let crc = crc32(uncompressed)

            // Compress with raw deflate when beneficial (> 64 bytes)
            let compressed: Data
            let method: UInt16
            if uncompressed.count > 64, let deflated = deflateRaw(uncompressed), deflated.count < uncompressed.count {
                compressed = deflated
                method = 8
            } else {
                compressed = uncompressed
                method = 0
            }

            let localOffset = UInt32(archive.count)

            // Local File Header
            appendUInt32(&archive, 0x04034B50)
            appendUInt16(&archive, 20) // version needed
            appendUInt16(&archive, 0x0800) // UTF-8 flag
            appendUInt16(&archive, method)
            appendUInt16(&archive, 0) // mod time
            appendUInt16(&archive, 0) // mod date
            appendUInt32(&archive, crc)
            appendUInt32(&archive, UInt32(compressed.count))
            appendUInt32(&archive, UInt32(uncompressed.count))
            appendUInt16(&archive, UInt16(nameData.count))
            appendUInt16(&archive, 0) // extra len
            archive.append(nameData)
            archive.append(compressed)

            // Central Directory Entry
            appendUInt32(&centralDirectory, 0x02014B50)
            appendUInt16(&centralDirectory, 20) // version made by
            appendUInt16(&centralDirectory, 20) // version needed
            appendUInt16(&centralDirectory, 0x0800) // UTF-8 flag
            appendUInt16(&centralDirectory, method)
            appendUInt16(&centralDirectory, 0)
            appendUInt16(&centralDirectory, 0)
            appendUInt32(&centralDirectory, crc)
            appendUInt32(&centralDirectory, UInt32(compressed.count))
            appendUInt32(&centralDirectory, UInt32(uncompressed.count))
            appendUInt16(&centralDirectory, UInt16(nameData.count))
            appendUInt16(&centralDirectory, 0) // extra len
            appendUInt16(&centralDirectory, 0) // comment len
            appendUInt16(&centralDirectory, 0) // disk number
            appendUInt16(&centralDirectory, 0) // internal attrs
            appendUInt32(&centralDirectory, 0) // external attrs
            appendUInt32(&centralDirectory, localOffset)
            centralDirectory.append(nameData)
        }

        let cdOffset = UInt32(archive.count)
        let cdSize = UInt32(centralDirectory.count)
        archive.append(centralDirectory)

        // End of Central Directory Record
        appendUInt32(&archive, 0x06054B50)
        appendUInt16(&archive, 0)
        appendUInt16(&archive, 0)
        appendUInt16(&archive, UInt16(entries.count))
        appendUInt16(&archive, UInt16(entries.count))
        appendUInt32(&archive, cdSize)
        appendUInt32(&archive, cdOffset)
        appendUInt16(&archive, 0) // comment length

        return archive
    }

    // MARK: - Compression & CRC32 Helpers

    private static func inflateRaw(_ data: Data, expectedSize: Int) throws -> Data {
        if data.isEmpty { return Data() }
        var dstSize = max(expectedSize, data.count * 4, 4096)
        for _ in 0..<6 {
            var dst = Data(count: dstSize)
            let decodedCount = dst.withUnsafeMutableBytes { dstPtr in
                data.withUnsafeBytes { srcPtr in
                    guard let dstBase = dstPtr.baseAddress?.assumingMemoryBound(to: UInt8.self),
                          let srcBase = srcPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                        return 0
                    }
                    return compression_decode_buffer(
                        dstBase,
                        dstSize,
                        srcBase,
                        data.count,
                        nil,
                        COMPRESSION_ZLIB
                    )
                }
            }
            if decodedCount > 0 && decodedCount < dstSize {
                dst.count = decodedCount
                return dst
            }
            if decodedCount == dstSize && expectedSize == dstSize {
                dst.count = decodedCount
                return dst
            }
            dstSize *= 4
        }
        throw ZipError.decompressionFailed
    }

    private static func deflateRaw(_ data: Data) -> Data? {
        let dstCapacity = max(data.count + 256, 1024)
        var dst = Data(count: dstCapacity)
        let encodedCount = dst.withUnsafeMutableBytes { dstPtr in
            data.withUnsafeBytes { srcPtr in
                guard let dstBase = dstPtr.baseAddress?.assumingMemoryBound(to: UInt8.self),
                      let srcBase = srcPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                    return 0
                }
                return compression_encode_buffer(
                    dstBase,
                    dstCapacity,
                    srcBase,
                    data.count,
                    nil,
                    COMPRESSION_ZLIB
                )
            }
        }
        guard encodedCount > 0 else { return nil }
        dst.count = encodedCount
        return dst
    }

    private static let crcTable: [UInt32] = (0..<256).map { i in
        var c = UInt32(i)
        for _ in 0..<8 {
            c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
        }
        return c
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            let idx = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = crcTable[idx] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }

    private static func readUInt16(_ bytes: [UInt8], at offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private static func readUInt32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }

    private static func appendUInt16(_ data: inout Data, _ value: UInt16) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private static func appendUInt32(_ data: inout Data, _ value: UInt32) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }
}
