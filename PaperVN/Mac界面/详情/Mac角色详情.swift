import SwiftUI

/// 角色详情，照 iPad 常规宽度的沉浸角色详情：
/// 角色图片画成 420 高的头图（紧凑渐变方案），身份卡片与简介两栏压住头图底部 110，
/// 下面是特征胶囊（和视觉小说的标签相同：提亮材质单行胶囊，最多两行，最后是“更多”）；再往下是“声优”“登场作品”和声优的“活动”。
/// 文字颜色按图片取样（与 iOS 共用，布局 .character）；剧透与色情特征、图片的内容安全规则与 iOS 相同。
struct Mac角色详情: View {
    let 入口: Mac角色入口

    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var 封面 = Mac沉浸封面()
    @StateObject private var 解除确认 = 模糊解除确认器()
    @StateObject private var 活动 = PaperVN活动视图模型()
    @作品列表标题偏好读取 private var 标题偏好
    @Mac内容安全设置读取 private var 安全
    @AppStorage(App设置键.spoilerTagBlurLevel) private var spoilerTagBlurLevel = 剧透标签模糊设置.majorOnly.rawValue
    @AppStorage(App设置键.descriptionTranslationLanguage) private var 翻译语言: 简介翻译语言 = .simplifiedChinese
    @AppStorage(VNDB简介翻译模式.设置键) private var 翻译模式: VNDB简介翻译模式 = .openSourceFetch
    @AppStorage(App设置键.staffNameLang) private var nameLanguage: 制作人员语言 = .romaji
    @AppStorage(沉浸详情外观.设置键) private var 已存外观: 沉浸详情外观 = .clear
    @AppStorage(活动地区偏好.设置键) private var 活动地区 = 活动地区偏好.默认值

    @State private var detail: 角色详细信息?
    @State private var 正在载入 = false
    @State private var 错误: String?
    @State private var 译文: String?
    @State private var 已解除特征: Set<String> = []
    @State private var 图片已解除 = false
    @State private var 取样框: [String: CGRect] = [:]
    @State private var 取样结果: [String: 沉浸玻璃文字取样结果] = [:]
    @State private var 安全区框 = CGRect.zero
    @State private var 显示完整简介 = false
    @State private var 简介被截断 = false
    @State private var 显示全部特征 = false

    /// iPad 常规宽度的排版常数（角色详情.swift）
    private enum 布局 {
        static let 头图高度: CGFloat = 420
        static let 渐隐延伸: CGFloat = 72
        static let 重叠: CGFloat = 110
        static let 页面边距: CGFloat = 24
    }

    private var 名字: String { detail?.name ?? 入口.名字 ?? "" }
    private var 原名: String? { detail?.original ?? 入口.原名 }
    private var 显示名称: String { 人物名称工具.显示名称(name: 名字, original: 原名, 偏好: nameLanguage) }
    /// 显示原名时，原名已经有了（详情读完，或者打开页面的列表带着）才显示名字，免得先显示罗马字再换掉
    private var 名字已确定: Bool { detail != nil || 入口.原名 != nil || nameLanguage != .original }
    private var 外观: 沉浸详情外观 { 已存外观.平台生效值 }
    private var 图片: 角色图片? { detail?.image ?? 入口.图片 }
    private var 图片地址: URL? { 图片?.url.flatMap(URL.init(string:)) }
    private var 图片需要限制: Bool { 安全.图片需要限制(sexual: 图片?.sexual, violence: 图片?.violence) }
    private var 图片隐藏: Bool { 图片需要限制 && 安全.method == .hidden }
    private var 图片模糊: Bool { 图片需要限制 && !图片隐藏 && !图片已解除 }
    private var 剧透设置: 剧透标签模糊设置 { 剧透标签模糊设置(rawValue: spoilerTagBlurLevel) ?? .majorOnly }
    private var 有简介: Bool { detail?.cleanDescription?.isEmpty == false }

    /// 同一位声优只列一次（与 iOS 相同）
    private var 声优: [视觉小说声优关系] {
        var seen = Set<String>()
        return 入口.声优.filter { seen.insert($0.staff.id).inserted }
    }

