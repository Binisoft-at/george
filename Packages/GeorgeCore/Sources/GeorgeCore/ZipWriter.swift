// Copied unchanged from Nina (NinaCore/ZipWriter.swift): the zip of testing notes.
import Foundation

/// A small ZIP writer (Nina: the AI package; George: testing notes): every file is STORED (no compression – the photos are
/// JPEGs already), with its CRC-32, a local header before its bytes, then the central directory
/// and the end record. Names are UTF-8 (general purpose bit 11), so "Müsli.jpg" stays readable.
/// The same files with the same date give the same bytes. No ZIP64: at most 65,535 files and
/// 4 GB, far more than a package of photos needs.
///
/// The bytes go to `write` as they are made, so a package of photos is never held in memory at
/// once: the app writes into a file, a test collects them in `Data` (`archive`).
public final class ZipWriter {
    public enum Failure: Error, Equatable {
        /// An empty name, one starting with "/", or one with a "." or ".." part.
        case badName(String)
        /// The same name twice.
        case duplicateName(String)
        /// More than 65,535 files or more than 4 GB.
        case tooLarge
        /// `add` after `finish`.
        case finished
    }

    private struct Record {
        let name: Data
        let crc: UInt32
        let size: UInt32
        let offset: UInt32
    }

    private let write: (Data) throws -> Void
    private let time: UInt16
    private let date: UInt16
    private var records: [Record] = []
    private var names = Set<String>()
    private var offset: UInt64 = 0
    private var isFinished = false

    /// `modified`: the date every file gets, as the clock showed it in `timeZone` (ZIP stores
    /// local time, to two seconds; dates before 1980 become 1980-01-01).
    public init(modified: Date, timeZone: TimeZone = .current, write: @escaping (Data) throws -> Void) {
        let dos = ZipWriter.dosDateTime(modified, timeZone: timeZone)
        self.time = dos.time
        self.date = dos.date
        self.write = write
    }

    /// Adds one file. `path` uses "/" between folders ("photos/01.jpg"); folders aren't added
    /// on their own – unzip tools make them from the paths.
    public func add(_ path: String, data: Data) throws {
        guard !isFinished else { throw Failure.finished }
        try ZipWriter.check(path)
        guard !names.contains(path) else { throw Failure.duplicateName(path) }
        let name = Data(path.utf8)
        guard records.count < 0xFFFF, data.count < Int(UInt32.max), offset < UInt64(UInt32.max) else { throw Failure.tooLarge }
        let crc = CRC32.checksum(data)
        let size = UInt32(data.count)
        let start = UInt32(offset)
        var header = Data()
        header.appendLittleEndian(UInt32(0x0403_4B50)) // local file header
        header.appendLittleEndian(UInt16(20))          // version needed: 2.0
        header.appendLittleEndian(ZipWriter.flags)
        header.appendLittleEndian(UInt16(0))           // stored
        header.appendLittleEndian(time)
        header.appendLittleEndian(date)
        header.appendLittleEndian(crc)
        header.appendLittleEndian(size)                // compressed
        header.appendLittleEndian(size)                // uncompressed
        header.appendLittleEndian(UInt16(name.count))
        header.appendLittleEndian(UInt16(0))           // no extra field
        header.append(name)
        let end = offset + UInt64(header.count) + UInt64(data.count)
        guard end < UInt64(UInt32.max) else { throw Failure.tooLarge }
        try write(header)
        try write(data)
        offset = end
        names.insert(path)
        records.append(Record(name: name, crc: crc, size: size, offset: start))
    }

