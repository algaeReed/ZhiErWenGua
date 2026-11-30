//
//  AirPodsPopupView.swift
//  AirPods Sensor Explorer
//
//  卜卦风格出卦动画：墨色玄学氛围 + 真实 AirPods 3D 模型 + 金色六爻定格。
//  SceneKit 加载拆好的 USDZ（Case_Body / Case_Lid / Earbud_L / Earbud_R），
//  保持 iOS 16+ 部署目标，不依赖 RealityView。
//
//  动画链路：盒盖闭合(+118°) → 后翻打开 + 符文聚气(0°) → 双耳升起 →
//            六爻自下而上逐一定格 → 朱砂卦印落下 → 太极余韵呼吸。
//  模型来源与许可证见docs/LICENSE-NOTICES.md。
//

import SwiftUI
import SceneKit

// MARK: - 动画阶段（与起卦仪式对应）

enum PopupStage: String, CaseIterable, Identifiable {
    case closed    // 待机：盒盖闭合，太极缓转
    case opening   // 起卦中：盒盖后翻，符文聚气，耳机升起
    case result    // 出卦：六爻定格，卦印落下，呼吸余韵

    var id: String { rawValue }

    var caption: String {
        switch self {
        case .closed:  return "静心凝神 · 待卦"
        case .opening: return "聚气成卦…"
        case .result:  return "卦象已定"
        }
    }

    /// 盒盖角度（SceneKit 节点局部 X 轴，弧度）：白色 MagSafe 模型原生打开态为 0°，闭合态约 +118°。
    var lidAngle: Float {
        switch self {
        case .closed: return 118 * .pi / 180
        case .opening, .result: return 0
        }
    }

    /// 耳机沿模型局部 Z 轴位移；经 USDZ 根节点 -90° X 转换后即世界坐标上下。
    /// USDZ 已放大 80×（SceneKit 尺度），位移同步放大；闭合沉入盒内，出卦浮起。
    var earLift: Float {
        switch self {
        case .closed:  return -2.24
        case .opening: return 0
        case .result:  return 1.12
        }
    }
}

// MARK: - 卜卦配色

private extension Color {
    /// 古金：六爻、卦环、描边（碑林金石纸墨）
    static let divGold = Color(red: 0.79, green: 0.63, blue: 0.42)
    static let divGoldBright = Color(red: 0.85, green: 0.74, blue: 0.51)
    /// 朱砂：卦印（深色揭晓场景提亮，保持可读）
    static let divCinnabar = Color(red: 0.77, green: 0.42, blue: 0.34)
    /// 暖黑墨底：与碑林深色基底一致
    static let divInk = Color(red: 0.086, green: 0.075, blue: 0.063)
    static let divPanel = Color(red: 0.129, green: 0.11, blue: 0.09)
}

// MARK: - 演示状态（用 ObservableObject 规避本机 Xcode-beta 的 @State 宏问题）

@MainActor
final class PopupController: ObservableObject {
    @Published var stage: PopupStage = .closed
    @Published var autoPlay = false
    @Published var revealed = 0                       // 已定格的爻数（自下而上）
    @Published var lines: [Int] = [1, 1, 1, 0, 0, 0]  // 示例卦（自下而上，1 阳 0 阴）
    @Published var floatUp = false                    // 出卦呼吸浮动相位
    /// 真实起卦传入的卦象；nil 时手动预览随机取卦
    var presetLines: [Int]? = nil

    private var autoTask: Task<Void, Never>?
    private var castTask: Task<Void, Never>?
    private var revealTask: Task<Void, Never>?
    private var floatTask: Task<Void, Never>?
    private var sealTask: Task<Void, Never>?

    /// 手动选阶段
    func select(_ s: PopupStage) {
        stopAll()
        apply(s)
    }

