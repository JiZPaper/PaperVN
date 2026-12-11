import Combine
import SwiftUI

/// 简报第一页的问候语：按当前时刻从几种说法里随机选一种，同一天同一时段内保持不变。
/// 12月24日（平安夜）与12月25日（圣诞节）自动切换为圣诞专属问候。
enum Today问候 {
    enum 说法: CaseIterable {
        case 早上好, 中午好, 晚上好, 安安, 新的一天, 还没睡, 夜猫子, 夕阳西下
        case 平安夜好, 平安夜安安, 平安夜还没睡
        case 圣诞快乐, 圣诞夜安安
    }

    static func 候选(小时 hour: Int, 圣诞阶段: 圣诞阶段? = nil) -> [说法] {
        switch 圣诞阶段 {
        case .平安夜:
            switch hour {
            case 0..<5, 23:
                return [.平安夜还没睡, .平安夜安安]
            default:
                return [.平安夜好, .平安夜安安]
            }
        case .圣诞节:
            switch hour {
            case 0..<5, 23:
                return [.圣诞夜安安, .圣诞快乐]
            default:
                return [.圣诞快乐]
            }
        case .圣诞季, nil:
            break
        }

        switch hour {
        case 0..<5: return [.还没睡, .夜猫子, .安安]
        case 5..<8: return [.新的一天, .早上好, .安安]
        case 8..<11: return [.早上好, .新的一天, .安安]
        case 11..<14: return [.中午好, .安安]
        case 14..<17: return [.安安]
        case 17..<19: return [.夕阳西下, .安安]
        case 19..<23: return [.晚上好, .安安]
        default: return [.夜猫子, .晚上好, .还没睡]
        }
    }

    static func 选择(_ now: Date = Date(), 圣诞阶段 overridePhase: 圣诞阶段? = nil) -> 说法 {
        let calendar = Today放送表模型.日历
        let hour = calendar.component(.hour, from: now)
        let phase = overridePhase ?? 节日主题中心.有效圣诞阶段(日期: now, 日历: calendar)
        let options = 候选(小时: hour, 圣诞阶段: phase)
        // 用日期和时段做种子：同一时段反复打开不会变来变去
        let day = calendar.ordinality(of: .day, in: .era, for: now) ?? 0
        let seed = day &* 31 &+ options.count &* 7 &+ hour / 3
        return options[abs(seed) % options.count]
    }

    static func 文本(
        _ 说法: 说法,
        名字 name: String?,
        时间 now: Date = Date(),
        圣诞阶段 overridePhase: 圣诞阶段? = nil
    ) -> String {
        // 没有登录任何账户时只用平常的问候语（“早上好。”），俏皮的说法要带着名字才自然
        guard let name else {
            switch 说法 {
            case .平安夜好, .平安夜安安, .平安夜还没睡:
                return String(localized: "平安夜好。")
            case .圣诞快乐, .圣诞夜安安:
                return String(localized: "圣诞快乐。")
            default:
                break
            }
            let phase = overridePhase ?? 节日主题中心.有效圣诞阶段(日期: now, 日历: Today放送表模型.日历)
            switch phase {
            case .平安夜:
                return String(localized: "平安夜好。")
            case .圣诞节:
                return String(localized: "圣诞快乐。")
            case .圣诞季, nil:
                break
            }
            switch Today放送表模型.日历.component(.hour, from: now) {
            case 5..<11: return String(localized: "早上好。")
            case 11..<14: return String(localized: "中午好。")
            case 14..<18: return String(localized: "下午好。")
            default: return String(localized: "晚上好。")
            }
        }
        return switch 说法 {
        case .早上好: String(localized: "早上好，\(name)。")
        case .中午好: String(localized: "中午好，\(name)。")
        case .晚上好: String(localized: "晚上好，\(name)。")
        case .安安: String(localized: "安安，\(name)。")
        case .新的一天: String(localized: "新的一天，\(name)。")
        case .还没睡: String(localized: "是谁还没睡呢，\(name)？")
        case .夜猫子: String(localized: "夜猫子\(name)，晚上好。")
        case .夕阳西下: String(localized: "夕阳西下，\(name)。")
        case .平安夜好: String(localized: "平安夜好，\(name)。")
        case .平安夜安安: String(localized: "平安夜安安，\(name)。")
        case .平安夜还没睡: String(localized: "平安夜还没睡吗，\(name)？")
        case .圣诞快乐: String(localized: "圣诞快乐，\(name)。")
        case .圣诞夜安安: String(localized: "圣诞夜安安，\(name)。")
        }
    }
}

