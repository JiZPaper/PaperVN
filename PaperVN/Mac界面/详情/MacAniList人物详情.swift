import SwiftUI

/// 动画、漫画与轻小说的角色、制作人员与动画公司（AniList）。与 iOS 相同要 PaperVN Senkou。
struct MacAniList人物详情门控: View {
    let 人物: AniList人物
    @ObservedObject private var senkou = PaperVNSenkou中心.shared

    var body: some View {
        if senkou.已解锁 {
            MacAniList人物详情(人物: 人物)
        } else if senkou.已确认 {
            MacSenkou订阅页面()
                .navigationTitle(人物.名字)
        } else {
            ProgressView().controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .task { _ = await senkou.确认解锁() }
        }
    }
}

/// 照 iPad 常规宽度的 AniList人物详情：图片画成 420 高的头图，身份卡片与简介两栏压住头图底部 110，
/// 有简介时图片再延伸 120 渐隐到简介下面；文字颜色按图片取样（与 iOS 共用，布局 .visualNovel）。
/// 下面是声优（角色）或配音的角色（制作人员），以及出场作品、参与作品或主要作品（动画公司）。
/// 动画公司没有自己的图片，头图用最热门作品的封面。
struct MacAniList人物详情: View {
    let 人物: AniList人物

    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var 封面 = Mac沉浸封面()
    @作品列表标题偏好读取 private var 标题偏好
    @AppStorage(App设置键.staffNameLang) private var nameLanguage: 制作人员语言 = .romaji
    @AppStorage(沉浸详情外观.设置键) private var 已存外观: 沉浸详情外观 = .clear

    @State private var 详情: AniList人物服务.详情?
    @State private var 正在载入 = false
    @State private var 错误: String?
    @State private var 取样框: [String: CGRect] = [:]
    @State private var 取样结果: [String: 沉浸玻璃文字取样结果] = [:]
    @State private var 安全区框 = CGRect.zero
    @State private var 显示完整简介 = false
    @State private var 简介被截断 = false

    init(人物: AniList人物) {
        self.人物 = 人物
        _详情 = State(initialValue: AniList人物服务.已缓存详情(人物: 人物))
    }

    /// iPad 常规宽度的排版常数（AniList人物详情.swift）
    private enum 布局 {
        static let 头图高度: CGFloat = 420
        static let 渐隐延伸: CGFloat = 72
        static let 重叠: CGFloat = 110
        static let 简介延伸: CGFloat = 120
        static let 页面边距: CGFloat = 24
    }

    private var 外观: 沉浸详情外观 { 已存外观.平台生效值 }
    private var 名字: String { 详情?.名字 ?? 人物.名字 }
    private var 原名: String? { 详情?.原名 ?? 人物.原名 }
    private var 显示名称: String { 人物名称工具.显示名称(name: 名字, original: 原名, 偏好: nameLanguage) }
    private var 有简介: Bool { 详情?.简介?.isEmpty == false }
    /// 简介卡片：有简介，或者还没载入完（动画公司没有简介）
    private var 显示简介卡片: Bool { 有简介 || (详情 == nil && 人物.种类 != .会社) }

    private var 图片地址: URL? {
        let candidates = 人物.种类 == .会社
            ? [详情?.作品.first?.作品.封面, 人物.作品?.封面]
            : [详情?.图片, 人物.图片]
        return candidates.lazy.compactMap { value -> URL? in
            guard let value, let url = URL(string: value),
                  let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https", url.host != nil
            else { return nil }
            return url
        }.first
    }

    /// 图片延伸到简介下方的长度（与 iPad 相同：有简介或还没载入完时延伸）
    private var 信息区延伸: CGFloat {
        guard 图片地址 != nil, 详情 == nil || 有简介 else { return 0 }
        return 布局.简介延伸
    }

    private var 图层高度: CGFloat { 布局.头图高度 + 布局.渐隐延伸 + 信息区延伸 }
    /// 信息卡片在图层里开始的位置，常规渐变从这里开始过渡
    private var 过渡起点: CGFloat { (布局.头图高度 + 24 - 布局.重叠) / 图层高度 }

    private func 文字样式(_ key: String) -> 沉浸详情文字样式 {
        沉浸详情文字样式(appearance: 外观, sample: 取样结果[key], fallbackColorScheme: colorScheme)
    }

    /// 没有图片时“透明”玻璃加系统色调（与 iOS 相同）
    private var 系统色调: Color? {
        guard 外观 == .clear, 图片地址 == nil else { return nil }
        return colorScheme == .dark ? .black : .white
    }

    // MARK: 页面

    var body: some View {
        ZStack { 沉浸页面 }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { 安全区框 = $0 }
            .navigationTitle(显示名称)
            .toolbar(removing: .title)
            .task(id: 人物.id) { await 载入() }
            .task(id: 图片地址) { await 封面.载入(图片地址) }
            .sheet(isPresented: $显示完整简介) {
                Mac完整简介(标题: 显示名称, text: 详情?.简介 ?? "")
            }
    }