    /// 完整起卦：开盖聚气 → 稍后出卦（六爻逐条定格）
    func runCast() {
        stopAll()
        presetLines = nil
        apply(.opening)
        FeedbackManager.shared.play(.open)
        castTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard !Task.isCancelled else { return }
            self.apply(.result)
        }
    }

    /// 真实起卦揭晓：用采集得到的卦象播放，不再随机
    func castReal(lines: [Int]) {
        stopAll()
        presetLines = lines
        apply(.opening)
        FeedbackManager.shared.play(.open)
        castTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard !Task.isCancelled else { return }
            self.apply(.result)
        }
    }

    func toggleAuto() {
        if autoPlay { stopAll(); return }
        autoPlay = true
        presetLines = nil
        autoTask = Task { @MainActor in
            let seq: [PopupStage] = [.closed, .opening, .result]
            var i = 0
            while !Task.isCancelled && self.autoPlay {
                self.apply(seq[i % seq.count])
                i += 1
                try? await Task.sleep(nanoseconds: 3_600_000_000)
            }
        }
    }

    func stopAll() {
        autoTask?.cancel(); autoTask = nil
        castTask?.cancel(); castTask = nil
        revealTask?.cancel(); revealTask = nil
        floatTask?.cancel(); floatTask = nil
        sealTask?.cancel(); sealTask = nil
        autoPlay = false
    }

    private func apply(_ s: PopupStage) {
        stage = s
        revealed = 0
        revealTask?.cancel()
        floatTask?.cancel()

        guard s == .result else { return }

        // 真实起卦用传入卦象；手动预览随机取卦
        lines = presetLines ?? (0..<6).map { _ in Bool.random() ? 1 : 0 }
        revealTask = Task { @MainActor in
            for i in 1...6 {
                try? await Task.sleep(nanoseconds: 190_000_000)
                guard !Task.isCancelled else { return }
                self.revealed = i
                FeedbackManager.shared.play(.line)   // 每爻落定：轻触感 + 木鱼声
            }
        }
        // 朱砂卦印落下（与 SealController 的 1.2s 延迟对齐）：鼓声 + 成功触感
        sealTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled else { return }
            FeedbackManager.shared.play(.seal)
        }
        // 耳机悬浮呼吸
        floatTask = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                guard !Task.isCancelled else { return }
                self.floatUp.toggle()
            }
        }
    }
}

// MARK: - 预览页

struct AirPodsPopupView: View {
    @StateObject private var ctrl = PopupController()
    /// 真实起卦揭晓时传入记录；nil 为手动预览
    var revealRecord: CastRecord? = nil
    var onDone: (() -> Void)? = nil

    var body: some View {
        ZStack {
            DivinationAtmosphere(stage: ctrl.stage)

            DivinationCard(ctrl: ctrl, revealMode: revealRecord != nil, onDone: onDone)
                .padding(.horizontal, 20)

            if revealRecord != nil {
                VStack {
                    HStack {
                        Spacer()
                        Button { onDone?() } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.title2)
                                .foregroundColor(Color.divGold.opacity(0.85))
                        }
                        .padding(.top, 8)
                        .padding(.trailing, 12)
                    }
                    Spacer()
                }
            }
        }
        .navigationTitle("起卦动画")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if let record = revealRecord { ctrl.castReal(lines: record.lines) }
        }
        // 揭晓动画播完后自动落回结果页；视图消失时 task 自动取消
        .task {
            guard revealRecord != nil else { return }
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard !Task.isCancelled else { return }
            onDone?()
        }
        .onDisappear { ctrl.stopAll() }
    }
}

// MARK: - 玄学氛围背景：墨色渐变 + 太极水印 + 八卦环

