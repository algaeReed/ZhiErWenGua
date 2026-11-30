import Foundation
import CoreBluetooth

/// 通过 CoreBluetooth 扫描 Apple Proximity Pairing (0x07) 广播，读取 AirPods 的广播字段。
///
/// 数据性质（务必如实标注）：
/// - 扫描用的是公开 CoreBluetooth API；但 0x07 广播字段格式来自社区逆向，Apple 未公开规范。
/// - 电量是 0–10 档广播值（约 10% 一档），不是系统电量 UI 的精确读数。
/// - 不连接 AirPods、不解密加密载荷、不读私有 AAP/L2CAP 通道。
/// - 扫不到时保持空值，UI 显示 unavailable，绝不伪造。
public struct AirPodsBroadcastInfo: Equatable {
    public var modelName = ""
    public var modelID = ""
    public var leftBattery: Int?
    public var rightBattery: Int?
    public var caseBattery: Int?
    public var wearing = ""
    public var charging = ""
    /// 是否真的解析到 0x07 广播（用于 UI 标注数据来源）
    public var fromBroadcast = false

    public init() {}

    public var hasData: Bool { fromBroadcast }

    public var signature: String {
        "\(modelID)|\(leftBattery.map(String.init) ?? "-")|\(rightBattery.map(String.init) ?? "-")|\(caseBattery.map(String.init) ?? "-")|\(wearing)|\(charging)"
    }
}

/// 扫描诊断：用于排查「iOS 是否把 AirPods 广播交给第三方 App」。
/// 只记录统计与原始十六进制片段，不解析私密内容、不上传。
public struct BroadcastDiagnostic: Equatable {
    public var state = "unknown"
    public var discoveries = 0
    public var manufacturerPackets = 0
    public var companyHistogram = ""
    public var appleAdvertisements = 0
    public var type07Packets = 0
    public var lastAppleHex = ""
    /// 单独记录 0x07 广播原始字节，避免被后续其它类型的 Apple 广播覆盖。
    public var lastType07Hex = ""
    public var note = ""
    public init() {}
}

/// 广播探针：持续扫描但对 UI 回调做节流，避免广播高频刷新页面。
public final class AirPodsBroadcastProbe: NSObject, CBCentralManagerDelegate {
    private var central: CBCentralManager?
    private var lastSignature = ""
    private var lastDiagnosticSignature = ""
    private var companyCounts: [Int: Int] = [:]
    private let diagnosticsStartedAt = Date()

    public private(set) var info = AirPodsBroadcastInfo()
    public private(set) var diagnostic = BroadcastDiagnostic()
    public var onUpdate: (() -> Void)?
    public var onDiagnostic: (() -> Void)?

    public override init() {
        super.init()
    }

    public func start() {
        guard central == nil else { return }
        central = CBCentralManager(delegate: self, queue: .main)
    }

    public func stop() {
        central?.stopScan()
        central = nil
    }