/// 问候语里的名字：登录了哪个账户就用哪个账户的名字；登录了好几个时在设置里选择。
/// Paper账户（有昵称时）排在最前面：登录 Paper账户后默认用它的昵称，在设置里另选别的账户也会记住；
/// 之后换了另一个 Paper账户登录，再默认用新账户的昵称。
enum Today问候名称 {
    static let 来源键 = "todayGreetingNameSource"
    /// 在设置里选择时登录的是哪个 Paper账户（没有登录时为空字符串）：和现在登录的不同，说明是之后才登录的，默认改用 Paper账户
    static let 选择时Paper账户键 = "todayGreetingNameChosenPaperAccount"
    static let Paper账户来源 = "paperAccount"

    struct 账户: Identifiable, Hashable {
        /// 平台（资料库平台的 rawValue；Paper账户是 `Paper账户来源`）。
        let id: String
        let 平台: String
        let 名字: String
    }

    @MainActor
    static func 账户列表(auth: 用户登录) -> [账户] {
        var result: [账户] = []
        if let profile = PaperAccount账户.shared.资料,
           let nickname = profile.nickname?.trimmingCharacters(in: .whitespacesAndNewlines), !nickname.isEmpty {
            result.append(账户(id: Paper账户来源, 平台: String(localized: "Paper账户"), 名字: nickname))
        }
        let vndbName = auth.username.trimmingCharacters(in: .whitespacesAndNewlines)
        if auth.isLoggedIn, !vndbName.isEmpty {
            result.append(账户(id: 资料库平台.vndb.rawValue, 平台: 资料库平台.vndb.localizedTitle, 名字: vndbName))
        }
        for (platform, name) in PaperVNSync中心.shared.账户名称 {
            result.append(账户(id: platform.rawValue, 平台: platform.localizedTitle, 名字: name))
        }
        return result
    }

    /// 现在用哪个账户：Paper账户是在选择之后才登录的就用 Paper账户；选中的账户不再登录时用第一个（有 Paper账户时就是它）。
    @MainActor
    static func 当前选择(auth: 用户登录, 选择 source: String) -> String? {
        let accounts = 账户列表(auth: auth)
        if let paperID = PaperAccount账户.shared.资料?.id,
           accounts.contains(where: { $0.id == Paper账户来源 }),
           UserDefaults.standard.string(forKey: 选择时Paper账户键) != paperID {
            return Paper账户来源
        }
        return (accounts.first { $0.id == source } ?? accounts.first)?.id
    }

    @MainActor
    static func 名字(auth: 用户登录, 选择 source: String) -> String? {
        let id = 当前选择(auth: auth, 选择: source)
        return 账户列表(auth: auth).first { $0.id == id }?.名字
    }

    /// 设置里选择时调用：同时记下当时登录的 Paper账户
    @MainActor
    static func 记下选择时的Paper账户() {
        UserDefaults.standard.set(PaperAccount账户.shared.资料?.id ?? "", forKey: 选择时Paper账户键)
    }
}

/// 资料库里的角色在今天和明天的生日：玩过或看过（游玩中、已玩、搁置、抛弃）的作品里的角色。
/// 视觉小说按资料库里的 VNDB 编号查询；动画、漫画与轻小说先从 AniList 读出各作品角色的生日，存成一张表
/// （生日不会变，表在缓存目录里保存，资料库加了新作品时才读新作品的），再从表里找出今明两天的。
@MainActor
final class Today资料库生日模型: ObservableObject {
    static let shared = Today资料库生日模型()

    /// 先今天、后明天。
    @Published private(set) var 角色: [Today生日角色] = []
    @Published private(set) var 已载入 = false

    var 今天的角色: [Today生日角色] { 角色.filter { !$0.是明天 } }

    private var 载入键: String?
    private static let 玩过的状态: Set<资料库状态> = [.completed, .inProgress, .onHold, .dropped]
    private static let 每次最多编号 = 100