private struct DivinationAtmosphere: View {
    let stage: PopupStage
    @StateObject private var ctrl = AtmosphereController()

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color.divInk,
                    Color.divPanel,
                    Color.divInk
                ],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )

            // 中央柔金光
            RadialGradient(
                colors: [Color.divGold.opacity(stage == .result ? 0.16 : 0.08), .clear],
                center: .center, startRadius: 30, endRadius: 320
            )

            // 八卦环缓转
            BaguaRing()
                .rotationEffect(.degrees(ctrl.ringRotation))
                .opacity(stage == .result ? 0.52 : 0.30)
                .onAppear { ctrl.startRing() }

            // 太极水印
            Text("☯")
                .font(.system(size: 240, weight: .ultraLight))
                .foregroundColor(.divGold)
                .opacity(stage == .result ? 0.20 : 0.11)
                .rotationEffect(.degrees(ctrl.taijiRotation))
                .onAppear { ctrl.startTaiji() }
        }
        .ignoresSafeArea()
    }
}

@MainActor
final class AtmosphereController: ObservableObject {
    @Published var ringRotation: Double = 0
    @Published var taijiRotation: Double = 0

    func startRing() {
        withAnimation(.linear(duration: 90).repeatForever(autoreverses: false)) {
            ringRotation = 360
        }
    }

    func startTaiji() {
        withAnimation(.linear(duration: 48).repeatForever(autoreverses: false)) {
            taijiRotation = 360
        }
    }
}

private struct BaguaRing: View {
    private let glyphs = ["☰", "☱", "☲", "☳", "☴", "☵", "☶", "☷"]

    var body: some View {
        ZStack {
            ForEach(0..<8, id: \.self) { i in
                Text(glyphs[i])
                    .font(.system(size: 26, weight: .light))
                    .foregroundColor(.divGold)
                    // 先抵消位置旋转，保持卦符正立
                    .rotationEffect(.degrees(-Double(i) * 45))
                    .offset(y: -168)
                    .rotationEffect(.degrees(Double(i) * 45))
            }
        }
    }
}

// MARK: - 卜卦卡片

private struct DivinationCard: View {
    @ObservedObject var ctrl: PopupController
    var revealMode = false
    var onDone: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 14) {
            // 顶部题头
            VStack(spacing: 4) {
                Text("掷 耳 问 卦")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.divGold.opacity(0.85))
                    .kerning(7)
                Text(ctrl.stage.caption)
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.45))
                    .kerning(2)
            }

            AirPodsProductView(stage: ctrl.stage, floatUp: ctrl.floatUp)
                .frame(height: 208)

            // 带菱形节点的金线分隔
            ZStack {
                Rectangle()
                    .fill(LinearGradient(
                        colors: [.clear, .divGold.opacity(0.45), .clear],
                        startPoint: .leading, endPoint: .trailing
                    ))
                    .frame(height: 0.8)
                Image(systemName: "diamond.fill")
                    .font(.system(size: 6))
                    .foregroundColor(.divGold.opacity(0.7))
            }
            .padding(.horizontal, 12)

            HexagramPanel(lines: ctrl.lines, revealed: ctrl.revealed, stage: ctrl.stage)

            HStack(spacing: 12) {
                if revealMode {
                    Button { onDone?() } label: {
                        Text("查看完整结果")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.divInk)
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .background(
                                LinearGradient(
                                    colors: [.divGold, .divGold.opacity(0.7)],
                                    startPoint: .top, endPoint: .bottom
                                )
                            )
                            .clipShape(Capsule())
                    }
                } else {
                    Button { ctrl.runCast() } label: {
                        Label("起 卦", systemImage: "sparkles")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.divInk)
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .background(
                                LinearGradient(
                                    colors: [.divGold, .divGold.opacity(0.7)],
                                    startPoint: .top, endPoint: .bottom
                                )
                            )
                            .clipShape(Capsule())
                    }

                    Button { ctrl.toggleAuto() } label: {
                        Label(ctrl.autoPlay ? "停 止" : "自动演示",
                              systemImage: ctrl.autoPlay ? "stop.circle" : "play.circle")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.divGold)
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .background(Color.divGold.opacity(0.08))
                            .clipShape(Capsule())
                            .overlay(
                                Capsule().stroke(Color.divGold.opacity(0.38), lineWidth: 1)
                            )
                    }
                }
            }
        }
        .padding(24)
        .frame(maxWidth: 360)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color.divPanel.opacity(0.82))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [.divGold.opacity(0.7), .divGold.opacity(0.12), .divGold.opacity(0.5)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.2
                )
        )
        .shadow(color: .black.opacity(0.55), radius: 34, y: 16)
    }
}