    private var 沉浸页面: some View {
        GeometryReader { proxy in
            // 整页铺到悬浮 Sidebar 下面：图片和底图画到 Sidebar 底下，卡片按安全区留白避开它
            let width = proxy.size.width
            let 整页 = proxy.frame(in: .global)
            let 左留白 = max(0, 安全区框.minX - 整页.minX)
            let 右留白 = max(0, 整页.maxX - 安全区框.maxX)
            ZStack(alignment: .top) {
                Mac沉浸背景(图片: 封面.图片, 源图: 封面.源图, 图片键: 封面.图片键)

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
                                            宽度: width, 高度: 图层高度, 过渡起点: 过渡起点,
                                            渐变: 信息区延伸 > 0 ? nil : .紧凑标准
                                        )
                                    } else if 详情 != nil {
                                        ContentUnavailableView("无图像", systemImage: "photo")
                                            .frame(width: width, height: 布局.头图高度)
                                    }
                                }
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
            .task(id: 取样请求(width: width, 视口: proxy.size)) {
                await 取样(width: width, 视口: proxy.size)
            }
        }
        .ignoresSafeArea(.container, edges: [.top, .horizontal])
    }

    // MARK: 主要信息：身份与简介等高两栏

    private var 主要信息: some View {
        HStack(alignment: .top, spacing: 16) {
            身份卡片(填满高度: 显示简介卡片)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            if 显示简介卡片 {
                简介卡片
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 名字与原名（不显示别名），下面是生日、性别等资料
    private func 身份卡片(填满高度: Bool) -> some View {
        let titleStyle = 文字样式("metadata.title")
        let style = 文字样式("metadata")
        return VStack(alignment: .leading, spacing: 填满高度 ? 0 : 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(标题工具.生成富文本(
                    文本: 显示名称,
                    isJapanese: nameLanguage == .original,
                    基础大小: 22,
                    是粗体: true,
                    日文字体名称: "HiraginoSans-W6",
                    系统字体粗细: .bold,
                    语言来源已知: false,
                    空格视为日语: nameLanguage == .original
                ))
                .lineLimit(2)
                .textSelection(.enabled)
                .Mac沉浸文字(titleStyle.primary, titleStyle)

                if let secondary = 人物名称工具.备用名称(name: 名字, original: 原名, 偏好: nameLanguage) {
                    Text(verbatim: secondary)
                        .font(.subheadline)
                        .lineLimit(1)
                        .textSelection(.enabled)
                        .Mac沉浸文字(titleStyle.secondary, titleStyle)
                }
            }
            .Mac沉浸取样框("metadata.title")
            .frame(maxWidth: .infinity, alignment: .leading)

            if 填满高度 { Spacer(minLength: 14) }

            if let 详情 {
                if !详情.资料.isEmpty { 资料(详情.资料) }
            } else if 错误 == nil {
                ProgressView().controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxHeight: 填满高度 ? .infinity : nil, alignment: .topLeading)
        .Mac沉浸玻璃背景(外观, sample: style.sample, fallbackTint: 系统色调, 提亮材质: true, in: Mac圆角.卡片形状)
        .Mac沉浸取样框("metadata")
    }

    /// 资料分两栏排开（与 iPad 相同）
    private func 资料(_ items: [(标题: String, 内容: String)]) -> some View {
        let indexed = Array(items.enumerated())
        return HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(indexed.filter { $0.offset % 2 == 0 }, id: \.offset) { 资料项($0.element, index: $0.offset) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 14) {
                ForEach(indexed.filter { $0.offset % 2 == 1 }, id: \.offset) { 资料项($0.element, index: $0.offset) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 6)
        }
    }

    private func 资料项(_ item: (标题: String, 内容: String), index: Int) -> some View {
        let key = "metadata.profile.\(index)"
        let style = 文字样式(key)
        return HStack(alignment: .top, spacing: 9) {
            Image(systemName: Self.资料图标(item.标题))
                .font(.subheadline)
                .Mac沉浸文字(style.secondary, style)
                .frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: item.标题)
                    .font(.caption2.weight(.medium))
                    .Mac沉浸文字(style.tertiary, style)
                Text(verbatim: item.内容)
                    .font(.subheadline.weight(.regular))
                    .lineLimit(2)
                    .textSelection(.enabled)
                    .Mac沉浸文字(style.primary, style)
            }
        }
        .Mac沉浸取样框(key)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private static func 资料图标(_ title: String) -> String {
        switch title {
        case String(localized: "生日"): "gift"
        case String(localized: "性别"): "person"
        case String(localized: "年龄"): "hourglass"
        case String(localized: "血型"): "drop"
        case String(localized: "职业"): "briefcase"
        case String(localized: "出身地"): "mappin.and.ellipse"
        default: "info.circle"
        }
    }

    /// 与 iPad 相同：最多 7 行，被截断时点按打开完整简介
    private var 简介卡片: some View {
        let textStyle = 文字样式("description.text")
        return Group {
            if let 简介 = 详情?.简介, !简介.isEmpty {
                简介预览文本视图(text: 简介, lineLimit: 7, onTruncationChange: { 简介被截断 = $0 })
                    .font(.body)
                    .fontWeight(.regular)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .Mac沉浸文字(textStyle.primary, textStyle)
                    .Mac沉浸取样框("description.text")
            } else if 错误 == nil {
                ProgressView().controlSize(.small)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .Mac沉浸玻璃背景(外观, sample: 取样结果["description"], fallbackTint: 系统色调, 提亮材质: true, in: Mac圆角.卡片形状)
        .contentShape(Mac圆角.卡片形状)
        .onTapGesture {
            guard 有简介, 简介被截断 else { return }
            显示完整简介 = true
        }
        .Mac沉浸取样框("description")
    }

    // MARK: 下方内容（与 iPad 相同：标题加书架，不放卡片）

    @ViewBuilder
    private func 下方内容(左 左边距: CGFloat, 右 右边距: CGFloat) -> some View {
        if let 错误, 详情 == nil {
            VStack(alignment: .leading, spacing: 10) {
                Label("无法加载", systemImage: "exclamationmark.triangle")
                    .font(.headline)
                Text(verbatim: 错误)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("重试") { Task { await 载入() } }
                    .disabled(正在载入)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .Mac沉浸玻璃背景(外观, fallbackTint: 系统色调, in: Mac圆角.卡片形状)
            .padding(.leading, 布局.页面边距 + 左边距)
            .padding(.trailing, 布局.页面边距 + 右边距)
        }

        if let 详情 {
            if !详情.相关人物.isEmpty {
                书架(人物.种类 == .角色 ? "声优" : "配音的角色", 左: 左边距, 右: 右边距) {
                    ForEach(详情.相关人物) { item in
                        NavigationLink(value: Mac路由.AniList人物(item)) {
                            Mac媒体卡片(图片: item.图片, 标题: Mac媒体卡片.人名(item.名字, original: item.原名, 偏好: nameLanguage))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if !详情.作品.isEmpty {
                书架(作品标题, 左: 左边距, 右: 右边距) {
                    ForEach(详情.作品) { item in
                        NavigationLink(value: item.作品.Mac路由值) {
                            Mac媒体卡片(
                                图片: item.作品.封面,
                                标题: Mac媒体卡片.作品标题(标题偏好.主标题(
                                    作品标题覆盖.shared.应用(item.作品.多语言标题, 作品键: item.作品.作品键, 类型: item.作品.类型),
                                    默认: item.作品.标题
                                )),
                                说明: item.说明
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var 作品标题: LocalizedStringKey {
        switch 人物.种类 {
        case .角色: "出场作品"
        case .制作人员: "参与作品"
        case .会社: "主要作品"
        }
    }

    /// 整块按页面边距和 Sidebar 留白排版，书架再自己延伸到窗口边缘（Sidebar 下面）
    private func 书架<Content: View>(_ title: LocalizedStringKey, 左: CGFloat, 右: CGFloat, @ViewBuilder content: @escaping () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title2.weight(.bold))
            Mac横向书架(间距: 14, content: content)
                .padding(.vertical, 6)
        }
        .padding(.leading, 布局.页面边距 + 左)
        .padding(.trailing, 布局.页面边距 + 右)
    }

    // MARK: 取样与载入

    private func 取样请求(width: CGFloat, 视口: CGSize) -> 沉浸封面文字取样请求? {
        guard 封面.可以取样, let url = 封面.url, width > 0 else { return nil }
        return 沉浸封面文字取样请求(
            url: url,
            layout: .visualNovel,
            background: colorScheme == .dark ? .dark : .light,
            gradient: 信息区延伸 > 0 ? .常规取样(transitionStart: 过渡起点) : .紧凑标准,
            itemCounts: ["profile": 详情?.资料.count ?? 0],
            geometry: 沉浸封面文字取样几何(
                imageSize: CGSize(width: width, height: 图层高度),
                regions: 取样框,
                viewportSize: 视口,
                contentOffsetY: -60
            )
        )
    }

    private func 取样(width: CGFloat, 视口: CGSize) async {
        guard let request = 取样请求(width: width, 视口: 视口) else {
            if 图片地址 == nil { 取样结果 = [:] }
            return
        }
        // 排版稳定后再取样
        try? await Task.sleep(for: .milliseconds(120))
        guard !Task.isCancelled else { return }
        let results = await 沉浸封面文字分析缓存.shared.textSamplesAsync(for: request)
        guard !Task.isCancelled, !results.isEmpty else { return }
        withAnimation(.easeInOut(duration: 0.28)) { 取样结果 = results }
    }

    private func 载入() async {
        正在载入 = true
        错误 = nil
        defer { 正在载入 = false }
        do {
            let value = switch 人物.种类 {
            case .角色: try await AniList人物服务.角色详情(人物.anilistID)
            case .制作人员: try await AniList人物服务.制作人员详情(人物.anilistID)
            case .会社: try await AniList人物服务.动画公司详情(人物.anilistID)
            }
            withAnimation(.easeInOut(duration: 0.2)) { 详情 = value }
        } catch is CancellationError {
        } catch {
            if 详情 == nil { 错误 = error.localizedDescription }
        }
    }
}