    // MARK: 特征（与 iOS 相同的隐藏、模糊规则）

    private func 隐藏特征(_ trait: 角色特征) -> Bool {
        安全.色情特征需要限制(trait.sexual) && 安全.method == .hidden
    }

    private func 模糊特征(_ trait: 角色特征) -> Bool {
        guard !隐藏特征(trait), !已解除特征.contains(trait.id) else { return false }
        let spoiler = 剧透设置.shouldBlur(spoilerLevel: trait.spoiler)
        let adult = 安全.色情特征需要限制(trait.sexual) && 安全.method == .blurred
        return spoiler || adult
    }

    private var 可见特征: [角色特征] { (detail?.traits ?? []).filter { !隐藏特征($0) } }

    private func 文字样式(_ key: String) -> 沉浸详情文字样式 {
        沉浸详情文字样式(appearance: 外观, sample: 取样结果[key], fallbackColorScheme: colorScheme)
    }

    /// 没有图片时“透明”玻璃加系统色调（与 iOS 相同）
    private var 系统色调: Color? {
        guard 外观 == .clear, 图片地址 == nil || 图片隐藏 else { return nil }
        return colorScheme == .dark ? .black : .white
    }

    /// 图片延伸到信息区下方的长度（iPad：有特征 284，只有简介 164）
    private var 信息区延伸: CGFloat {
        guard 图片地址 != nil, 有简介 || !可见特征.isEmpty else { return 0 }
        return 可见特征.isEmpty ? 164 : 284
    }

    private var 渐变: 沉浸封面渐变方案 { 信息区延伸 > 0 ? .紧凑延伸(有侧边栏: false) : .紧凑标准 }

    // MARK: 页面

    var body: some View {
        Group {
            if detail == nil, 错误 != nil, 入口.名字 == nil {
                Mac载入视图(正在载入: 正在载入, 错误: 错误, 重试: { Task { await 载入(强制: true) } }) { EmptyView() }
            } else {
                ZStack { 沉浸页面 }
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { 安全区框 = $0 }
            }
        }
        .navigationTitle(显示名称)
        .toolbar(removing: .title)
        .task(id: 入口.id) { await 载入(强制: false) }
        .task(id: 图片地址) { await 封面.载入(图片隐藏 ? nil : 图片地址) }
        .task(id: "\(入口.id)|\(翻译语言.rawValue)|\(翻译模式.rawValue)") {
            guard 翻译语言.需要翻译 else {
                译文 = nil
                return
            }
            译文 = await VNDB简介人工翻译.译文(for: 入口.id, type: .character, language: 翻译语言, mode: 翻译模式)
        }
        .task(id: "events|\(活动声优.joined(separator: "|"))|\(活动相关词.joined(separator: "|"))|\(活动地区)") {
            guard !活动声优.isEmpty else { return }
            await 活动.load(actorNames: 活动声优, relatedTerms: 活动相关词)
        }
        .sheet(isPresented: $显示完整简介) {
            Mac完整简介(标题: 显示名称, text: 简介预览文本处理.外部显示文本(显示的简介))
        }
        .navigationDestination(isPresented: $显示全部特征) {
            Mac全部特征(特征: 可见特征, 模糊: 模糊特征, 来源名称: 显示名称)
        }
    }