// MARK: - 产品图：真实 3D 模型 + 起卦光效

private struct AirPodsProductView: View {
    let stage: PopupStage
    let floatUp: Bool

    var body: some View {
        ZStack {
            // 聚气光柱（开盖瞬间自盒中升起）
            if stage == .opening {
                Rectangle()
                    .fill(LinearGradient(
                        colors: [.clear, .divGold.opacity(0.22), .clear],
                        startPoint: .bottom, endPoint: .top
                    ))
                    .frame(width: 64, height: 150)
                    .blur(radius: 14)
                    .offset(y: 18)
                    .transition(.opacity)
            }

            // 落地金晕（替代原生黑影）
            Ellipse()
                .fill(RadialGradient(
                    colors: [.divGold.opacity(0.26), .clear],
                    center: .center, startRadius: 4, endRadius: 92
                ))
                .frame(width: 186, height: 28)
                .offset(y: 82)

            AirPodsSceneView(stage: stage, cue: nil, floatUp: floatUp)

            // 聚气符文上浮
            if stage == .opening {
                RuneRise()
            }

            // 出卦金色光环（呼吸）
            if stage == .result {
                Circle()
                    .stroke(Color.divGold.opacity(floatUp ? 0.42 : 0.18), lineWidth: 1)
                    .frame(width: 152, height: 152)
                    .scaleEffect(floatUp ? 1.08 : 1.0)
                    .animation(.easeInOut(duration: 1.2), value: floatUp)
            }
        }
        .frame(height: 208)
    }
}

private struct RuneRise: View {
    @StateObject private var ctrl = RuneRiseController()
    private let glyphs = ["☰", "☱", "☲", "☳", "☴", "☵"]

    var body: some View {
        ZStack {
            ForEach(0..<glyphs.count, id: \.self) { i in
                Text(glyphs[i])
                    .font(.system(size: 15))
                    .foregroundColor(.divGold)
                    .offset(x: CGFloat(i - 2) * 24, y: ctrl.rising ? -58 : 64)
                    .opacity(ctrl.rising ? 0 : 0.9)
            }
        }
        .onAppear { ctrl.start() }
    }
}

@MainActor
final class RuneRiseController: ObservableObject {
    @Published var rising = false

    func start() {
        withAnimation(.easeOut(duration: 1.7).repeatForever(autoreverses: false)) {
            rising = true
        }
    }
}

struct AirPodsSceneView: UIViewRepresentable {
    let stage: PopupStage
    /// 六步动作提示；非 nil 时按动作姿态播放，nil 时按揭晓阶段播放。
    let cue: EarbudAnimationCue?
    let floatUp: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.backgroundColor = .clear
        view.isOpaque = false
        view.antialiasingMode = .multisampling4X
        view.allowsCameraControl = false

