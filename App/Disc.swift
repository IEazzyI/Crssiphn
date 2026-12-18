import CryptoKit
import Foundation

/// Reads just the volume descriptor, the root index and the requested file.
/// No mapping or buffering of the complete disc, even for multi-gigabyte ISOs.
struct Disc {
    static let digest = "90b412680943fe89a3098ca72bbce3ec0ad442c2f77bd51726ab985c8021eaf5"
    static let media = "23955AA4"
    enum Issue: LocalizedError, Equatable {
        case format, truncated, invalidIndex, missing, revision
        var errorDescription: String? {
            switch self {
            case .format: return "Нужен ISO для Xbox 360. Распакуйте архив и выберите сам образ."
            case .truncated: return "Не удалось прочитать образ целиком. Проверьте, что загрузка в «Файлах» завершена."
            case .invalidIndex: return "Каталог образа повреждён. Проверьте исходный диск."
            case .missing: return "В корне образа нет default.xex."
            case .revision: return "Другая версия игры или повреждённый файл. Нужен диск Crysis 3 с Media ID 23955AA4."
            }
        }
    }
    struct Result {
        let executable: Data
        let size: UInt64
    }

    private static func locate(in table: Data, partition: UInt64) throws -> (UInt64, Int) {
        var todo = [0], seen = Set<Int>()
        var found: (UInt64, Int)?
        while let i = todo.popLast() {
            guard seen.count < 65536, seen.insert(i).inserted, i + 14 <= table.count else {
                throw Issue.invalidIndex
            }
            let first = table.little(i, 2)
            if first == 65535 {
                let next = (i / 2048 + 1) * 2048
                if i % 2048 != 0 && next < table.count { todo.append(next) }
                continue
            }
            let nameSize = Int(table[i + 13])
            guard nameSize > 0, i + 14 + nameSize <= table.count else { throw Issue.invalidIndex }
            let name = table[(i+14)..<(i+14+nameSize)]
            if String(bytes: name, encoding: .ascii)?.lowercased() == "default.xex" {
                guard found == nil, table[i + 12] & 0x10 == 0 else { throw Issue.invalidIndex }
                let length = table.little(i + 8, 4)
                guard length > 0, length <= 128 * 1024 * 1024 else { throw Issue.invalidIndex }
                found = (partition + UInt64(table.little(i + 4, 4)) * 2048, length)
            }
            for child in [first, table.little(i + 2, 2)] where child != 0 {
                todo.append(child * 4)
            }
        }
        guard let found else { throw Issue.missing }
        return found
    }

    static func inspect(_ url: URL) throws -> Result {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let size = try file.seekToEnd()
        func read(_ at: UInt64, _ count: Int) throws -> Data {
            guard at <= size, count > 0, UInt64(count) <= size - at else { throw Issue.truncated }
            try file.seek(toOffset: at)
            var result = Data()
            result.reserveCapacity(count)
            while result.count < count {
                guard let piece = try file.read(upToCount: min(1 << 20, count - result.count)),
                      !piece.isEmpty else { throw Issue.truncated }
                result.append(piece)
            }
            return result
        }
        for partition: UInt64 in [0, 0xfb20, 0x20600, 0x2080000, 0xfd90000] {
            let sector = partition + 65536
            guard sector + 28 <= size else { continue }
            let header = try read(sector, 28)
            guard header.starts(with: "MICROSOFT*XBOX*MEDIA".utf8) else { continue }
            let length = header.little(24, 4)
            guard (14...33554432).contains(length) else { throw Issue.invalidIndex }
            let index = try read(partition + UInt64(header.little(20, 4)) * 2048, length)
            let (start, bytes) = try locate(in: index, partition: partition)
            let xex = try read(start, bytes)
            guard xex.starts(with: "XEX2".utf8) else { throw Issue.revision }
            let sha = SHA256.hash(data: xex).map { String(format: "%02x", $0) }.joined()
            guard sha == digest else { throw Issue.revision }
            return Result(executable: xex, size: size)
        }
        throw Issue.format
    }
}

private extension Data {
    func little(_ start: Int, _ length: Int) -> Int {
        var value = 0
        for i in 0..<length { value |= Int(self[start+i]) << (8*i) }
        return value
    }
}