    private var 沉浸页面: some View {
        GeometryReader { proxy in
            // 整页铺到悬浮 Sidebar 下面：图片和底图画到 Sidebar 底下，卡片按安全区留白避开它
            let width = proxy.size.width
            let 整页 = proxy.frame(in: .global)
            let 左留白 = max(0, 安全区框.minX - 整页.minX)
            let 右留白 = max(0, 整页.maxX - 安全区框.maxX)
            let 图层高度 = 布局.头图高度 + 布局.渐隐延伸 + 信息区延伸
            ZStack(alignment: .top) {
                Mac沉浸背景(
                    图片: 图片隐藏 ? nil : 封面.图片,
                    源图: 图片隐藏 ? nil : 封面.源图,
                    图片键: 图片隐藏 ? nil : 封面.图片键
                )

                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        ZStack(alignment: .top) {
                            Color.clear
                                .frame(height: 1)
                                .overlay(alignment: .top) {
                                    if 图片地址 != nil {
                                        Mac沉浸封面图层(
                                            图片: 封面.图片, 源图: 封面.源图, 图片键: 封面.图片键,
                                            宽高比: nil,
                                            宽度: width, 高度: 图层高度, 过渡起点: 0,
                                            限制: 图片模糊, 隐藏: 图片隐藏, 渐变: 渐变
                                        )
                                    } else if detail != nil {
                                        ContentUnavailableView("无角色图像", systemImage: "person.crop.rectangle")
                                            .frame(width: width, height: 布局.头图高度)
                                    }
                                }
                            图片解除区域
                                .frame(height: 布局.头图高度)
                            主要信息
                                .padding(.leading, 布局.页面边距 + 左留白)
                                .padding(.trailing, 布局.页面边距 + 右留白)
                                .padding(.top, 布局.头图高度 + 24 - 布局.重叠)
                        }
                        .frame(maxWidth: .infinity, minHeight: 布局.头图高度, alignment: .top)
                        .coordinateSpace(name: "Mac沉浸封面")
                        .onPreferenceChange(Mac沉浸取样框Key.self) { frames in
                            取样框 = frames.mapValues { $0.integral }
                        }

                        下方内容(左: 左留白, 右: 右留白)
                            .environment(\.Mac书架外延, EdgeInsets(top: 0, leading: 布局.页面边距 + 左留白, bottom: 0, trailing: 布局.页面边距 + 右留白))
                    }
                    .padding(.bottom, 32)
                }
                .scrollEdgeEffectStyle(.soft, for: .top)
                .ignoresSafeArea(.container, edges: .horizontal)
            }
            .task(id: 取样请求(width: width, 图层高度: 图层高度, 视口: proxy.size)) {
                await 取样(width: width, 图层高度: 图层高度, 视口: proxy.size)
            }
        }
        .ignoresSafeArea(.container, edges: [.top, .horizontal])
        .overlay(alignment: .bottom) {
            if 解除确认.isPromptVisible {
                Label("再次点按以解除模糊", systemImage: "hand.tap")
                    .font(.callout.weight(.medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .glassEffect(.regular, in: Capsule())
                    .padding(.bottom, 18)
                    .transition(.opacity)
            }
        }
        .onDisappear { 解除确认.cancel() }
    }

    /// 模糊的图片连续点按两次显示（露骨图片只有在网站上开启敏感内容后才能这样显示）
    @ViewBuilder
    private var 图片解除区域: some View {
        if 图片模糊, 安全.method == .blurred, 安全.允许手动解除(sexual: 图片?.sexual) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    解除确认.request(id: "character-image") {
                        withAnimation(.easeInOut(duration: 0.28)) { 图片已解除 = true }
                    }
                }
                .accessibilityLabel("连按两次以解除模糊")
        }
    }

    // MARK: 主要信息：身份与简介等高两栏，下面是特征

    private var 主要信息: some View {
        VStack(alignment: .leading, spacing: 沉浸详情布局.主要信息间距) {
            HStack(alignment: .top, spacing: 16) {
                身份卡片(填满高度: 有简介 || detail == nil)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                if 有简介 || detail == nil {
                    简介卡片
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            if !可见特征.isEmpty { 特征 }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func 身份卡片(填满高度: Bool) -> some View {
        let titleStyle = 文字样式("metadata.title")
        let style = 文字样式("metadata")
        return VStack(alignment: .leading, spacing: 填满高度 ? 0 : 9) {
            VStack(alignment: .leading, spacing: 4) {
                Text(标题工具.生成富文本(
                    文本: 显示名称,
                    isJapanese: nameLanguage == .original,
                    基础大小: 22,
                    是粗体: true,
                    日文字体名称: "HiraginoSans-W6",
                    系统字体粗细: .bold,
                    语言来源已知: false,
                    空格视为日语: true
                ))
                .lineLimit(2)
                .textSelection(.enabled)
                .Mac沉浸文字(titleStyle.primary, titleStyle)

                if let secondary = 人物名称工具.备用名称(name: 名字, original: 原名, 偏好: nameLanguage) {
                    Text(标题工具.生成富文本(
                        文本: secondary,
                        isJapanese: nameLanguage != .original,
                        基础大小: 15,
                        语言来源已知: false,
                        空格视为日语: true
                    ))
                    .fontWeight(.regular)
                    .lineLimit(1)
                    .textSelection(.enabled)
                    .Mac沉浸文字(titleStyle.secondary, titleStyle)
                }
            }
            .opacity(名字已确定 ? 1 : 0)
            .animation(.easeOut(duration: 0.2), value: 名字已确定)
            .Mac沉浸取样框("metadata.title")
            .frame(maxWidth: .infinity, alignment: .leading)

            if 填满高度 { Spacer(minLength: 9) }

            if let detail {
                资料(detail)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxHeight: 填满高度 ? .infinity : nil, alignment: .topLeading)
        .Mac沉浸玻璃背景(外观, sample: style.sample, fallbackTint: 系统色调, in: Mac圆角.卡片形状)
        .Mac沉浸取样框("metadata")
    }

    private func 资料(_ detail: 角色详细信息) -> some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: 6),
                GridItem(.flexible(), spacing: 6),
                GridItem(.flexible(), spacing: 6),
                GridItem(.flexible()),
            ],
            alignment: .leading,
            spacing: 7
        ) {
            if let age = detail.age {
                资料项("metadata.age", "birthday.cake", "年龄", String(localized: "\(age)岁"))
            }
            if let birthday = 生日文本(detail.birthday) {
                资料项("metadata.birthday", "calendar", "生日", birthday)
            }
            if 取值(detail.sex) != nil || 取值(detail.gender) != nil {
                资料项("metadata.gender", "person.crop.circle", "性别", 性别文本(detail))
            }
            if let blood = detail.blood_type {
                资料项("metadata.bloodType", "drop", "血型", String(format: String(localized: "%@型"), locale: .current, arguments: [blood.uppercased()]))
            }
            if let height = detail.height {
                资料项("metadata.height", "ruler", "身高", 厘米(height))
            }
            if let weight = detail.weight {
                资料项("metadata.weight", "scalemass", "体重", String(format: String(localized: "%lldkg"), locale: .current, arguments: [Int64(weight)]))
            }
            if let bust = detail.bust {
                资料项("metadata.bust", "circle.lefthalf.filled", "胸围", 厘米(bust))
            }
            if let waist = detail.waist {
                资料项("metadata.waist", "circle.lefthalf.filled", "腰围", 厘米(waist))
            }
            if let hips = detail.hips {
                资料项("metadata.hips", "circle.lefthalf.filled", "臀围", 厘米(hips))
            }
            if let cup = detail.cup, !cup.isEmpty {
                资料项("metadata.cup", "circle.lefthalf.filled", "罩杯", cup)
            }
        }
    }

    private func 资料项(_ key: String, _ icon: String, _ title: LocalizedStringKey, _ text: String) -> some View {
        let style = 文字样式(key)
        return HStack(alignment: .top, spacing: 6) {
            Image(systemName: icon)
                .font(.caption)
                .Mac沉浸文字(style.secondary, style)
                .frame(width: 15, height: 17)
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.caption2.weight(.medium))
                    .Mac沉浸文字(style.tertiary, style)
                Text(verbatim: text)
                    .font(.subheadline.weight(.regular))
                    .lineLimit(2)
                    .Mac沉浸文字(style.primary, style)
            }
        }
        // 按文字实际占的宽度取样，不含格子里的空白
        .Mac沉浸取样框(key)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func 厘米(_ value: Int) -> String {
        String(format: String(localized: "%lldcm"), locale: .current, arguments: [Int64(value)])
    }

    /// 用闰年承载月日，2月29日也能生成日期
    private func 生日文本(_ birthday: [Int]?) -> String? {
        guard let birthday, birthday.count >= 2 else { return nil }
        let calendar = Calendar(identifier: .gregorian)
        guard let date = calendar.date(from: DateComponents(year: 2000, month: birthday[0], day: birthday[1])) else { return nil }
        return date.formatted(Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).month(.wide).day())
    }

    /// VNDB 的 sex、gender 是 [表面, 实际]，有实际值时用实际值
    private func 取值(_ values: [String?]?) -> String? {
        guard let values else { return nil }
        if values.indices.contains(1), let actual = values[1] { return actual }
        return values.first ?? nil
    }

    private func 性别文本(_ detail: 角色详细信息) -> String {
        switch (取值(detail.sex), 取值(detail.gender)) {
        case ("m", "m"): return String(localized: "男性")
        case ("f", "f"): return String(localized: "女性")
        case ("m", "f"): return "MtF"
        case ("f", "m"): return "FtM"
        case (_, let gender?):
            switch gender {
            case "m": return String(localized: "男性")
            case "f": return String(localized: "女性")
            case "o": return String(localized: "非二元")
            case "a": return String(localized: "不明确")
            default: return gender.uppercased()
            }
        case (let sex?, nil):
            switch sex {
            case "m": return String(localized: "男性")
            case "f": return String(localized: "女性")
            case "b": return String(localized: "双性")
            case "n": return String(localized: "无性")
            default: return sex.uppercased()
            }
        default: return String(localized: "未知")
        }
    }

    private var 显示的简介: String { 译文 ?? detail?.cleanDescription ?? "" }

    /// 与 iPad 相同：最多 7 行，被截断时点按打开完整简介
    private var 简介卡片: some View {
        let textStyle = 文字样式("description.text")
        return Group {
            if 有简介 {
                简介预览文本视图(text: 显示的简介, lineLimit: 7, onTruncationChange: { 简介被截断 = $0 })
                    .font(.body)
                    .fontWeight(.regular)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .Mac沉浸文字(textStyle.primary, textStyle)
                    .Mac沉浸取样框("description.text")
            } else {
                ProgressView().controlSize(.small)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .Mac沉浸玻璃背景(外观, sample: 取样结果["description"], fallbackTint: 系统色调, in: Mac圆角.卡片形状)
        .contentShape(Mac圆角.卡片形状)
        .onTapGesture {
            guard 有简介, 简介被截断 else { return }
            显示完整简介 = true
        }
        .Mac沉浸取样框("description")
    }

    // MARK: 特征胶囊

    private var 特征: some View {
        let traits = 可见特征
        let textStyle = 文字样式("traits")
        let shown = Array(traits.prefix(沉浸详情布局.常规内联标签上限))
        // 和视觉小说的标签相同：提亮材质的单行胶囊，最多两行，放不下时最后是“更多”
        return 沉浸标签两行(spacing: 8, forcePlaceMoreButton: traits.count > shown.count) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, trait in
                特征胶囊(trait, key: "traits.item.\(index)", 全部: traits)
            }
            Button { 显示全部特征 = true } label: {
                HStack(spacing: 6) {
                    Text("更多").font(.caption.weight(.semibold))
                    Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .Mac提亮材质背景(in: Capsule())
                .Mac沉浸文字(textStyle.capsule, textStyle)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("查看更多特征")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .Mac沉浸取样框("traits")
    }

    private func 特征胶囊(_ trait: 角色特征, key: String, 全部: [角色特征]) -> some View {
        let style = 文字样式(key)
        let blurred = 模糊特征(trait)
        // 和视觉小说的标签相同：单行（名称后面是所属的组），提亮材质背景，不用液态玻璃
        return HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(verbatim: VNDB特征人工翻译.界面译文(trait.name) ?? trait.name)
                .font(.caption.weight(.semibold))
            Text(verbatim: VNDB特征人工翻译.界面译文(trait.group_name) ?? trait.group_name)
                .font(.caption2)
                .opacity(0.72)
        }
        .lineLimit(1)
        .fixedSize()
        .Mac沉浸文字(style.capsule, style)
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .Mac提亮材质背景(in: Capsule())
        .Mac沉浸取样框(key)
        .blur(radius: blurred ? 5 : 0)
        .contentShape(Capsule())
        .onTapGesture {
            // 与 iOS 相同：连续点按两次显示所有特征；色情特征只有在网站上开启敏感内容后才能手动显示
            guard blurred, 内容安全限制判定.允许手动解除模糊(色情限制: 安全.色情特征需要限制(trait.sexual)) else { return }
            解除确认.request(id: "traits") {
                withAnimation(.easeInOut(duration: 0.22)) { 已解除特征.formUnion(全部.map(\.id)) }
            }
        }
    }

    // MARK: 下方内容：声优、登场作品、活动（与 iPad 相同，标题加内容，不放卡片）

    @ViewBuilder
    private func 下方内容(左 左边距: CGFloat, 右 右边距: CGFloat) -> some View {
        if !声优.isEmpty {
            分区("声优", 左: 左边距, 右: 右边距) {
                VStack(spacing: 0) {
                    ForEach(Array(声优.enumerated()), id: \.element.staff.id) { index, voice in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: "waveform")
                                .foregroundStyle(.secondary)
                                .frame(width: 22)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(标题工具.生成富文本(
                                    文本: 人物名称工具.显示名称(name: voice.staff.name, original: voice.staff.original, 偏好: nameLanguage),
                                    isJapanese: nameLanguage == .original,
                                    基础大小: 17,
                                    日文字体名称: "HiraginoSans-W4",
                                    系统字体粗细: .regular,
                                    语言来源已知: false,
                                    空格视为日语: true
                                ))
                                if let note = voice.note, !note.isEmpty {
                                    Text(verbatim: VNDB显示工具.声优语言名称(note))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        if index < 声优.count - 1 {
                            Divider().padding(.leading, 50)
                        }
                    }
                }
                .background(.regularMaterial, in: Mac圆角.卡片形状)
            }
        }

        if let vns = detail?.vns, !vns.isEmpty {
            // 与视觉小说详情相同：整块按页面边距和 Sidebar 留白排版，书架再自己延伸到窗口边缘（Sidebar 下面）
            VStack(alignment: .leading, spacing: 12) {
                Text("登场作品")
                    .font(.title2.weight(.bold))
                Mac横向书架(间距: 14) {
                    ForEach(去重(vns), id: \.id) { vn in
                        NavigationLink(value: Mac路由.视觉小说(.init(
                            id: vn.id, 标题: vn.title, 多语言标题: vn.titles,
                            封面: vn.image?.url, 封面色情: vn.image?.sexual, 封面暴力: vn.image?.violence
                        ))) {
                            登场作品卡片(vn)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 6)
            }
            .padding(.leading, 布局.页面边距 + 左边距)
            .padding(.trailing, 布局.页面边距 + 右边距)
        }

        if let 错误, detail == nil {
            Text(verbatim: 错误)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 布局.页面边距 + 左边距)
        }

        if !声优.isEmpty, !活动.events.isEmpty {
            Mac活动栏目(
                events: 活动.events,
                isLoading: 活动.isLoading,
                hasLoaded: 活动.hasLoaded,
                errorMessage: 活动.errorMessage,
                cardScene: .detail,
                液态玻璃外观: 外观,
                液态玻璃回退色调: 系统色调,
                hidesWhenEmpty: true,
                onRetry: { Task { await 活动.load(actorNames: 活动声优, relatedTerms: 活动相关词, forceRefresh: true) } }
            )
            .padding(.leading, 布局.页面边距 + 左边距)
            .padding(.trailing, 布局.页面边距 + 右边距)
            .transition(.opacity)
        }
    }

    private func 分区<Content: View>(_ title: LocalizedStringKey, 左: CGFloat, 右: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title2.weight(.bold))
            content()
        }
        .padding(.leading, 布局.页面边距 + 左)
        .padding(.trailing, 布局.页面边距 + 右)
    }

    private func 去重(_ vns: [角色视觉小说关系]) -> [角色视觉小说关系] {
        var seen = Set<String>()
        return vns.filter { seen.insert($0.id).inserted }
    }

    /// 与 iPad 相同的媒体卡片：图片铺满，底部渐变上是标题和角色身份
    private func 登场作品卡片(_ vn: 角色视觉小说关系) -> some View {
        Mac媒体卡片(
            图片: vn.image?.url ?? vn.image?.thumbnail, 色情: vn.image?.sexual, 暴力: vn.image?.violence,
            标题: Mac媒体卡片.作品标题(标题偏好.主标题(vn.titles, 默认: vn.title)),
            说明: vn.roleTitle
        )
    }

    // MARK: 活动

    private var 活动声优: [String] {
        声优.flatMap { [$0.staff.name, $0.staff.original].compactMap { $0 } }
    }

    private var 活动相关词: [String] {
        (detail?.vns ?? [])
            .flatMap { vn in [vn.title] + (vn.titles?.flatMap { [$0.title, $0.latin].compactMap { $0 } } ?? []) }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    // MARK: 取样与载入

    private func 取样请求(width: CGFloat, 图层高度: CGFloat, 视口: CGSize) -> 沉浸封面文字取样请求? {
        guard 封面.可以取样, let url = 封面.url, !图片隐藏, width > 0 else { return nil }
        return 沉浸封面文字取样请求(
            url: url,
            layout: .character,
            background: colorScheme == .dark ? .dark : .light,
            gradient: 渐变,
            itemCounts: ["traits": min(可见特征.count, 沉浸详情布局.常规内联标签上限)],
            geometry: 沉浸封面文字取样几何(
                imageSize: CGSize(width: width, height: 图层高度),
                regions: 取样框,
                viewportSize: 视口,
                contentOffsetY: -60
            )
        )
    }

    private func 取样(width: CGFloat, 图层高度: CGFloat, 视口: CGSize) async {
        guard let request = 取样请求(width: width, 图层高度: 图层高度, 视口: 视口) else {
            if 图片隐藏 || 图片地址 == nil { 取样结果 = [:] }
            return
        }
        // 排版稳定后再取样
        try? await Task.sleep(for: .milliseconds(120))
        guard !Task.isCancelled else { return }
        let results = await 沉浸封面文字分析缓存.shared.textSamplesAsync(for: request)
        guard !Task.isCancelled, !results.isEmpty else { return }
        withAnimation(.easeInOut(duration: 0.28)) { 取样结果 = results }
    }

    private func 载入(强制: Bool) async {
        if detail == nil { detail = VNDB服务.shared.loadCachedCharacterDetail(characterID: 入口.id) }
        guard 强制 || detail == nil else { return }
        正在载入 = true
        错误 = nil
        defer { 正在载入 = false }
        do {
            detail = try await 探索自动重试 { try await VNDB服务.shared.fetchCharacterDetail(characterID: 入口.id, forceRefresh: 强制) }
        } catch is CancellationError {
        } catch {
            if detail == nil { 错误 = error.localizedDescription }
        }
    }
}

/// 更多特征（与 iOS 的“更多特征页面”相同：推入新页面，按分组列出）
private struct Mac全部特征: View {
    let 特征: [角色特征]
    let 模糊: (角色特征) -> Bool
    let 来源名称: String

    var body: some View {
        let groups = Dictionary(grouping: 特征, by: \.group_name).sorted { $0.key < $1.key }
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                ForEach(groups, id: \.key) { group, items in
                    VStack(alignment: .leading, spacing: 10) {
                        Text(verbatim: VNDB特征人工翻译.界面译文(group) ?? group)
                            .font(.title3.weight(.semibold))
                        Mac流式布局(间距: 8, 行距: 8) {
                            ForEach(items, id: \.id) { trait in
                                Mac标签胶囊(text: VNDB特征人工翻译.界面译文(trait.name) ?? trait.name, 模糊: 模糊(trait))
                            }
                        }
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("特征")
        .navigationSubtitle(来源名称)
    }
}

