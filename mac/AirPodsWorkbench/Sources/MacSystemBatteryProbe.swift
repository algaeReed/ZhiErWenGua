import Foundation

/// macOS 系统蓝牙报告里的耳机电量。
/// 来源：`system_profiler SPBluetoothDataType -json` 的 device_connected 段。
/// 这是系统工具输出（不是 App 私有 API），字段无公开契约，解析不到就保持空值，不伪造。
struct MacSystemBatteryInfo: Equatable {
    var deviceName = ""
    /// 系统蓝牙报告里已识别到 AirPods（即使读不到电量也算连接）。首页连接状态以它为准。
    var deviceConnected = false
    var left: Int?
    var right: Int?
    var caseBattery: Int?
    var address = ""
    var hasData: Bool { left != nil || right != nil || caseBattery != nil }

    var signature: String {
        "\(deviceName)|\(deviceConnected)|\(left.map(String.init) ?? "-")|\(right.map(String.init) ?? "-")|\(caseBattery.map(String.init) ?? "-")"
    }
}

/// 定时读取系统蓝牙报告。system_profiler 单次约 0.3–1s，放在后台队列，不阻塞 UI。
final class MacSystemBatteryProbe {
    private var timer: Timer?
    private var lastSignature = ""
    private let queue = DispatchQueue(label: "MacSystemBatteryProbe", qos: .utility)

    private(set) var info = MacSystemBatteryInfo()
    /// 诊断：系统命令是否成功、原始字节数、顶层字段，便于排查权限/沙盒问题。
    private(set) var lastDiagnostic = ""
    var onUpdate: (() -> Void)?

    func start() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func refresh() {
        queue.async { [weak self] in
            guard let self else { return }
            var diagnostic = ""
            let parsed = Self.read(diagnostic: &diagnostic)
            self.lastDiagnostic = diagnostic
            // 签名变化即更新——包括从"已连接"变为"未连接"（断连必须让状态回落）。
            guard parsed.signature != self.lastSignature else { return }
            self.lastSignature = parsed.signature
            self.info = parsed
            DispatchQueue.main.async { self.onUpdate?() }
        }
    }

    // MARK: - 解析

    static func read(diagnostic: inout String) -> MacSystemBatteryInfo {
        let task = Process()
        // system_profiler 实际位于 /usr/sbin（不是 /usr/bin），硬编码避免 PATH 差异。
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        task.arguments = ["SPBluetoothDataType", "-json"]
        let pipe = Pipe()
        let errorPipe = Pipe()
        task.standardOutput = pipe
        task.standardError = errorPipe
        do {
            try task.run()
        } catch {
            diagnostic = "system_profiler 启动失败: \(error.localizedDescription)"
            return MacSystemBatteryInfo()
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        diagnostic = "bytes=\(data.count) status=\(task.terminationStatus) stderr=\(String(data: errorData, encoding: .utf8)?.prefix(120) ?? "")"
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            diagnostic += " JSON解析失败"
            return MacSystemBatteryInfo()
        }
        diagnostic += " keys=\(json.keys.sorted().joined(separator: ","))"
        return parse(json)
    }

    static func parse(_ json: [String: Any]) -> MacSystemBatteryInfo {
        guard let bluetooth = json["SPBluetoothDataType"] as? [[String: Any]],
              let first = bluetooth.first,
              let connected = first["device_connected"] as? [[String: Any]] else {
            return MacSystemBatteryInfo()
        }
        // 只在已连接设备里找 AirPods；普通蓝牙设备即使有电量字段也不冒充 AirPods。
        for entry in connected {
            for (name, raw) in entry {
                guard let device = raw as? [String: Any] else { continue }
                let minor = (device["device_minorType"] as? String ?? "").lowercased()
                let looksLikeAirPods = name.localizedCaseInsensitiveContains("airpods")
                    || minor.contains("headphone")
                    || minor.contains("earbud")
                guard looksLikeAirPods else { continue }

                var result = MacSystemBatteryInfo()
                result.deviceName = name
                // device_connected 段里出现即代表系统认为已连接；电量可能读不到，但连接成立。
                result.deviceConnected = true
                result.address = device["device_address"] as? String ?? ""
                result.left = Self.percent(device["device_batteryLevelLeft"])
                result.right = Self.percent(device["device_batteryLevelRight"])
                result.caseBattery = Self.percent(device["device_batteryLevelCase"])
                    ?? Self.percent(device["device_batteryLevelChargingCase"])
                return result
            }
        }
        return MacSystemBatteryInfo()
    }

    private static func percent(_ raw: Any?) -> Int? {
        guard let text = raw as? String else { return nil }
        let digits = text.filter { $0.isNumber }
        guard let value = Int(digits), (0...100).contains(value) else { return nil }
        return value
    }
}
