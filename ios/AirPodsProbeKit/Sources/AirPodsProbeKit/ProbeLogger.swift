import Foundation

/// 把所有探针事件写成 JSONL，一行一条。
/// 原始值优先保存，不做单位转换，也不丢弃"无数据"的时段。
public final class ProbeLogger {

    public let fileURL: URL

    private let queue = DispatchQueue(label: "com.sensor.explorer.logger", qos: .utility)
    private let dateFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    public init(fileURL: URL) {
        self.fileURL = fileURL
        prepare()
    }

    public convenience init(filename: String = "probe-log.jsonl") {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        self.init(fileURL: docs.appendingPathComponent(filename))
    }

    private func prepare() {
        FileManager.default.createFile(atPath: fileURL.path, contents: nil)
    }

    /// 写一条记录。type/source 固定，其余字段平铺在顶层。
    public func log(_ type: String, source: String, _ extra: [String: Any] = [:]) {
        var payload: [String: Any] = [
            "type": type,
            "source": source,
            "t": Date().timeIntervalSince1970,
            "iso": dateFormatter.string(from: Date())
        ]
        for (key, value) in extra {
            guard JSONSerialization.isValidJSONObject([key: value]) else { continue }
            payload[key] = value
        }
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
              var line = String(data: data, encoding: .utf8) else { return }
        line += "\n"

        queue.sync {
            guard let handle = try? FileHandle(forWritingTo: fileURL) else { return }
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(line.utf8))
        }
    }

    /// 供 UI 显示最后若干行。
    public func tail(_ count: Int = 12) -> String {
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return "" }
        return text.split(separator: "\n").suffix(count).joined(separator: "\n")
    }

    public func readAll() -> String {
        (try? String(contentsOf: fileURL, encoding: .utf8)) ?? ""
    }
}