    // MARK: - CBCentralManagerDelegate

    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        diagnostic.state = Self.stateName(central.state)
        publishDiagnostic()
        switch central.state {
        case .poweredOn:
            central.scanForPeripherals(
                withServices: nil,
                options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
            )
        case .unauthorized:
            diagnostic.note = "蓝牙权限未授权（检查 设置-隐私与安全性-蓝牙）"
            publishDiagnostic()
            fallthrough
        default:
            info = AirPodsBroadcastInfo()
            DispatchQueue.main.async { [weak self] in self?.onUpdate?() }
        }
    }

    public func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        diagnostic.discoveries += 1
        guard let data = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data else {
            publishDiagnostic()
            return
        }
        diagnostic.manufacturerPackets += 1
        // 先无条件记录 Apple 广播的原始片段，判断 iOS 是否把 0x07 交给本 App。
        let raw = [UInt8](data)
        if raw.count >= 2 {
            let company = Int(raw[0]) | (Int(raw[1]) << 8)
            companyCounts[company, default: 0] += 1
            diagnostic.companyHistogram = companyCounts
                .sorted { $0.value > $1.value }
                .prefix(6)
                .map { String(format: "0x%04X:%d", $0.key, $0.value) }
                .joined(separator: ",")
            if company == 0x004C {
                diagnostic.appleAdvertisements += 1
                diagnostic.lastAppleHex = raw.prefix(min(raw.count, 28)).map {
                    String(format: "%02X", $0)
                }.joined()
                if raw.count >= 3, raw[2] == 0x07 {
                    diagnostic.type07Packets += 1
                    diagnostic.lastType07Hex = raw.prefix(min(raw.count, 28)).map {
                        String(format: "%02X", $0)
                    }.joined()
                    diagnostic.note = "已收到 0x07 广播"
                } else {
                    diagnostic.note = raw.count >= 3
                        ? "收到 Apple 广播但类型=\(String(format: "%02X", raw[2]))，非 0x07"
                        : "Apple 广播过短"
                }
            }
        }

        guard let parsed = Self.parse(data) else {
            publishDiagnostic()
            return
        }
        // 广播频率很高，只在数据签名变化时回调，避免页面高频重绘。
        guard parsed.signature != lastSignature else {
            publishDiagnostic()
            return
        }
        lastSignature = parsed.signature
        info = parsed
        publishDiagnostic()
        DispatchQueue.main.async { [weak self] in self?.onUpdate?() }
    }

    private func publishDiagnostic() {
        // 只在启动后一分钟内记录诊断，避免长期写盘。需要复测时重启 App 即可。
        guard Date().timeIntervalSince(diagnosticsStartedAt) < 60 else { return }
        let signature = "\(diagnostic.state)|\(diagnostic.discoveries / 10)|\(diagnostic.manufacturerPackets / 10)|\(diagnostic.companyHistogram)|\(diagnostic.appleAdvertisements)|\(diagnostic.type07Packets)|\(diagnostic.lastAppleHex)|\(diagnostic.lastType07Hex)|\(diagnostic.note)"
        guard signature != lastDiagnosticSignature else { return }
        lastDiagnosticSignature = signature
        DispatchQueue.main.async { [weak self] in self?.onDiagnostic?() }
    }

    private static func stateName(_ state: CBManagerState) -> String {
        switch state {
        case .poweredOn: return "poweredOn"
        case .poweredOff: return "poweredOff"
        case .unauthorized: return "unauthorized"
        case .unsupported: return "unsupported"
        case .resetting: return "resetting"
        case .unknown: return "unknown"
        @unknown default: return "new"
        }
    }

    // MARK: - 解析

    /// CoreBluetooth 的 manufacturerData 前两字节是 Apple company ID（little-endian 0x004C），
    /// 之后才是 0x07 广播载荷。型号按 librepods 文档 big-endian：[3]=high, [4]=low。
    public static func parse(_ manufacturerData: Data) -> AirPodsBroadcastInfo? {
        let bytes = [UInt8](manufacturerData)
        guard bytes.count >= 2 else { return nil }
        let companyID = Int(bytes[0]) | (Int(bytes[1]) << 8)
        guard companyID == 0x004C else { return nil }

        let p = Array(bytes.dropFirst(2))
        guard p.count >= 8, p[0] == 0x07 else { return nil }

        var info = AirPodsBroadcastInfo()
        info.fromBroadcast = true

        let model = (Int(p[3]) << 8) | Int(p[4])
        info.modelID = String(format: "0x%04X", model)
        info.modelName = Self.modelName(model)

        // 电量 nibble：0–10 → 0–100%，0xB–0xF → 未知（cidermill Pro2 实测）。
        // 低半字节是 primary pod，高半字节是另一只；bit5=1 表示 primary 是左耳。
        // 实测 p[6]=0x62 时低半字节 2→20%(左)、高半字节 6→60%(右)，与系统蓝牙报告吻合。
        let primaryIsLeft = (p[5] & 0x20) != 0
        let primaryBattery = Self.percent(p[6] & 0x0F)
        let secondaryBattery = Self.percent(p[6] >> 4)
        if primaryIsLeft {
            info.leftBattery = primaryBattery
            info.rightBattery = secondaryBattery
        } else {
            info.leftBattery = secondaryBattery
            info.rightBattery = primaryBattery
        }
        // 充电盒电量在 p[7] 低半字节（cidermill 实测）；高半字节是充电/状态位，不能当电量。
        info.caseBattery = Self.percent(p[7] & 0x0F)

        // 佩戴状态（整字节枚举，见 Podify 状态表）；不在表内则留空。
        info.wearing = Self.wearingText(p[5])

        // 充电标志按 AirPods Pro 2 实测定义（cidermill-apple-ble / 社区逆向）：
        // 字节 p[7] 的低半字节是充电盒电量 nibble（0xF=未知），不是充电位；
        // 充电位在 bit4(0x10)=primary 耳、bit5(0x20)=secondary 耳、bit6(0x40)=充电盒。
        // 旧代码误用 p[7]&0x07 把电量 nibble 当成充电标志，导致 0x8F 被误报为「充电盒充电中」。
        let charge = p[7]
        if (charge & 0x40) != 0 {
            info.charging = "充电盒充电中"
        } else if (charge & 0x10) != 0 || (charge & 0x20) != 0 {
            info.charging = "耳机充电中"
        }

        return info
    }

    private static func percent(_ nibble: UInt8) -> Int? {
        // 实测规则：0–10 有效；0xB–0xF 表示未知/失联，不伪造电量。
        guard nibble <= 10 else { return nil }
        return Int(nibble) * 10
    }

    private static func wearingText(_ status: UInt8) -> String {
        switch status {
        case 0x00: return "盒盖闭合"
        case 0x01: return "双耳出盒"
        case 0x03: return "左耳出盒"
        case 0x05: return "右耳出盒"
        case 0x0B: return "双耳入耳"
        case 0x13: return "右耳入耳"
        case 0x53: return "左耳入耳"
        case 0x50: return "盒盖打开"
        default: return ""
        }
    }

    /// 型号表来自 librepods Proximity Pairing 文档；未收录的显示原始 ID。
    private static func modelName(_ model: Int) -> String {
        switch model {
        case 0x0220: return "AirPods 第一代"
        case 0x0F20: return "AirPods 第二代"
        case 0x1320: return "AirPods 第三代"
        case 0x1920: return "AirPods 第四代"
        case 0x1B20: return "AirPods 第四代（ANC）"
        case 0x0A20: return "AirPods Max"
        case 0x1F20: return "AirPods Max（USB-C）"
        case 0x0E20: return "AirPods Pro"
        case 0x1420: return "AirPods Pro 2"
        case 0x2420: return "AirPods Pro 2（USB-C）"
        default: return "未知型号"
        }
    }
}