        let scene: SCNScene
        if let url = Bundle.main.url(forResource: "AirPods_MagSafe_Rigged", withExtension: "usdz"),
           let loaded = try? SCNScene(url: url, options: nil) {
            scene = loaded
        } else {
            scene = SCNScene(named: "AirPods_MagSafe_Rigged.usdz") ?? SCNScene()
        }
        let cameraNode = configure(scene: scene, stage: stage, cue: cue, coordinator: context.coordinator)
        view.scene = scene
        view.pointOfView = cameraNode
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        guard let scene = uiView.scene else { return }
        let lid = scene.rootNode.childNode(withName: "Case_Lid", recursively: true)
        let left = scene.rootNode.childNode(withName: "Earbud_L", recursively: true)
        let right = scene.rootNode.childNode(withName: "Earbud_R", recursively: true)

        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.55
        if let cue {
            lid?.rotation.x = cue.lidAngle
            left?.eulerAngles = SCNVector3(cue.rotation.x, cue.rotation.y, cue.rotation.z)
            right?.eulerAngles = SCNVector3(cue.rotation.x, cue.rotation.y, cue.rotation.z)
            left?.position = context.coordinator.shifted(context.coordinator.leftBase, z: cue.earLift)
            right?.position = context.coordinator.shifted(context.coordinator.rightBase, z: cue.earLift)
        } else {
            lid?.rotation.x = stage.lidAngle
            left?.eulerAngles = SCNVector3Zero
            right?.eulerAngles = SCNVector3Zero
            let lift = stage.earLift + (stage == .result && floatUp ? 0.32 : 0)
            left?.position = context.coordinator.shifted(context.coordinator.leftBase, z: lift)
            right?.position = context.coordinator.shifted(context.coordinator.rightBase, z: lift)
        }
        SCNTransaction.commit()
    }

    @discardableResult
    private func configure(scene: SCNScene, stage: PopupStage, cue: EarbudAnimationCue?, coordinator: Coordinator) -> SCNNode {
        let left = scene.rootNode.childNode(withName: "Earbud_L", recursively: true)
        let right = scene.rootNode.childNode(withName: "Earbud_R", recursively: true)
        let lid = scene.rootNode.childNode(withName: "Case_Lid", recursively: true)
        coordinator.leftBase = left?.position ?? SCNVector3Zero
        coordinator.rightBase = right?.position ?? SCNVector3Zero

        // 首帧直接落到目标姿态，避免从模型原始打开态闪一下。
        if let cue {
            lid?.rotation.x = cue.lidAngle
            left?.eulerAngles = SCNVector3(cue.rotation.x, cue.rotation.y, cue.rotation.z)
            right?.eulerAngles = SCNVector3(cue.rotation.x, cue.rotation.y, cue.rotation.z)
            left?.position = coordinator.shifted(coordinator.leftBase, z: cue.earLift)
            right?.position = coordinator.shifted(coordinator.rightBase, z: cue.earLift)
        } else {
            lid?.rotation.x = stage.lidAngle
            left?.position = coordinator.shifted(coordinator.leftBase, z: stage.earLift)
            right?.position = coordinator.shifted(coordinator.rightBase, z: stage.earLift)
        }

        // 正交相机：USDZ 已放大 80×，沿用此前已验证能正常显示的相机参数。
        let cameraNode = SCNNode()
        let camera = SCNCamera()
        camera.usesOrthographicProjection = true
        camera.orthographicScale = 5.6
        cameraNode.camera = camera
        cameraNode.position = SCNVector3(0.2, 2.4, 10)
        scene.rootNode.addChildNode(cameraNode)
        cameraNode.look(at: SCNVector3(0, 0.3, 0))

        let ambient = SCNNode()
        let ambientLight = SCNLight()
        ambientLight.type = .ambient
        ambientLight.intensity = 900
        ambient.light = ambientLight
        scene.rootNode.addChildNode(ambient)

        let key = SCNNode()
        let keyLight = SCNLight()
        keyLight.type = .directional
        keyLight.intensity = 1200
        key.light = keyLight
        key.position = SCNVector3(3, 6, 6)
        key.look(at: SCNVector3(0, 0, 0))
        scene.rootNode.addChildNode(key)

        let fill = SCNNode()
        let fillLight = SCNLight()
        fillLight.type = .directional
        fillLight.intensity = 600
        fill.light = fillLight
        fill.position = SCNVector3(-4, 2, -3)
        fill.look(at: SCNVector3(0, 0, 0))
        scene.rootNode.addChildNode(fill)
        return cameraNode
    }

    final class Coordinator {
        var leftBase = SCNVector3Zero
        var rightBase = SCNVector3Zero

        func shifted(_ base: SCNVector3, z: Float) -> SCNVector3 {
            SCNVector3(base.x, base.y, base.z + z)
        }
    }
}

