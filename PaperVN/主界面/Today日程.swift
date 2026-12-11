import Combine
import SwiftUI

// MARK: - 播出表数据

extension View {
    func Today日程卡片() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .平台卡片容器(
                background: Color.平台次级分组背景,
                stroke: .clear,
                cornerRadius: Today日程格式.卡片圆角,
                lightModeShadowOpacity: 0,
                shadowRadius: 10,
                shadowY: 0
            )
    }

    fileprivate func Today日程占位() -> some View {
        frame(maxWidth: .infinity, minHeight: 180)
            .background(
                Color.平台次级分组背景,
                in: RoundedRectangle(cornerRadius: Today日程格式.卡片圆角, style: .continuous)
            )
    }

    /// 横向书架画到页面边缘外，左右各留出与页面相同的 20pt 边距。
    fileprivate func Today日程书架() -> some View {
        modifier(Today日程书架修饰())
    }
}

extension View {
    /// 按书架宽度排出海报，高度跟随宽度。
    func Today书架海报尺寸() -> some View {
        Color.clear
            .aspectRatio(Today海报.宽度 / Today海报.高度, contentMode: .fit)
            .containerRelativeFrame(.horizontal) { length, _ in
                Today海报.书架宽度(容器: length)
            }
            .overlay { self }
    }
}

extension View {
    /// 海报下半部分渐暗，文字写在渐暗的部分里（白字、深色外观的次要文字）。
    func Today海报信息<Info: View>(@ViewBuilder _ info: () -> Info) -> some View {
        overlay {
            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0), location: 0.4),
                    .init(color: .black.opacity(0.35), location: 0.65),
                    .init(color: .black.opacity(0.82), location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
        .overlay(alignment: .bottomLeading) {
            VStack(alignment: .leading, spacing: 2) {
                info()
            }
            .foregroundStyle(.white)
            .environment(\.colorScheme, .dark)
            .padding(10)
            .allowsHitTesting(false)
        }
    }
}

// MARK: - 今日更新

/// 今日更新的卡片。没有的时候整块不显示。
struct Today今日更新栏目: View {
    let usesWideLayout: Bool
    let zoom: Namespace.ID

    @ObservedObject private var schedule = Today放送表模型.shared
    @ObservedObject private var library = 本地资料库.shared
    @ObservedObject private var senkou = PaperVNSenkou中心.shared

    var body: some View {
        let items = Today今日更新条目.今天(
            资料库: library.条目,
            放送表: schedule,
            动画: !senkou.隐藏延迟免费功能,
            视觉小说: true
        )
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text("今日更新")
                    .font(.title2.weight(.bold))
                Today今日更新列表(items: items, usesWideLayout: usesWideLayout, zoom: zoom)
            }
            .accessibilityIdentifier("today.updates")
        }
    }
}

/// 今日更新的行，放在一张卡片里。Today页面和简报的“不要忘了…”共用。
struct Today今日更新列表: View {
    let items: [Today今日更新条目]
    let usesWideLayout: Bool

    @EnvironmentObject private var auth: 用户登录
    /// 页面的转场命名空间：每个卡片自己建的命名空间系统找不到来源，会从屏幕中间放大。
    let zoom: Namespace.ID

    @AppStorage(App设置键.preferredTitleLang) private var preferredTitleLang: 标题语言 = .original
    @AppStorage(App设置键.fallbackTitleLang) private var fallbackTitleLang: 标题语言 = .original
    @AppStorage(App设置键.allowUnofficialTitles) private var allowUnofficialTitles = false
    @AppStorage(App设置键.contentFilterEnabled) private var contentFilterEnabled = false
    @AppStorage(App设置键.sexualThreshold) private var sexualThreshold: Double = 0.8
    @AppStorage(App设置键.violenceThreshold) private var violenceThreshold: Double = 1
    @AppStorage(App设置键.filterMode) private var filterMode: 内容过滤模式 = .both
    @AppStorage(App设置键.contentRestrictionMethod) private var contentRestrictionMethod: 内容限制方式 = .blurred

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                row(item)
                    .padding(usesWideLayout ? 12 : 14)