    func 载入(资料库 entries: [本地资料库条目], 类型 types: Set<作品类型>) async {
        let calendar = Today放送表模型.日历
        let now = Date()
        let tomorrowDate = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        let today = (month: calendar.component(.month, from: now), day: calendar.component(.day, from: now))
        let tomorrow = (month: calendar.component(.month, from: tomorrowDate), day: calendar.component(.day, from: tomorrowDate))
        let played = entries.filter { entry in
            entry.状态.map(Self.玩过的状态.contains) == true && types.contains(entry.类型)
        }
        let key = "\(today.month)-\(today.day)|\(played.count)|" + types.map(\.rawValue).sorted().joined(separator: ",")
        guard key != 载入键 else { return }
        载入键 = key

        let vnIDs = played
            .filter { $0.类型 == .visualNovel }
            .compactMap { $0.vndb?.id ?? $0.平台ID[.vndb] }
        let works = played.filter { $0.类型 != .visualNovel }

        async let visualNovel = Self.视觉小说角色(vnIDs, 今天: today, 明天: tomorrow)
        async let others = Today作品角色生日表.shared.角色(works, 今天: today, 明天: tomorrow)
        let (a, b) = await (visualNovel, others)
        guard 载入键 == key else { return }
        角色 = (a + b).filter { !$0.是明天 } + (a + b).filter(\.是明天)
        已载入 = true
    }

    private static func 视觉小说角色(
        _ ids: [String],
        今天 today: (month: Int, day: Int),
        明天 tomorrow: (month: Int, day: Int)
    ) async -> [Today生日角色] {
        var result: [Today生日角色] = []
        var seen: Set<String> = []
        for start in stride(from: 0, to: ids.count, by: 每次最多编号) {
            let chunk = Array(ids[start..<min(ids.count, start + 每次最多编号)])
            let characters = (try? await VNDB探索服务.shared.生日角色(日期: [today, tomorrow], 视觉小说: chunk)) ?? []
            for character in characters where seen.insert(character.id).inserted {
                var item = Today生日角色.vndb(character)
                item.是明天 = character.birthday?.first == tomorrow.month
                    && character.birthday?.dropFirst().first == tomorrow.day
                    && !(today.month == tomorrow.month && today.day == tomorrow.day)
                result.append(item)
            }
        }
        return result
    }
}

/// 摘要搭配的作品或角色读取到的资料。
enum Today摘要主题: Hashable {
    case 视觉小说(探索视觉小说)
    case 角色(探索角色)
    case 作品(作品搜索结果)

    var 图片: (url: String?, sexual: Double?, violence: Double?) {
        switch self {
        case let .视觉小说(vn): (vn.image?.url, vn.image?.sexual, vn.image?.violence)
        case let .角色(character): (character.image?.url, character.image?.sexual, character.image?.violence)
        case let .作品(work): (work.封面, work.成人内容 ? 2 : nil, nil)
        }
    }
}

@MainActor
final class Today摘要主题缓存 {
    static let shared = Today摘要主题缓存()
    private var 主题: [String: Today摘要主题] = [:]

    private static func 键(_ subject: Today关联内容) -> String {
        "\(subject.type.rawValue):\(subject.id)"
    }

    func 已缓存(_ subject: Today关联内容) -> Today摘要主题? {
        主题[Self.键(subject)]
    }

    func 读取(_ subject: Today关联内容) async -> Today摘要主题? {
        let key = Self.键(subject)
        if let cached = 主题[key] { return cached }
        let value: Today摘要主题?
        switch subject.type {
        case .visualNovel:
            value = (try? await VNDB探索服务.shared.视觉小说(编号: [subject.id]))?.first.map { .视觉小说($0) }
        case .character:
            value = (try? await VNDB探索服务.shared.角色详情(id: subject.id)).flatMap { $0 }.map { .角色($0) }
        case .anime, .manga, .lightNovel:
            value = await 作品聚合搜索.shared.详情([subject.id])[subject.id].map { .作品($0) }
        }
        if let value { 主题[key] = value }
        return value
    }
}

enum Today摘要文字 {
    static func 富文本(_ markdown: String) -> AttributedString {
        (try? AttributedString(
            markdown: markdown,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(markdown)
    }
}