// MARK: - 卜卦面板：六爻定格 + 上下卦 + 朱砂卦印

private struct HexagramPanel: View {
    let lines: [Int]
    let revealed: Int
    let stage: PopupStage

    private var hexagram: Hexagram { Hexagram.lookup(lines: lines) }
    private var upperTrigram: String { Hexagram.trigramName(Array(lines[3...])) }
    private var lowerTrigram: String { Hexagram.trigramName(Array(lines[0..<3])) }

    var body: some View {
        VStack(spacing: 8) {
            if stage == .result {
                HStack(alignment: .center, spacing: 18) {
                    HexagramGlyph(lines: lines, revealed: revealed)

                    VStack(alignment: .leading, spacing: 6) {
                        HexagramSeal(number: hexagram.number, name: hexagram.name)

                        Text("上 \(upperTrigram) · 下 \(lowerTrigram)")
                            .font(.system(size: 10))
                            .foregroundColor(.divGold.opacity(0.7))

                        Text(hexagram.meaning)
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(0.62))
                            .lineLimit(3)
                        if revealed > 0 {
                            Text("「\(hexagram.detail.lines[revealed - 1])」")
                                .font(.system(size: 10))
                                .foregroundColor(.divGold.opacity(0.78))
                                .lineLimit(2)
                                .transition(.opacity)
                        }
                    }
                }
                .animation(.easeIn, value: revealed)
            } else {
                Text("六爻未定 · 静心凝神\n开盖聚气后逐爻显现")
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.38))
                    .multilineTextAlignment(.center)
                    .kerning(2)
                    .frame(height: 76)
            }
        }
        .frame(minHeight: 104)
    }
}

private struct HexagramGlyph: View {
    let lines: [Int]
    let revealed: Int

    var body: some View {
        VStack(spacing: 6) {
            // 上爻在顶部：倒序绘制；定格按自下而上（索引 < revealed）
            ForEach(Array(lines.enumerated().reversed()), id: \.offset) { idx, bit in
                let on = idx < revealed
                HStack(spacing: 6) {
                    if bit == 1 {
                        Capsule().fill(on ? Color.divGold : Color.white.opacity(0.14))
                            .frame(width: 56, height: 5)
                    } else {
                        Capsule().fill(on ? Color.divGold : Color.white.opacity(0.14))
                            .frame(width: 24, height: 5)
                        Capsule().fill(on ? Color.divGold : Color.white.opacity(0.14))
                            .frame(width: 24, height: 5)
                    }
                }
                .shadow(color: on ? Color.divGold.opacity(0.65) : .clear, radius: on ? 6 : 0)
                .scaleEffect(on ? 1 : 0.88)
                .opacity(on ? 1 : 0.55)
                .animation(.spring(response: 0.34, dampingFraction: 0.62), value: on)
            }
        }
        .frame(width: 62)
    }
}

private struct HexagramSeal: View {
    let number: Int
    let name: String
    @StateObject private var ctrl = SealController()

    var body: some View {
        HStack(spacing: 6) {
            Text("第\(number)卦")
                .font(.system(size: 10))
                .foregroundColor(.white.opacity(0.45))
            Text(name)
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(.divCinnabar)
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .stroke(Color.divCinnabar.opacity(0.85), lineWidth: 1.4)
                )
        }
        .scaleEffect(ctrl.stamped ? 1 : 1.35)
        .opacity(ctrl.stamped ? 1 : 0)
        .onAppear { ctrl.stamp() }
    }
}

@MainActor
final class SealController: ObservableObject {
    @Published var stamped = false

    func stamp() {
        // 六爻定格约 1.14s 后再盖印
        withAnimation(.spring(response: 0.42, dampingFraction: 0.7).delay(1.2)) {
            stamped = true
        }
    }
}
