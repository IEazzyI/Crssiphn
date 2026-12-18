import Foundation

@main
struct DiscCases {
    static func main() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tmp) }
        func expect(_ bytes: Data, _ issue: Disc.Issue) throws {
            try bytes.write(to: tmp)
            do {
                _ = try Disc.inspect(tmp)
                fatalError("accepted synthetic ISO")
            } catch let actual as Disc.Issue {
                precondition(actual == issue, "got \(actual), expected \(issue)")
            }
        }
        try expect(Data(), .format)
        var data = Data(count: 2048 * 36)
        let base = 32 * 2048, root = 33 * 2048
        data.replaceSubrange(base..<(base + 20), with: "MICROSOFT*XBOX*MEDIA".utf8)
        data[base + 20] = 33
        data[base + 24] = 128
        try expect(data, .invalidIndex)
        data[root + 13] = 5
        try expect(data, .missing)
        data[root + 2] = 8
        let entry = root + 32
        data[entry + 13] = 11
        data.replaceSubrange((entry + 14)..<(entry + 25), with: "DeFaUlt.XeX".utf8)
        data[entry + 4] = 35
        data[entry + 8] = 4
        data.replaceSubrange((35*2048)..<(35*2048+4), with: "XEX2".utf8)
        try expect(data, .revision)
        try expect(Data(count: 0x20600) + data, .revision)
        data[entry + 4] = 36
        try expect(data, .truncated)
        data[entry + 2] = 8
        try expect(data, .invalidIndex)
        data[entry + 2] = 0
        data[entry + 12] = 16
        try expect(data, .invalidIndex)
        data[entry + 12] = 0
        data[entry + 13] = 200
        try expect(data, .invalidIndex)
        print("Disc reader passed all 9 negative fixtures.")
    }
}