                if index < items.count - 1 {
                    Divider()
                        .padding(.leading, 90)
                }
            }
        }
        .Today日程卡片()
    }

    @ViewBuilder
    private func row(_ item: Today今日更新条目) -> some View {
        switch item {
        case let .放送(airing, entry):
            Senkou导航链接(zoomSourceID: "today-\(item.id)", in: zoom) {
                作品详情(目标: airing.作品.详情目标)
                    .navigationTransition(.zoom(sourceID: "today-\(item.id)", in: zoom))
            } label: {
                Today日程封面行(
                    封面: URL(string: airing.作品.封面 ?? entry.封面地址 ?? ""),
                    标题: 标题工具.获取主标题(
                        titles: airing.作品.多语言标题,
                        defaultTitle: airing.作品.标题,
                        偏好: preferredTitleLang,
                        回退: fallbackTitleLang,
                        允许非官方: allowUnofficialTitles
                    ),
                    isRestricted: false,
                    restrictionMethod: contentRestrictionMethod
                ) {
                    探索元数据(systemImage: 作品类型.anime.symbolName, text: Today日程格式.话数(airing.话数))
                    探索元数据(systemImage: "clock", text: Today日程格式.时间(airing.放送时间))
                } 附注: {
                    if let status = entry.状态 {
                        Text(status.localizedTitle(for: .anime))
                    }
                }
                .matchedTransitionSource(id: "today-\(item.id)", in: zoom)
            }
            .buttonStyle(.plain)
        case let .发售(entry):
            let vn = entry.vndb?.vn
            NavigationLink {
                视觉小说详情(
                    vnID: entry.vndb?.id ?? entry.平台ID[.vndb] ?? "",
                    auth: auth,
                    initialTitle: entry.标题,
                    initialTitles: vn?.titles ?? entry.多语言标题,
                    initialImageURL: vn?.image?.url ?? entry.封面地址,
                    initialImageSexual: vn?.image?.sexual,
                    initialImageViolence: vn?.image?.violence,
                    initialImageDimensions: vn?.image?.dims
                )
                .navigationTransition(.zoom(sourceID: "today-\(item.id)", in: zoom))
            } label: {
                Today日程封面行(
                    封面: URL(string: vn?.image?.url ?? entry.封面地址 ?? ""),
                    标题: 标题工具.获取主标题(
                        titles: vn?.titles ?? entry.多语言标题,
                        defaultTitle: entry.标题,
                        偏好: preferredTitleLang,
                        回退: fallbackTitleLang,
                        允许非官方: allowUnofficialTitles
                    ),
                    isRestricted: 内容安全限制判定.图片需要限制(
                        sexual: vn?.image?.sexual,
                        violence: vn?.image?.violence,
                        enabled: contentFilterEnabled,
                        sexualThreshold: sexualThreshold,
                        violenceThreshold: violenceThreshold,
                        mode: filterMode
                    ),
                    restrictionMethod: contentRestrictionMethod
                ) {
                    探索元数据(systemImage: 作品类型.visualNovel.symbolName, text: 作品类型.visualNovel.localizedTitle)
                    探索元数据(systemImage: "calendar", text: String(localized: "今天发售"))
                } 附注: {
                    if let status = entry.状态 {
                        Text(status.localizedTitle(for: .visualNovel))
                    }
                }
                .matchedTransitionSource(id: "today-\(item.id)", in: zoom)
            }
            .buttonStyle(.plain)
        }
    }
}

/// 今日更新的一行：封面、标题、元数据，下面是资料库状态。排版与“为你推荐”的行一致。
private struct Today日程封面行<Metadata: View, Note: View>: View {
    let 封面: URL?
    let 标题: 标题工具.标题结果
    let isRestricted: Bool
    let restrictionMethod: 内容限制方式
    @ViewBuilder let 元数据: Metadata
    @ViewBuilder let 附注: Note

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        let cornerRadius = 列表封面布局.圆角(horizontalSizeClass: horizontalSizeClass)
        HStack(alignment: .center, spacing: 12) {
            Today异步图片(url: 封面, maximumPixelSize: 1_200)
                .frame(width: 列表封面布局.宽度, height: 列表封面布局.高度)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .应用不安全内容限制(isRestricted, method: restrictionMethod, blurRadius: 16)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                多语言列表文本(
                    标题,
                    层级: .主标题,
                    日文字体名称: "HiraginoSans-W5",
                    系统字体粗细: 标题.languageCode == 标题语言.chinese.langCode ? .medium : nil,
                    语言来源已知: 标题.languageCode != nil
                )
                .lineLimit(2)

                HStack(spacing: 8) {
                    元数据
                }

                附注
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tint)
            }

            Spacer(minLength: 0)

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
                .frame(width: 20)
        }
        .contentShape(Rectangle())
    }
}