    /// Writes the central directory and the end record. Nothing can be added afterwards.
    public func finish() throws {
        guard !isFinished else { throw Failure.finished }
        var directory = Data()
        for record in records {
            directory.appendLittleEndian(UInt32(0x0201_4B50)) // central directory header
            directory.appendLittleEndian(UInt16(0x0314))      // made by: Unix, 2.0
            directory.appendLittleEndian(UInt16(20))          // version needed: 2.0
            directory.appendLittleEndian(ZipWriter.flags)
            directory.appendLittleEndian(UInt16(0))           // stored
            directory.appendLittleEndian(time)
            directory.appendLittleEndian(date)
            directory.appendLittleEndian(record.crc)
            directory.appendLittleEndian(record.size)
            directory.appendLittleEndian(record.size)
            directory.appendLittleEndian(UInt16(record.name.count))
            directory.appendLittleEndian(UInt16(0))           // extra field
            directory.appendLittleEndian(UInt16(0))           // comment
            directory.appendLittleEndian(UInt16(0))           // disk
            directory.appendLittleEndian(UInt16(0))           // internal attributes
            directory.appendLittleEndian(UInt32(0o100644) << 16) // a plain file, rw-r--r--
            directory.appendLittleEndian(record.offset)
            directory.append(record.name)
        }
        guard offset + UInt64(directory.count) < UInt64(UInt32.max) else { throw Failure.tooLarge }
        var end = Data()
        end.appendLittleEndian(UInt32(0x0605_4B50)) // end of central directory
        end.appendLittleEndian(UInt16(0))           // this disk
        end.appendLittleEndian(UInt16(0))           // disk with the directory
        end.appendLittleEndian(UInt16(records.count))
        end.appendLittleEndian(UInt16(records.count))
        end.appendLittleEndian(UInt32(directory.count))
        end.appendLittleEndian(UInt32(offset))
        end.appendLittleEndian(UInt16(0))           // no comment
        try write(directory)
        try write(end)
        offset += UInt64(directory.count + end.count)
        isFinished = true
    }

    /// The bytes written so far.
    public var bytesWritten: UInt64 { offset }

    /// A whole archive in memory, files in the given order.
    public static func archive(_ files: [(path: String, data: Data)], modified: Date, timeZone: TimeZone = .current) throws -> Data {
        var result = Data()
        let writer = ZipWriter(modified: modified, timeZone: timeZone) { result.append($0) }
        for file in files { try writer.add(file.path, data: file.data) }
        try writer.finish()
        return result
    }

    /// Bit 11: the names are UTF-8.
    static let flags: UInt16 = 0x0800

    static func check(_ path: String) throws {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !path.isEmpty, !path.hasPrefix("/"), !path.contains("\\"), !path.contains("\0"),
              parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else { throw Failure.badName(path) }
    }

    /// MS-DOS time (hours, minutes, seconds / 2) and date (years since 1980, month, day).
    static func dosDateTime(_ date: Date, timeZone: TimeZone) -> (time: UInt16, date: UInt16) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        guard let year = parts.year, year >= 1980, year <= 2107 else { return (0, UInt16(1 << 5 | 1)) }
        let time = (parts.hour ?? 0) << 11 | (parts.minute ?? 0) << 5 | (parts.second ?? 0) / 2
        let day = (year - 1980) << 9 | (parts.month ?? 1) << 5 | (parts.day ?? 1)
        return (UInt16(time), UInt16(day))
    }
}

/// CRC-32 as ZIP, PNG and gzip use it (polynomial 0xEDB88320, reflected).
public enum CRC32 {
    static let table: [UInt32] = (0..<256).map { index -> UInt32 in
        var value = UInt32(index)
        for _ in 0..<8 {
            value = value & 1 == 1 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1
        }
        return value
    }

    public static func checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        let table = self.table
        data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            for byte in buffer {
                crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
            }
        }
        return crc ^ 0xFFFF_FFFF
    }
}

extension Data {
    mutating func appendLittleEndian(_ value: UInt16) {
        append(UInt8(value & 0xFF))
        append(UInt8(value >> 8))
    }

    mutating func appendLittleEndian(_ value: UInt32) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8((value >> 16) & 0xFF))
        append(UInt8(value >> 24))
    }
}
