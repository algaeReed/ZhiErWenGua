import Foundation
import Combine

// MARK: - 模式与数据模型

enum CastMode: String, CaseIterable, Identifiable {
    case wear = "静心摇卦"
    case toss = "掷耳问卦"
    case blend = "融合问卦"

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .wear:  return "戴耳机做 6 个动作，用头部姿态成卦"
        case .toss: return "做 6 次掷下动作，用耳机运动轨迹成卦"
        case .blend: return "3 个动作定上卦，3 次抛掷定下卦"
        }
    }

    var icon: String {
        switch self {
        case .wear: return "gyroscope"
        case .toss: return "waveform.path.ecg"
        case .blend: return "sparkles"
        }
    }

    /// 需要采集的爻数：静心/掷耳各 6，融合各 3
    var gestureCount: Int { self == .toss ? 0 : (self == .blend ? 3 : 6) }
    var tossCount: Int { self == .wear ? 0 : (self == .blend ? 3 : 6) }
}

struct LineEvidence: Codable, Hashable {
    let source: String      // "motion" / "impact"
    let label: String       // "点头" / "第 3 次撞击"
    let detail: String      // "rx=7.48 rad/s" / "峰值 0.034 · 延迟 1.37s"
    let bit: Int            // 0 阴 / 1 阳
    let phase: String       // "gesture" / "toss"，用于按操作先后还原顺序

    init(source: String, label: String, detail: String, bit: Int, phase: String) {
        self.source = source
        self.label = label
        self.detail = detail
        self.bit = bit
        self.phase = phase
    }

    enum CodingKeys: String, CodingKey {
        case source, label, detail, bit, phase
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        source = try c.decode(String.self, forKey: .source)
        label = try c.decode(String.self, forKey: .label)
        detail = try c.decode(String.self, forKey: .detail)
        bit = try c.decode(Int.self, forKey: .bit)
        // 旧记录没有 phase，用标签兜底推断，保证历史详情页也能按操作顺序显示。
        phase = try c.decodeIfPresent(String.self, forKey: .phase)
            ?? (label.contains("次掷下") ? "toss" : "gesture")
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(source, forKey: .source)
        try c.encode(label, forKey: .label)
        try c.encode(detail, forKey: .detail)
        try c.encode(bit, forKey: .bit)
        try c.encode(phase, forKey: .phase)
    }
}

struct CastRecord: Codable, Identifiable, Hashable {
    let id: UUID
    let date: Date
    let question: String
    let mode: String
    let lines: [Int]        // 自下而上，0 阴 1 阳
    let evidence: [LineEvidence]

    init(question: String, mode: CastMode, lines: [Int], evidence: [LineEvidence]) {
        self.id = UUID()
        self.date = Date()
        self.question = question
        self.mode = mode.rawValue
        self.lines = lines
        self.evidence = evidence
    }

    /// 结果页展示用：始终按真实操作先后排列。
    /// 融合模式旧记录存的是「掷下→动作」，这里还原为「动作→掷下」；
    /// 新记录落盘时已是操作顺序，返回的仍是同一序列。
    var executionEvidence: [LineEvidence] {
        guard mode == CastMode.blend.rawValue else { return evidence }
        let gestures = evidence.filter { $0.phase != "toss" }
        let tosses = evidence.filter { $0.phase == "toss" }
        return gestures + tosses
    }

    var hexagram: Hexagram { Hexagram.lookup(lines: lines) }
}

// MARK: - 六十四卦

struct Hexagram {
    let number: Int
    let name: String
    let pinyin: String
    let meaning: String