// MARK: - 播出表

/// 这一周的新番播出表：上面是星期，下面是当天的动画海报，按放送时间横向排开。没有标题。
/// 打开时停在今天下一部要播出的作品；资料库里的作品标出状态。
struct Today播出表栏目: View {
    let usesWideLayout: Bool
    let zoom: Namespace.ID

    @ObservedObject private var schedule = Today放送表模型.shared
    @ObservedObject private var library = 本地资料库.shared
    @State private var selectedDay: Int?
    @State private var scrolledID: Int?

    private var day: Int { selectedDay ?? Today放送表模型.今天序号() }

    var body: some View {
        let index = Today资料库动画索引(library.条目)
        let items = schedule.放送(第: day).filter { $0.默认显示 || index.查找($0) != nil }
        let isToday = day == Today放送表模型.今天序号()
        let now = Date()
        let nextID = isToday ? items.first(where: { $0.放送时间 > now })?.id : nil

        // 不显示标题：星期条本身就说明了这是播出表
        VStack(alignment: .leading, spacing: 14) {
            if !schedule.放送.isEmpty {
                Today星期条(selection: Binding(
                    get: { day },
                    set: { newValue in
                        withAnimation(.snappy(duration: 0.25)) { selectedDay = newValue }
                    }
                ))

                if items.isEmpty {
                    Text("这一天没有放送")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 120)
                } else {
                    ScrollView(.horizontal) {
                        LazyHStack(alignment: .top, spacing: 14) {
                            ForEach(items) { item in
                                Today放送海报(
                                    item: item,
                                    entry: index.查找(item),
                                    isNext: item.id == nextID
                                ,
                                    zoom: zoom)
                                .id(item.id)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollIndicators(.hidden)
                    .scrollTargetBehavior(.viewAligned)
                    .scrollPosition(id: $scrolledID, anchor: .leading)
                    .Today日程书架()
                    // 换一天时重新建立书架，回到最前面；今天停在下一部要播出的作品
                    .onAppear { scrolledID = nextID }
                    .id(day)
                }
            } else if let message = schedule.错误信息 {
                探索加载失败提示(message: message) {
                    Task { await schedule.载入(强制刷新: true) }
                }
                .padding(18)
                .Today日程占位()
            } else {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("正在加载放送表…")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .Today日程占位()
            }
        }
        .accessibilityIdentifier("today.airingSchedule")
    }
}

/// 一周七天的选择条，外观像分段控件。今天用强调色标出。
private struct Today星期条: View {
    @Binding var selection: Int

    @Environment(\.locale) private var locale
    @Namespace private var namespace

    var body: some View {
        let start = Today放送表模型.本周().start
        let today = Today放送表模型.今天序号()

        HStack(spacing: 2) {
            ForEach(0..<7, id: \.self) { index in
                let date = Today放送表模型.日期(index, 周开始: start)
                let isSelected = index == selection
                Button {
                    selection = index
                } label: {
                    VStack(spacing: 1) {
                        Text(date.formatted(.dateTime.weekday(.abbreviated).locale(locale)))
                            .font(.caption2.weight(.semibold))
                        Text(verbatim: String(Today放送表模型.日历.component(.day, from: date)))
                            .font(.subheadline.weight(.bold))
                            .monospacedDigit()
                    }
                    .foregroundStyle(
                        isSelected ? AnyShapeStyle(.white)
                            : index == today ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary)
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(.tint)
                                .matchedGeometryEffect(id: "selection", in: namespace)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(date.formatted(.dateTime.month().day().weekday(.wide).locale(locale)))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Color.平台次级分组背景, in: Capsule())
    }
}

/// 播出表里的一部动画：海报左上角是放送时间（下一部要播出的用强调色），下面是标题与第几话。
private struct Today放送海报: View {
    let item: Today放送
    let entry: 本地资料库条目?
    let isNext: Bool

    @AppStorage(App设置键.preferredTitleLang) private var preferredTitleLang: 标题语言 = .original
    @AppStorage(App设置键.fallbackTitleLang) private var fallbackTitleLang: 标题语言 = .original
    @AppStorage(App设置键.allowUnofficialTitles) private var allowUnofficialTitles = false
    /// 页面的转场命名空间：每个卡片自己建的命名空间系统找不到来源，会从屏幕中间放大。
    let zoom: Namespace.ID

    private var title: 标题工具.标题结果 {
        标题工具.获取主标题(
            titles: item.作品.多语言标题,
            defaultTitle: item.作品.标题,
            偏好: preferredTitleLang,
            回退: fallbackTitleLang,
            允许非官方: allowUnofficialTitles
        )
    }

    var body: some View {
        let aired = item.放送时间 <= Date()

        Senkou导航链接(zoomSourceID: "today-\(item.id)", in: zoom) {
            作品详情(目标: item.作品.详情目标)
                .navigationTransition(.zoom(sourceID: "today-\(item.id)", in: zoom))
        } label: {
            Today异步图片(url: URL(string: item.作品.封面 ?? ""), maximumPixelSize: 800)
                .Today书架海报尺寸()
                .Today海报信息 {
                    多语言列表文本(
                        title,
                        层级: .下属标题,
                        日文字体名称: "HiraginoSans-W6",
                        系统字体粗细: title.languageCode == 标题语言.chinese.langCode ? .semibold : .bold,
                        语言来源已知: title.languageCode != nil
                    )
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 6) {
                        Text(Today日程格式.话数(item.话数))
                            .opacity(0.8)
                        if let status = entry?.状态 {
                            Text(status.localizedTitle(for: .anime))
                                .fontWeight(.semibold)
                        }
                    }
                    .font(.caption2)
                    .lineLimit(1)
                }
                .overlay(alignment: .topLeading) {
                    Text(verbatim: Today日程格式.时间(item.放送时间))
                        .font(.caption.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(isNext ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background {
                            if isNext {
                                Capsule().fill(.tint)
                            } else {
                                Capsule().fill(.regularMaterial)
                            }
                        }
                        .padding(8)
                }
                .clipShape(RoundedRectangle(cornerRadius: Today海报.圆角, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: Today海报.圆角, style: .continuous)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
                }
                .opacity(aired ? 0.72 : 1)
                // 从海报放大进入详情页
                .matchedTransitionSource(id: "today-\(item.id)", in: zoom)
                .contentShape(RoundedRectangle(cornerRadius: Today海报.圆角, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 今日生日

/// 一个过生日的角色：竖版卡片铺满角色图片，下方渐暗，写着名字与所在作品。
/// 点按打开角色（VNDB）或作品（AniList）详情。宽度由外面决定。
struct Today生日角色单元: View {
    let character: Today生日角色

    @EnvironmentObject private var auth: 用户登录

    @AppStorage(App设置键.staffNameLang) private var staffNameLang: 制作人员语言 = .romaji
    @AppStorage(App设置键.preferredTitleLang) private var preferredTitleLang: 标题语言 = .original
    @AppStorage(App设置键.fallbackTitleLang) private var fallbackTitleLang: 标题语言 = .original
    @AppStorage(App设置键.allowUnofficialTitles) private var allowUnofficialTitles = false
    @AppStorage(App设置键.contentFilterEnabled) private var contentFilterEnabled = false
    @AppStorage(App设置键.sexualThreshold) private var sexualThreshold: Double = 0.8
    @AppStorage(App设置键.violenceThreshold) private var violenceThreshold: Double = 1
    @AppStorage(App设置键.filterMode) private var filterMode: 内容过滤模式 = .both
    @AppStorage(App设置键.contentRestrictionMethod) private var contentRestrictionMethod: 内容限制方式 = .blurred
    /// 页面的转场命名空间：每个卡片自己建的命名空间系统找不到来源，会从屏幕中间放大。
    let zoom: Namespace.ID

    private static let 圆角: CGFloat = Today海报.圆角

    var body: some View {
        Senkou导航链接(需要订阅: 是动画漫画, zoomSourceID: character.id, in: zoom) {
            destination
                .navigationTransition(.zoom(sourceID: character.id, in: zoom))
        } label: {
            card
                .matchedTransitionSource(id: character.id, in: zoom)
        }
        .buttonStyle(.plain)
    }

    private var card: some View {
        let name = 人物名称工具.显示名称(name: character.名字, original: character.原名, 偏好: staffNameLang)
        let isRestricted = 内容安全限制判定.图片需要限制(
            sexual: character.图片色情,
            violence: character.图片暴力,
            enabled: contentFilterEnabled,
            sexualThreshold: sexualThreshold,
            violenceThreshold: violenceThreshold,
            mode: filterMode
        )
        // 宽度跟随所在的列，高度按海报比例
        return Color.clear
            .aspectRatio(Today海报.宽度 / Today海报.高度, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay {
                Today异步图片(url: URL(string: character.图片 ?? ""), maximumPixelSize: 600)
                    .应用不安全内容限制(isRestricted, method: contentRestrictionMethod, blurRadius: 16)
            }
            .overlay {
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0), location: 0.4),
                        .init(color: .black.opacity(0.35), location: 0.65),
                        .init(color: .black.opacity(0.82), location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    多语言列表文本(
                        文本: name,
                        isJapanese: staffNameLang == .original,
                        层级: .下属标题,
                        日文字体名称: "HiraginoSans-W6",
                        系统字体粗细: .bold,
                        语言来源已知: false,
                        // 罗马字名字要能在空格处换行
                        空格视为日语: staffNameLang == .original
                    )
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                    if let work = workTitle {
                        Text(verbatim: work)
                            .font(.caption2)
                            .opacity(0.8)
                            .lineLimit(1)
                    }
                }
                .foregroundStyle(.white)
                .padding(10)
            }
            .clipShape(RoundedRectangle(cornerRadius: Self.圆角, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Self.圆角, style: .continuous)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
            }
            .contentShape(RoundedRectangle(cornerRadius: Self.圆角, style: .continuous))
            .accessibilityElement(children: .combine)
    }

    private var workTitle: String? {
        switch character.来源 {
        case let .视觉小说(item):
            guard let vn = item.visualNovels?.first(where: { ($0.spoiler ?? 0) == 0 }) ?? item.visualNovels?.first else {
                return nil
            }
            let titles = vn.titles?.map {
                用户多语言标题(lang: $0.lang, title: $0.title, latin: $0.latin, official: $0.official ?? false, main: $0.main ?? false)
            }
            return 标题工具.获取主标题(
                titles: titles,
                defaultTitle: vn.title,
                偏好: preferredTitleLang,
                回退: fallbackTitleLang,
                允许非官方: allowUnofficialTitles
            ).text
        case let .作品(work):
            return 标题工具.获取主标题(
                titles: work.多语言标题,
                defaultTitle: work.标题,
                偏好: preferredTitleLang,
                回退: fallbackTitleLang,
                允许非官方: allowUnofficialTitles
            ).text
        }
    }

    private var 是动画漫画: Bool {
        if case .作品 = character.来源 { true } else { false }
    }

    @ViewBuilder
    private var destination: some View {
        switch character.来源 {
        case let .视觉小说(item):
            角色详情(
                characterID: item.id,
                auth: auth,
                initialName: item.name,
                initialOriginal: item.original,
                initialAliases: item.aliases
            )
        case let .作品(work):
            作品详情(目标: work.详情目标)
        }
    }
}

/// iPad 的 Today 铺到悬浮 Sidebar 下面时（横向书架前导延伸 > 0），书架再往左延伸到 Sidebar 下面，
/// 海报滑到屏幕左边缘才被卸载，不会在留白边缘突然消失。
private struct Today日程书架修饰: ViewModifier {
    @Environment(\.横向书架前导延伸) private var 前导延伸

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, -20)
            .padding(.leading, -前导延伸)
            .contentMargins(.leading, 20 + 前导延伸, for: .scrollContent)
            .contentMargins(.trailing, 20, for: .scrollContent)
            .scrollClipDisabled()
    }
}
