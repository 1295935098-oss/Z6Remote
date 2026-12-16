import Foundation

struct Problem: LocalizedError {
    let errorDescription: String?
    init(_ s: String) { errorDescription = s }
}

struct Reader {
    var data: [UInt8]
    var i = 0
    mutating func number(_ n: Int, signed: Bool = false) throws -> Int64 {
        guard (1...8).contains(n), i+n <= data.count else { throw Problem("数据不完整") }
        var bits: UInt64 = 0
        for j in 0..<n { bits |= UInt64(data[i+j]) << (8*j) }
        i += n
        if signed { return Int64(bitPattern: bits << (64-8*n)) >> (64-8*n) }
        guard bits <= Int64.max else { throw Problem("整数超出范围") }
        return Int64(bits)
    }
}

struct Setting: Identifiable {
    let id: UInt32
    var writable: Bool
    let width: Int
    let current: Int64
    var options = [Int64]()
    var range: (Int64,Int64,Int64)?
    var hex: String { String(format:"%04X", id) }
    init(_ key: UInt32, _ data: Data) throws {
        id = key
        var r = Reader(data: Array(data))
        let n = key > 65535 || (data.count >= 4 && data.dropFirst(2).prefix(2).allSatisfy { $0 == 0 }) ? 4 : 2
        guard try r.number(n) == Int64(key) else { throw Problem("属性编号不匹配") }
        let type = try r.number(2)
        guard (1...8).contains(type) else { throw Problem("非整数属性，仅在机身调整") }
        let w = 1 << Int((type-1)/2)
        width = w
        let signed = type % 2 == 1
        writable = try r.number(1) == 1
        _ = try r.number(w, signed:signed)
        current = try r.number(w, signed:signed)
        switch try r.number(1) {
        case 1:
            let a = try r.number(w,signed:signed), b = try r.number(w,signed:signed), step = try r.number(w,signed:signed)
            guard a <= b, step > 0, !b.subtractingReportingOverflow(a).overflow else { throw Problem("无效范围") }
            range = (a,b,step)
            if (b-a)/step < 512 { options = (0...((b-a)/step)).map { a+$0*step } }
        case 2:
            let count = try r.number(2)
            for _ in 0..<count { options.append(try r.number(w, signed:signed)) }
            var seen = Set<Int64>()
            options = options.filter { seen.insert($0).inserted }
        default: writable = false
        }
        guard r.i == data.count else { throw Problem("未知属性格式") }
        if options.isEmpty && range == nil { writable = false }
    }
    func encode(_ v: Int64) throws -> Data {
        guard writable else { throw Problem("此项只读") }
        if let (a,b,s) = range {
            guard v >= a, v <= b, (v-a)%s == 0 else { throw Problem("超出范围或步长不符") }
        } else if !options.contains(v) { throw Problem("不在机身选项中") }
        return Data((0..<width).map { UInt8(truncatingIfNeeded: v >> ($0*8)) })
    }
}


struct Cube {
    var id = UUID()
    let size: Int
    let bytes: Data
    init(_ text: String) throws {
        var n = 0
        var values = [Float]()
        let error = Problem("需要 2～65 阶、标准 0…1 输入域的 3D .cube 文件")
        for row in text.split(whereSeparator:\.isNewline) {
            let fields = row.prefix(while:{ $0 != "#" }).split(whereSeparator:\.isWhitespace)
            guard let token = fields.first,token != "TITLE" else { continue }
            if token == "LUT_3D_SIZE", fields.count == 2, let dim = Int(fields[1]), (2...65).contains(dim), n == 0 { n = dim; continue }
            if token == "DOMAIN_MIN" || token == "DOMAIN_MAX" {
                guard fields.count == 4, fields.dropFirst().allSatisfy({ Float($0) == (token == "DOMAIN_MIN" ? 0 : 1) }) else { throw error }
                continue
            }
            guard fields.count == 3, values.count < 4*n*n*n else { throw error }
            for field in fields {
                guard let v = Float(field), v.isFinite else { throw error }
                values.append(v)
            }
            values.append(1)
        }
        guard n > 0, values.count == n*n*n*4 else { throw error }
        size = n
        bytes = values.withUnsafeBytes { Data($0) }
    }
}