    /// pattern 为六爻自下而上的 0/1 字符串（阳=1，阴=0）
    static let all: [String: Hexagram] = [
        "111111": Hexagram(1, "乾", "qián", "刚健进取。宜主动开创，持正不骄，忌躁进。"),
        "000000": Hexagram(2, "坤", "kūn", "厚德载物。宜柔顺包容、守正跟随，忌争先。"),
        "100010": Hexagram(3, "屯", "zhūn", "初生艰难。起步有阻，宜立根基、求助力。"),
        "010001": Hexagram(4, "蒙", "méng", "蒙昧待启。宜求教学习，忌自以为是。"),
        "111010": Hexagram(5, "需", "xū", "等待时机。时机未至，宜耐心守候。"),
        "010111": Hexagram(6, "讼", "sòng", "争讼分歧。宜止争和解，忌纠缠对立。"),
        "010000": Hexagram(7, "师", "shī", "纪律与团队。宜有组织地行动，忌无序冲动。"),
        "000010": Hexagram(8, "比", "bǐ", "亲和互助。宜结伴相依，忌离心离德。"),
        "111011": Hexagram(9, "小畜", "xiǎo xù", "小有积蓄。力量尚小，宜蓄力待时。"),
        "110111": Hexagram(10, "履", "lǚ", "如履薄冰。宜谨慎守礼，忌轻率妄行。"),
        "111000": Hexagram(11, "泰", "tài", "通泰安和。宜把握顺境，居安思危。"),
        "000111": Hexagram(12, "否", "pǐ", "闭塞不通。宜收敛自保，等待转机。"),
        "101111": Hexagram(13, "同人", "tóng rén", "志同道合。宜合作共事，忌门户之见。"),
        "111101": Hexagram(14, "大有", "dà yǒu", "盛大富有。宜广纳包容，持盈保泰。"),
        "001000": Hexagram(15, "谦", "qiān", "谦逊有度。宜低调守分，忌张扬。"),
        "000100": Hexagram(16, "豫", "yù", "安逸愉悦。宜顺势而动，忌沉溺享乐。"),
        "100110": Hexagram(17, "随", "suí", "随顺时势。宜跟随正道，忌盲从。"),
        "011001": Hexagram(18, "蛊", "gǔ", "积弊待治。宜整顿修正，忌因循守旧。"),
        "110000": Hexagram(19, "临", "lín", "临近逼近。宜把握时机、亲临其事。"),
        "000011": Hexagram(20, "观", "guān", "观察省思。宜静观其变，忌急于表态。"),
        "100101": Hexagram(21, "噬嗑", "shì kè", "排除阻碍。宜果断处置，忌姑息。"),
        "101001": Hexagram(22, "贲", "bì", "文饰之美。宜注重形象礼节，忌浮华。"),
        "000001": Hexagram(23, "剥", "bō", "剥落消退。宜守静勿进，保存实力。"),
        "100000": Hexagram(24, "复", "fù", "一阳来复。宜休养生息、重新出发。"),
        "100111": Hexagram(25, "无妄", "wú wàng", "宜守正勿妄动，忌非分之想。"),
        "111001": Hexagram(26, "大畜", "dà chù", "大有积蓄。宜蓄德蓄才，厚积薄发。"),
        "100001": Hexagram(27, "颐", "yí", "颐养之道。宜慎言慎食，修养身心。"),
        "011110": Hexagram(28, "大过", "dà guò", "负担过重。宜非常手段补救，忌硬撑。"),
        "010010": Hexagram(29, "坎", "kǎn", "险陷重重。宜守诚前行，忌慌乱。"),
        "101101": Hexagram(30, "离", "lí", "附丽光明。宜依附正道，保持清明。"),
        "001110": Hexagram(31, "咸", "xián", "感应相通。宜以诚相感，忌轻浮。"),
        "011100": Hexagram(32, "恒", "héng", "恒久持续。宜持之以恒，忌朝令夕改。"),
        "001111": Hexagram(33, "遁", "dùn", "退避隐藏。宜急流勇退，忌恋栈。"),
        "111100": Hexagram(34, "大壮", "dà zhuàng", "阳气壮盛。宜守正不骄，忌恃强妄动。"),
        "000101": Hexagram(35, "晋", "jìn", "上进光明。宜顺势推进，忌急功近利。"),
        "101000": Hexagram(36, "明夷", "míng yí", "光明受损。宜内明外顺，韬光养晦。"),
        "101011": Hexagram(37, "家人", "jiā rén", "家道端正。宜修齐家庭，忌内外失序。"),
        "110101": Hexagram(38, "睽", "kuí", "分歧背离。宜求同存异，忌激化矛盾。"),
        "001010": Hexagram(39, "蹇", "jiǎn", "行路艰难。宜止步待援，忌硬闯。"),
        "010100": Hexagram(40, "解", "xiè", "困难和缓。宜解开症结，速行勿拖。"),
        "110001": Hexagram(41, "损", "sǔn", "减损节制。宜舍多得少，忌贪求。"),
        "100011": Hexagram(42, "益", "yì", "增益有助。宜利他前行，忌自满。"),
        "111110": Hexagram(43, "夬", "guài", "决断去邪。宜果断处置，忌犹豫。"),
        "011111": Hexagram(44, "姤", "gòu", "不期而遇。宜谨慎辨识，忌轻信。"),
        "000110": Hexagram(45, "萃", "cuì", "聚集汇合。宜聚拢人心，忌涣散。"),
        "011000": Hexagram(46, "升", "shēng", "循序渐进。宜稳步上升，忌躁进。"),
        "010110": Hexagram(47, "困", "kùn", "困顿受压。宜守志待通，忌妄动。"),
        "011010": Hexagram(48, "井", "jǐng", "井养不穷。宜修己惠人，持之以恒。"),
        "101110": Hexagram(49, "革", "gé", "变革更新。宜顺天应人，忌轻率改动。"),
        "011101": Hexagram(50, "鼎", "dǐng", "烹物成器。宜稳重育人，忌急成。"),
        "100100": Hexagram(51, "震", "zhèn", "震动惊惧。宜戒惧修省，忌慌张。"),
        "001001": Hexagram(52, "艮", "gèn", "静止安止。宜止欲静心，忌妄动。"),
        "001011": Hexagram(53, "渐", "jiàn", "循序渐进。宜稳扎稳打，忌躐等。"),
        "110100": Hexagram(54, "归妹", "guī mèi", "婚嫁失序。宜守礼慎终，忌急就。"),
        "101100": Hexagram(55, "丰", "fēng", "丰盛盛大。宜持盈保泰，忌骄奢。"),
        "001101": Hexagram(56, "旅", "lǚ", "漂泊在外。宜谨慎低调，忌恋战。"),
        "011011": Hexagram(57, "巽", "xùn", "顺入谦柔。宜柔性推进，忌优柔。"),
        "110110": Hexagram(58, "兑", "duì", "喜悦言说。宜和悦交流，忌口舌。"),
        "010011": Hexagram(59, "涣", "huàn", "涣散疏解。宜聚合人心，忌离散。"),
        "110010": Hexagram(60, "节", "jié", "节制有度。宜立规矩，忌过度。"),
        "110011": Hexagram(61, "中孚", "zhōng fú", "内心诚信。宜以诚感人，忌虚伪。"),
        "001100": Hexagram(62, "小过", "xiǎo guò", "小有过越。宜下不宜上，宜细行勿大举。"),
        "101010": Hexagram(63, "既济", "jì jì", "事已大成。宜守成防乱，忌松懈。"),
        "010101": Hexagram(64, "未济", "wèi jì", "事未竟成。宜慎终如始，忌半途而废。")
    ]

