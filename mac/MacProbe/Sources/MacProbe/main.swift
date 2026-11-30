import Foundation
import AirPodsProbeKit

// MARK: - 参数

let args = Array(CommandLine.arguments.dropFirst())
let command = args.first ?? "all"
let seconds = Int(args.dropFirst().first ?? "20") ?? 20

let logURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    .appendingPathComponent("probe-macos.jsonl")
let logger = ProbeLogger(fileURL: logURL)

func usage() {
    print("""
    用法：swift run MacProbe <命令> [秒数]

      battery       读取系统蓝牙信息中的电量字段（原始输出会存盘）
      motion [秒]   用公开 API 采集耳机运动数据，默认 20 秒
      all [秒]      先 battery 再 motion

    日志输出：\(logURL.path)
    """)
}

// MARK: - 系统命令

func run(_ executable: String, _ arguments: [String] = []) -> String {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    task.arguments = [executable] + arguments
    let pipe = Pipe()
    task.standardOutput = pipe
    task.standardError = pipe
    do {
        try task.run()
    } catch {
        return "启动失败：\(error.localizedDescription)"
    }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    return String(data: data, encoding: .utf8) ?? ""
}

// MARK: - 电量：递归找出所有可疑字段，原文也留着

func collect(_ value: Any, path: String = "", into result: inout [(String, String)]) {
    if let dict = value as? [String: Any] {
        for (key, child) in dict {
            let p = path.isEmpty ? key : "\(path).\(key)"
            let k = key.lowercased()
            if k.contains("battery") || k.contains("charge") || k.contains("level") {
                result.append((p, "\(child)"))
            }
            collect(child, path: p, into: &result)
        }
    } else if let array = value as? [Any] {
        for (index, child) in array.enumerated() {
            collect(child, path: "\(path)[\(index)]", into: &result)
        }
    }
}

func probeBattery() {
    print("→ 读取 system_profiler SPBluetoothDataType -json …")
    let raw = run("system_profiler", ["SPBluetoothDataType", "-json"])
    logger.log("raw_system_profiler", source: "macOS", ["bytes": raw.utf8.count])
    try? raw.write(toFile: logURL.deletingLastPathComponent()
        .appendingPathComponent("bluetooth-raw.json").path,
        atomically: true, encoding: .utf8)

    var hits: [(String, String)] = []
    if let data = raw.data(using: .utf8),
       let json = try? JSONSerialization.jsonObject(with: data) {
        collect(json, into: &hits)
    }

    if hits.isEmpty {
        print("  没找到 battery/charge/level 字段。原始 JSON 已存到 bluetooth-raw.json，请人工查看。")
        print("  这是正常结果：macOS 版本不同，字段名和层级差异很大。")
    } else {
        print("  找到 \(hits.count) 个可能相关的字段：")
        for (path, value) in hits.prefix(40) {
            print("    \(path) = \(value)")
        }
    }

    let pmset = run("pmset", ["-g", "batt"])
    logger.log("raw_pmset", source: "macOS", ["text": pmset])
    print("→ pmset -g batt：\(pmset.trimmingCharacters(in: .whitespacesAndNewlines))")
}

// MARK: - 运动：公开 API，Mac 与 iPhone 同一套

func probeMotion(_ duration: Int) {
    // 裸命令行工具在 macOS 上调用 CoreMotion 会触发 TCC 隐私崩溃：
    // __TCC_CRASHING_DUE_TO_PRIVACY_VIOLATION__ —— 即使 authorizationStatus 返回 authorized。
    // 因此默认跳过，运动实验走 iPhone 端。
    let inAppBundle = Bundle.main.bundleURL.pathExtension.lowercased() == "app"
    guard inAppBundle else {
        print("→ 跳过 Mac 运动采集。")
        print("  原因：裸命令行工具调用 CoreMotion 会触发 macOS 的 TCC 隐私崩溃，")
        print("  即使 authorizationStatus 显示 authorized 也一样。")
        print("  运动实验请用 iPhone 端探针；如坚持在 Mac 上跑，需打包成 .app 并签名。")
        return
    }

    let probe = HeadphoneMotionProbe(logger: logger)
    let available = probe.isAvailable
    print("→ CMHeadphoneMotionManager 可用：\(available) / 授权：\(probe.authState.rawValue)")

    guard available else {
        print("  当前 macOS 不支持耳机运动服务（需要 macOS 14+）。")
        return
    }

    print(probe.start())
    print("  采集 \(duration) 秒，请佩戴 AirPods Pro 2 或按实验步骤操作…")
    RunLoop.main.run(until: Date().addingTimeInterval(TimeInterval(duration)))
    probe.stop()
    print("  完成，共 \(probe.sampleCount) 条样本，估算 \(Int(probe.estimatedRate))/s")
    print("  连接事件：\(probe.connectionEvents.joined(separator: " | "))")
}

// MARK: - 入口

switch command {
case "battery":
    probeBattery()
case "motion":
    probeMotion(seconds)
case "all":
    probeBattery()
    print("")
    probeMotion(seconds)
default:
    usage()
}

print("\n日志：\(logURL.path)")
