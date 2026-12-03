import Foundation

/// OMP protocol v2: physical lines stay under 1 MiB; images and history can span lines.
enum RPCFraming {
    static let frameLimit = 1024 * 1024
    static let logicalLimit = 64 * 1024 * 1024
    static let chunkSize = 256 * 1024
    // Upstream stdin accepts one logical JSON line up to 64 MiB.
    // Protocol v2 chunking applies to engine stdout, not its input commands.
    static func encodeCommand(_ frame: JSON) throws -> Data {
        var payload = try JSONEncoder().encode(frame)
        guard payload.count <= logicalLimit else { throw RPCError.message("消息超过 64 MB，请减少附件后重试。") }
        payload.append(10)
        return payload
    }

}
struct RPCReassembler {
    private struct Pending { var id: String; var count: Int; var length: Int; var index = 0; var bytes = Data() }
    private var pending: Pending?
    mutating func append(_ frame: JSON) throws -> JSON? {
        guard frame["type"].string == "rpc_chunk" else {
            guard pending == nil else { throw RPCError.message("OMP 数据分片被中断") }
            return frame
        }
        let countValue = frame["count"].number, indexValue = frame["index"].number, lengthValue = frame["byteLength"].number
        guard countValue >= 2, countValue <= 256, countValue.rounded() == countValue,
              indexValue >= 0, indexValue < countValue, indexValue.rounded() == indexValue,
              lengthValue >= Double(RPCFraming.frameLimit), lengthValue <= Double(RPCFraming.logicalLimit), lengthValue.rounded() == lengthValue,
              !frame["chunkId"].string.isEmpty, frame["chunkId"].string.count <= 128,
              let data = Data(base64Encoded: frame["data"].string), !data.isEmpty, data.count <= RPCFraming.chunkSize else {
            throw RPCError.message("OMP 数据分片无效")
        }
        let index = Int(indexValue), count = Int(countValue), length = Int(lengthValue), id = frame["chunkId"].string
        if pending == nil {
            guard index == 0 else { throw RPCError.message("OMP 数据分片顺序无效") }
            pending = Pending(id: id, count: count, length: length)
        }
        guard var value = pending, value.id == id, value.count == count, value.length == length, value.index == index, value.bytes.count + data.count <= length else {
            throw RPCError.message("OMP 数据分片不匹配")
        }
        value.bytes.append(data); value.index += 1
        if value.index < count { pending = value; return nil }
        pending = nil
        guard value.bytes.count == length else { throw RPCError.message("OMP 数据分片长度不匹配") }
        return try JSONDecoder().decode(JSON.self, from: value.bytes)
    }
}