    private init(_ number: Int, _ name: String, _ pinyin: String, _ meaning: String) {
        self.number = number
        self.name = name
        self.pinyin = pinyin
        self.meaning = meaning
    }

    static func lookup(lines: [Int]) -> Hexagram {
        let pattern = lines.map { String($0) }.joined()
        return all[pattern] ?? all["000000"]!
    }

    /// 下卦 / 上卦的中文名（输入为自下而上的三爻）
    static func trigramName(_ bits: [Int]) -> String {
        switch bits.map(String.init).joined() {
        case "111": return "乾 ☰"; case "110": return "兑 ☱"
        case "101": return "离 ☲"; case "100": return "震 ☳"
        case "011": return "巽 ☴"; case "010": return "坎 ☵"
        case "001": return "艮 ☶"; default: return "坤 ☷"
        }
    }
}

// MARK: - 六步仪式：动作推荐 + 对应耳机动画

/// 每步推荐动作与耳机动画提示。动画只是仪式引导，不强制用户必须做完全相同的动作；
/// 真正的爻值仍由当次采集到的运动/声音数据确定性映射。
enum EarbudAnimationCue: String, CaseIterable, Identifiable {
    case nod, tilt, shake, swing, lift, flip, drop, rebox, settle

    var id: String { rawValue }

    var action: String {
        switch self {
        case .nod:    return "点头"
        case .tilt:   return "侧倾"
        case .shake:  return "摇头"
        case .swing:  return "甩动"
        case .lift:   return "抬手"
        case .flip:   return "翻转"
        case .drop:   return "掷下"
        case .rebox:  return "回盒"
        case .settle: return "落定"
        }
    }

    var caption: String {
        switch self {
        case .nod:    return "双耳轻点 · 一念落定"
        case .tilt:   return "双耳侧倾 · 听风辨向"
        case .shake:  return "双耳轻摇 · 散去杂念"
        case .swing:  return "双耳甩动 · 气机流转"
        case .lift:   return "双耳升起 · 待掷"
        case .flip:   return "盒盖翻转 · 阴阳将分"
        case .drop:   return "耳机掷下 · 声动成爻"
        case .rebox:  return "归盒蓄势 · 静待再掷"
        case .settle: return "卦印落定 · 六爻成形"
        }
    }

    var symbol: String {
        switch self {
        case .nod:    return "arrow.down"
        case .tilt:   return "arrow.left.and.right"
        case .shake:  return "waveform.path"
        case .swing:  return "wind"
        case .lift:   return "arrow.up"
        case .flip:   return "rotate.3d"
        case .drop:   return "dice"
        case .rebox:  return "square.and.arrow.down"
        case .settle: return "seal"
        }
    }

    /// SceneKit 节点局部 X 轴盒盖角，弧度。
    var lidAngle: Float {
        switch self {
        case .rebox: return 118 * .pi / 180
        default:     return 0
        }
    }

    /// 耳机沿模型局部 Z 轴位移。
    var earLift: Float {
        switch self {
        case .nod, .tilt, .shake, .swing: return 0.55
        case .lift:   return 1.2
        case .flip:   return 1.45
        case .drop:   return -1.35
        case .rebox:  return -2.0
        case .settle: return 1.12
        }
    }

