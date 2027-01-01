// SPDX-FileCopyrightText: 2026 JoiPlay iOS Contributors
// SPDX-License-Identifier: GPL-3.0-or-later
//
// JoiPlay addition. ArchiveExtractor.createZip builds the whole file in memory, which is not possible
// for games of several gigabytes.

import CZlib
import Foundation

/// Writes a zip file straight to disk. Nothing is compressed, because games already are inside.
public final class ZipWriter {
    private let output: FileHandle
    private let limit: UInt64
    private var offset: UInt64 = 0
    private var directory = Data()
    private var count = 0

    /// `limit` is the value from which the 64-bit fields are used. Only the tests change it.
    public init(url: URL, limit: UInt64 = UInt64(UInt32.max)) throws {
        try Data().write(to: url)
        output = try FileHandle(forWritingTo: url)
        self.limit = limit
    }

    public func add(_ path: String, data: Data) throws {
        try add(path, size: UInt64(data.count), modified: Date()) { write in try write(data) }
    }

    /// `progress` receives the size of each piece that has been copied.
    public func add(_ path: String, contentsOf file: URL, progress: (Int) -> Void = { _ in }) throws {
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        let size = try input.seekToEnd()
        try input.seek(toOffset: 0)
        let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        try add(path, size: size, modified: modified ?? Date()) { write in
            var isCopying = true
            while isCopying {
                // Without the pool, the pieces would pile up in memory until the end.
                isCopying = try autoreleasepool {
                    guard let piece = try input.read(upToCount: 1 << 20), !piece.isEmpty else { return false }
                    try write(piece)
                    progress(piece.count)
                    return true
                }
            }
        }
    }

    /// Writes the index. The file is not valid until this is called.
    public func finish() throws {
        let start = offset
        let size = UInt64(directory.count)
        try write(directory)
        var end = Data()
        if start >= limit || size >= limit || count >= Int(UInt16.max) {
            let record = offset
            end.appendUInt32LE(0x06064B50)
            end.appendUInt64LE(44)
            end.appendUInt16LE(45)
            end.appendUInt16LE(45)
            end.appendUInt32LE(0)
            end.appendUInt32LE(0)
            end.appendUInt64LE(UInt64(count))
            end.appendUInt64LE(UInt64(count))
            end.appendUInt64LE(size)
            end.appendUInt64LE(start)
            end.appendUInt32LE(0x07064B50)
            end.appendUInt32LE(0)
            end.appendUInt64LE(record)
            end.appendUInt32LE(1)
        }
        end.appendUInt32LE(0x06054B50)
        end.appendUInt32LE(0)
        end.appendUInt16LE(UInt16(clamping: count))
        end.appendUInt16LE(UInt16(clamping: count))
        end.appendUInt32LE(field(size))
        end.appendUInt32LE(field(start))
        end.appendUInt16LE(0)
        try write(end)
        try output.close()
    }

    private func add(_ path: String, size: UInt64, modified: Date,
                     contents: ((Data) throws -> Void) throws -> Void) throws {
        let name = Data(path.utf8)
        let start = offset
        let stamp = Self.dosTimestamp(modified)

        var header = Data()
        header.appendUInt32LE(0x04034B50)
        header.appendUInt16LE(size >= limit ? 45 : 20)
        header.appendUInt16LE(0x0800) // The name is UTF-8.
        header.appendUInt16LE(0)
        header.appendUInt32LE(stamp)
        header.appendUInt32LE(0) // The checksum is not known yet.
        header.appendUInt32LE(field(size))
        header.appendUInt32LE(field(size))
        header.appendUInt16LE(UInt16(name.count))
        header.appendUInt16LE(size >= limit ? 20 : 0)
        header.append(name)
        if size >= limit {
            header.appendUInt16LE(1)
            header.appendUInt16LE(16)
            header.appendUInt64LE(size)
            header.appendUInt64LE(size)
        }
        try write(header)

        let contentStart = offset
        var checksum: UInt32 = 0
        try contents { piece in
            guard !piece.isEmpty else { return }
            checksum = piece.withUnsafeBytes {
                czlib_crc32(checksum, $0.bindMemory(to: UInt8.self).baseAddress, piece.count)
            }
            try write(piece)
        }
        guard offset - contentStart == size else { throw ArchiveError.invalidZip }
        var patch = Data()
        patch.appendUInt32LE(checksum)
        try output.seek(toOffset: start + 14)
        try output.write(contentsOf: patch)
        try output.seek(toOffset: offset)

        var large = Data()
        if size >= limit {
            large.appendUInt64LE(size)
            large.appendUInt64LE(size)
        }
        if start >= limit { large.appendUInt64LE(start) }
        directory.appendUInt32LE(0x02014B50)
        directory.appendUInt16LE(45)
        directory.appendUInt16LE(large.isEmpty ? 20 : 45)
        directory.appendUInt16LE(0x0800)
        directory.appendUInt16LE(0)
        directory.appendUInt32LE(stamp)
        directory.appendUInt32LE(checksum)
        directory.appendUInt32LE(field(size))
        directory.appendUInt32LE(field(size))
        directory.appendUInt16LE(UInt16(name.count))
        directory.appendUInt16LE(large.isEmpty ? 0 : UInt16(large.count + 4))
        directory.append(Data(count: 10)) // Comment, disk and attributes.
        directory.appendUInt32LE(field(start))
        directory.append(name)
        if !large.isEmpty {
            directory.appendUInt16LE(1)
            directory.appendUInt16LE(UInt16(large.count))
            directory.append(large)
        }
        count += 1
    }

    /// Values that do not fit are written as all ones, and go in a 64-bit field somewhere else.
    private func field(_ value: UInt64) -> UInt32 {
        value >= limit ? .max : UInt32(value)
    }

    private func write(_ data: Data) throws {
        try output.write(contentsOf: data)
        offset += UInt64(data.count)
    }

    /// Time in the low half and date in the high one. Zip files cannot hold dates before 1980.
    private static func dosTimestamp(_ date: Date) -> UInt32 {
        let parts = Calendar(identifier: .gregorian)
            .dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        guard let year = parts.year, (1980...2107).contains(year), let month = parts.month, let day = parts.day,
              let hour = parts.hour, let minute = parts.minute, let second = parts.second else { return 0x0021_0000 }
        let dosDate = UInt32((year - 1980) * 512 + month * 32 + day)
        let dosTime = UInt32(hour * 2048 + minute * 32 + second / 2)
        return dosDate << 16 | dosTime
    }
}