    /// 耳机旋转量（弧度），用于把动作提示映射成可见姿态。
    var rotation: (x: Float, y: Float, z: Float) {
        switch self {
        case .nod:    return (0.20, 0, 0)
        case .tilt:   return (0, 0, 0.22)
        case .shake:  return (0, 0.30, 0)
        case .swing:  return (0, -0.34, 0.12)
        case .lift:   return (0, 0, 0)
        case .flip:   return (0, 0, 0.55)
        case .drop:   return (-0.38, 0, 0)
        case .rebox:  return (0, 0, 0)
        case .settle: return (0, 0, 0)
        }
    }
}

struct CastStepGuide {
    let index: Int
    let action: String
    let cue: EarbudAnimationCue
    let hint: String
}

enum CastRitual {
    /// 静心摇卦的六步动作。
    static let gestureSteps: [CastStepGuide] = [
        CastStepGuide(index: 0, action: "点头", cue: .nod,   hint: "轻点一下，像点头应卦"),
        CastStepGuide(index: 1, action: "侧倾", cue: .tilt,  hint: "向左或向右倾斜头部"),
        CastStepGuide(index: 2, action: "摇头", cue: .shake, hint: "左右轻摇，散去杂念"),
        CastStepGuide(index: 3, action: "甩动", cue: .swing, hint: "短促甩动，幅度略大"),
        CastStepGuide(index: 4, action: "点头", cue: .nod,   hint: "再点一次，意念归于一处"),
        CastStepGuide(index: 5, action: "侧倾", cue: .tilt,  hint: "最后侧倾，六爻将成")
    ]

    /// 掷耳问卦的六步动作。
    static let tossSteps: [CastStepGuide] = [
        CastStepGuide(index: 0, action: "抬手", cue: .lift,   hint: "拿起耳机，稍作停顿"),
        CastStepGuide(index: 1, action: "翻转", cue: .flip,   hint: "翻转一次，让气机动起来"),
        CastStepGuide(index: 2, action: "掷下", cue: .drop,   hint: "明显掷下，听落地声"),
        CastStepGuide(index: 3, action: "回盒", cue: .rebox,  hint: "放回盒中，蓄势再掷"),
        CastStepGuide(index: 4, action: "再掷", cue: .drop,   hint: "再掷一次，声与动同取"),
        CastStepGuide(index: 5, action: "落定", cue: .settle, hint: "盖盒收势，六爻落定")
    ]

    static func guide(index: Int, isToss: Bool) -> CastStepGuide {
        let steps = isToss ? tossSteps : gestureSteps
        return steps[min(max(index, 0), steps.count - 1)]
    }
}

/// 快捷提问文案库，两端共用；按组轮换，避免用户看到重复的一批。
enum QuickQuestionBank {
    static let groups: [[String]] = [
        ["今日事业运如何", "这个项目该继续吗", "适合跳槽吗", "当下工作重心是什么", "这次汇报会顺利吗"],
        ["这段关系会有结果吗", "他此刻在想什么", "该主动联系吗", "这段友情如何修复", "家庭关系怎么缓和"],
        ["近期财运如何", "这笔投资该出手吗", "适合借钱给别人吗", "开销该怎么调整", "明天适合签合同吗"],
        ["这件事该如何决断", "要不要接受这个机会", "现在行动还是等待", "该坚持还是放下", "哪条路更适合我"],
        ["明天适合做什么", "今天出门要注意什么", "今晚适合独处吗", "这周状态如何", "适合开始新习惯吗"],
        ["我现在最该放下什么", "内心真正想要什么", "如何缓解当下的焦虑", "近期需要警惕什么", "什么能带来平静"]
    ]
}

/// 无耳机模式：仅在设置页显式开启，默认关闭。
/// 开启后走和真实采集相同的编码/日志链路，数据标记为模拟，不伪装成真实测量。
@MainActor
final class NoHeadphoneSettings: ObservableObject {
    static let shared = NoHeadphoneSettings()
    private let key = "divination.noHeadphone.v1"

    @Published var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: key) }
    }

    private init() {
        enabled = UserDefaults.standard.bool(forKey: key)
    }
}

// MARK: - 历史记录

final class DivinationHistory: ObservableObject {
    @Published var records: [CastRecord] = []
    private let key = "divination.history.v1"

    init() { load() }

    func save(_ record: CastRecord) {
        records.insert(record, at: 0)
        if records.count > 50 { records = Array(records.prefix(50)) }
        persist()
    }

    func delete(id: UUID) {
        records.removeAll { $0.id == id }
        persist()
    }

    func clear() {
        records = []
        persist()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key) else { return }
        records = (try? JSONDecoder().decode([CastRecord].self, from: data)) ?? []
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(records) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
