import AVKit
import Combine
import CoreImage
import CryptoKit
import Foundation
import ImageIO
import Observation
import SwiftUI


struct Today推荐列表: View {
    let items: [为你推荐条目]
    let isLoading: Bool
    let hasLoaded: Bool
    let errorMessage: String?
    let usesWideLayout: Bool
    let onRetry: () -> Void
    let onShow: ([为你推荐条目]) -> Void
    let onOpen: (为你推荐条目) -> Void

    @EnvironmentObject private var auth: 用户登录
    @AppStorage(App设置键.contentFilterEnabled)
    private var contentFilterEnabled = false
    @AppStorage(App设置键.sexualThreshold)
    private var sexualThreshold: Double = 0.8
    @AppStorage(App设置键.violenceThreshold)
    private var violenceThreshold: Double = 1
    @AppStorage(App设置键.filterMode)
    private var filterMode: 内容过滤模式 = .both
    @AppStorage(App设置键.contentRestrictionMethod)
    private var contentRestrictionMethod: 内容限制方式 = .blurred
    /// 只看某一类时的类型；空字符串是全部。
    @AppStorage(App设置键.todayRecommendationType)
    private var selectedTypeRawValue = ""
    @StateObject private var blurRevealConfirmation = 模糊解除确认器()
    @State private var revealedCoverIDs: Set<String> = []
    /// Today页面的转场命名空间（卡片自己建的命名空间系统找不到来源，会从屏幕中间放大）。
    let zoom: Namespace.ID

    private var availableTypes: [作品类型] {
        let present = Set(items.map(\.类型))
        return [作品类型.anime, .manga, .lightNovel, .visualNovel].filter(present.contains)
    }

    private var selectedType: 作品类型? {
        作品类型(rawValue: selectedTypeRawValue).flatMap { availableTypes.contains($0) ? $0 : nil }
    }

    private var visibleItems: [为你推荐条目] {
        Array(items.filter { selectedType == nil || $0.类型 == selectedType }.prefix(12))
    }

    /// 几种类型混在一起时，每行标出类型。
    private var showsTypeLabel: Bool {
        selectedType == nil && availableTypes.count > 1
    }

    private let containerCornerRadius: CGFloat = 28

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Text("为你推荐")
                    .font(.title2.weight(.bold))

                if isLoading && !items.isEmpty {
                    ProgressView()
                        .controlSize(.small)
                }

                Spacer(minLength: 0)

                if availableTypes.count > 1 {
                    typeMenu
                }
            }

            Group {
                if visibleItems.isEmpty {
                    emptyContent
                } else {
                    ScrollView(.horizontal) {
                        LazyHStack(alignment: .top, spacing: 14) {
                            ForEach(visibleItems, id: \.id) { recommendation in
                                recommendationLink(
                                    recommendation,
                                    isCoverRevealed: revealedCoverIDs.contains(recommendation.id)
                                )
                                // 滑到才算展示过：没看到的推荐不会因为“展示了没打开”而进入冷却
                                .onAppear { onShow([recommendation]) }
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollIndicators(.hidden)
                    .scrollTargetBehavior(.viewAligned)
                    .Today横向书架适配()
                }
            }
        }
        .accessibilityIdentifier("today.recommendations")
        .overlay(alignment: .bottom) {
            模糊解除提示(
                isPresented: blurRevealConfirmation.isPromptVisible
            )
            .padding(.bottom, 18)
        }
        .onDisappear {
            blurRevealConfirmation.cancel()
            revealedCoverIDs.removeAll()
        }
    }

    private var typeMenu: some View {
        Menu {
            Picker("类型", selection: $selectedTypeRawValue) {
                // 和资料库的“全部”用同一个图标，菜单里每项都有图标
                Label("全部", systemImage: 用户列表筛选.all.symbolName).tag("")
                ForEach(availableTypes) { type in
                    Label(type.localizedTitle, systemImage: type.symbolName)
                        .tag(type.rawValue)
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(selectedType?.localizedTitle ?? String(localized: "全部"))
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
            }
            .font(.subheadline.weight(.semibold))
        }
        .accessibilityLabel("推荐类型")
    }

    @ViewBuilder
    private func recommendationLink(
        _ recommendation: 为你推荐条目,
        isCoverRevealed: Bool
    ) -> some View {
        switch recommendation {
        case let .视觉小说(item):
            visualNovelLink(item, isCoverRevealed: isCoverRevealed)
        case let .作品(item):
            workLink(item, isCoverRevealed: isCoverRevealed)
        }
    }

    private func visualNovelLink(
        _ recommendation: 探索推荐,
        isCoverRevealed: Bool
    ) -> some View {
        let item = recommendation.visualNovel

        return NavigationLink {
            视觉小说详情(
                vnID: item.id,
                auth: auth,
                initialTitle: item.title,
                initialTitles: item.详情多语言标题,
                initialImageURL: item.image?.url,
                initialImageSexual: item.image?.sexual,
                initialImageViolence: item.image?.violence,
                initialImageDimensions: item.image?.dims,
                isFromRecommendation: true
            )
            .navigationTransition(.zoom(sourceID: "today-rec-\(recommendation.id)", in: zoom))
        } label: {
            Today推荐卡片(
                item: item,
                isRestricted: imageIsRestricted(for: item)
                    && !isCoverRevealed,
                restrictionMethod: contentRestrictionMethod,
                revealCover: {
                    blurRevealConfirmation.request(id: "today-cover-\(item.id)") {
                        withAnimation(.easeInOut(duration: 0.22)) {
                            let _ = revealedCoverIDs.insert(item.id)
                        }
                    }
                },
                canRevealCover: imageCanBeRevealed(for: item),
                showsTypeLabel: showsTypeLabel
            )
            .matchedTransitionSource(id: "today-rec-\(recommendation.id)", in: zoom)
        }
        .buttonStyle(.plain)
    }

    private func workLink(
        _ recommendation: 作品推荐项,
        isCoverRevealed: Bool
    ) -> some View {
        let item = recommendation.作品
        // 动画、漫画与轻小说只有“成人内容”标记，按最高的色情等级处理，与搜索页一致
        let sexual: Double? = item.成人内容 ? 2 : nil

        return Senkou导航链接(zoomSourceID: "today-rec-\(recommendation.id)", in: zoom) {
            作品详情(目标: item.详情目标)
                .navigationTransition(.zoom(sourceID: "today-rec-\(recommendation.id)", in: zoom))
        } label: {
            Today作品推荐卡片(
                item: item,
                isRestricted: 内容安全限制判定.图片需要限制(
                    sexual: sexual,
                    violence: nil,
                    enabled: contentFilterEnabled,
                    sexualThreshold: sexualThreshold,
                    violenceThreshold: violenceThreshold,
                    mode: filterMode
                ) && !isCoverRevealed,
                restrictionMethod: contentRestrictionMethod,
                revealCover: {
                    blurRevealConfirmation.request(id: "today-cover-\(item.id)") {
                        withAnimation(.easeInOut(duration: 0.22)) {
                            let _ = revealedCoverIDs.insert(item.id)
                        }
                    }
                },
                canRevealCover: 内容安全限制判定.图片允许手动解除模糊(
                    sexual: sexual,
                    enabled: contentFilterEnabled,
                    sexualThreshold: sexualThreshold,
                    mode: filterMode
                ),
                showsTypeLabel: showsTypeLabel
            )
            .matchedTransitionSource(id: "today-rec-\(recommendation.id)", in: zoom)
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture().onEnded {
            onOpen(.作品(recommendation))
        })
    }

    private func imageCanBeRevealed(for item: 探索视觉小说) -> Bool {
        内容安全限制判定.图片允许手动解除模糊(
            sexual: item.image?.sexual,
            enabled: contentFilterEnabled,
            sexualThreshold: sexualThreshold,
            mode: filterMode
        )
    }

    private func imageIsRestricted(for item: 探索视觉小说) -> Bool {
        内容安全限制判定.图片需要限制(
            sexual: item.image?.sexual,
            violence: item.image?.violence,
            enabled: contentFilterEnabled,
            sexualThreshold: sexualThreshold,
            violenceThreshold: violenceThreshold,
            mode: filterMode
        )
    }

    @ViewBuilder
    private var emptyContent: some View {
        if let errorMessage {
            探索加载失败提示(
                message: errorMessage,
                retry: onRetry
            )
            .frame(maxWidth: .infinity, minHeight: 180)
            .padding(18)
            .background(
                Color.平台次级分组背景,
                in: RoundedRectangle(cornerRadius: containerCornerRadius, style: .continuous)
            )
        } else if !hasLoaded || isLoading {
            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.regular)
                Text("正在准备推荐…")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 180)
            .background(
                Color.平台次级分组背景,
                in: RoundedRectangle(cornerRadius: containerCornerRadius, style: .continuous)
            )
        } else {
            平台内容不可用视图(
                "无推荐",
                systemImage: "sparkles.rectangle.stack"
            )
            .frame(maxWidth: .infinity, minHeight: 180)
            .background(
                Color.平台次级分组背景,
                in: RoundedRectangle(cornerRadius: containerCornerRadius, style: .continuous)
            )
        }
    }
}

/// 为你推荐的一张视觉小说卡片。
struct Today推荐卡片: View {
    let item: 探索视觉小说
    let isRestricted: Bool
    let restrictionMethod: 内容限制方式
    let revealCover: () -> Void
    let canRevealCover: Bool
    var showsTypeLabel = false

    @AppStorage(App设置键.preferredTitleLang)
    private var preferredTitleLang: 标题语言 = .original
    @AppStorage(App设置键.fallbackTitleLang)
    private var fallbackTitleLang: 标题语言 = .original
    @AppStorage(App设置键.allowUnofficialTitles)
    private var allowUnofficialTitles = false

    var body: some View {
        Today推荐海报(
            封面: URL(string: item.image?.url ?? item.image?.thumbnail ?? ""),
            标题: 标题工具.获取主标题(
                titles: item.详情多语言标题,
                defaultTitle: item.title,
                偏好: preferredTitleLang,
                回退: fallbackTitleLang,
                允许非官方: allowUnofficialTitles
            ),
            类型: 作品类型.visualNovel,
            isRestricted: isRestricted,
            restrictionMethod: restrictionMethod,
            canRevealCover: canRevealCover,
            revealCover: revealCover
        )
    }
}

/// 为你推荐的一张动画、漫画或轻小说卡片。
struct Today作品推荐卡片: View {
    let item: 作品搜索结果
    let isRestricted: Bool
    let restrictionMethod: 内容限制方式
    let revealCover: () -> Void
    let canRevealCover: Bool
    var showsTypeLabel = false

    @AppStorage(App设置键.preferredTitleLang)
    private var preferredTitleLang: 标题语言 = .original
    @AppStorage(App设置键.fallbackTitleLang)
    private var fallbackTitleLang: 标题语言 = .original
    @AppStorage(App设置键.allowUnofficialTitles)
    private var allowUnofficialTitles = false

    var body: some View {
        Today推荐海报(
            封面: URL(string: item.封面 ?? ""),
            标题: 标题工具.获取主标题(
                titles: item.多语言标题,
                defaultTitle: item.标题,
                偏好: preferredTitleLang,
                回退: fallbackTitleLang,
                允许非官方: allowUnofficialTitles
            ),
            类型: item.类型,
            isRestricted: isRestricted,
            restrictionMethod: restrictionMethod,
            canRevealCover: canRevealCover,
            revealCover: revealCover
        )
    }
}

/// 为你推荐书架上的一部作品：和播出表的海报一样，标题、开发商与评分等写在封面下方渐暗的部分里。
struct Today推荐海报: View {
    let 封面: URL?
    let 标题: 标题工具.标题结果
    /// 左上角标出的作品类型。
    let 类型: 作品类型?
    let isRestricted: Bool
    let restrictionMethod: 内容限制方式
    let canRevealCover: Bool
    let revealCover: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Today海报.圆角, style: .continuous)
        Today异步图片(url: 封面, maximumPixelSize: 900)
            .Today书架海报尺寸()
            .应用不安全内容限制(isRestricted, method: restrictionMethod, blurRadius: 18)
            .Today海报信息 {
                多语言列表文本(
                    标题,
                    层级: .下属标题,
                    日文字体名称: "HiraginoSans-W6",
                    系统字体粗细: 标题.languageCode == 标题语言.chinese.langCode ? .semibold : .bold,
                    语言来源已知: 标题.languageCode != nil
                )
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            }
            .overlay(alignment: .topLeading) {
                if let 类型 {
                    Label {
                        Text(verbatim: 类型.localizedTitle)
                    } icon: {
                        Image(systemName: 类型.symbolName)
                    }
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.regularMaterial, in: Capsule())
                    .padding(8)
                }
            }
            .clipShape(shape)
            .overlay {
                shape.stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
            }
            .overlay {
                if isRestricted && canRevealCover {
                    Color.clear
                        .contentShape(shape)
                        .onTapGesture(perform: revealCover)
                        .accessibilityLabel("连按两次以解除模糊")
                }
            }
            .contentShape(shape)
    }
}

struct Today异步图片: View {
    let url: URL?
    var maximumPixelSize = 1_200

    var body: some View {
        Today加载图片(url: url, maximumPixelSize: maximumPixelSize) { image in
            image
                .resizable()
                .aspectRatio(contentMode: .fill)
        }
        .clipped()
    }
}

struct Today加载图片<Content: View>: View {
    let url: URL?
    let maximumPixelSize: Int
    @ViewBuilder let content: (Image) -> Content

    @State private var image: CGImage?
    var body: some View {
        Group {
            if let image {
                content(Image(decorative: image, scale: 1))
            } else {
                Color.secondary.opacity(0.12)
            }
        }
        .task(id: url) {
            guard image == nil else { return }
            guard let url else {
                return
            }
            do {
                image = try await Today图片加载器.shared.image(
                    from: url,
                    maximumPixelSize: maximumPixelSize
                )
            } catch is CancellationError {
                return
            } catch {
                return
            }
        }
    }
}

struct TodayDuoGeometryModifier: ViewModifier {
    @Binding var geometry: TodayDuo显示几何

    func body(content: Content) -> some View {
        #if canImport(SwiftUI, _version: 8.0.85) // iOS 27.1 SDK（iPhone Duo API）
        if #available(iOS 27.1, *) {
            content
                .onGeometryChange(for: TodayDuo显示几何.self) { proxy in
                    let divisions = proxy.reservedRegions(
                        kind: .division,
                        options: [.includeInactive]
                    )
                    let occlusions = proxy.reservedRegions(
                        kind: .occlusion,
                        options: [.includeInactive]
                    )
                    let size = proxy.size
                    let hasCornerCameraOcclusion = occlusions.contains { region in
                        let midX = region.frame.midX
                        return midX < size.width / 3
                            || midX > size.width * 2 / 3
                    }
                    return TodayDuo显示几何(
                        viewportSize: size,
                        hasDivision: !divisions.isEmpty,
                        hasCornerCameraOcclusion: hasCornerCameraOcclusion
                    )
                } action: { newGeometry in
                    geometry = newGeometry
                }
        } else {
            content
                .onGeometryChange(for: TodayDuo显示几何.self) { proxy in
                    TodayDuo显示几何(viewportSize: proxy.size)
                } action: { newGeometry in
                    geometry = newGeometry
                }
        }
        #else
        content
            .onGeometryChange(for: TodayDuo显示几何.self) { proxy in
                TodayDuo显示几何(viewportSize: proxy.size)
            } action: { newGeometry in
                geometry = newGeometry
            }
        #endif
    }
}

nonisolated enum Today推荐语言: String, Codable, CaseIterable, Identifiable, Sendable {
    case 简体中文 = "zh-Hans"
    case 繁体中文 = "zh-Hant"
    case 日语 = "ja"
    case 韩语 = "ko"
    case 英语 = "en"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .简体中文: "简体中文"
        case .繁体中文: "繁體中文"
        case .日语: "日本語"
        case .韩语: "한국어"
        case .英语: "English"
        }
    }

    static func 当前语言(_ locale: Locale) -> Self {
        let identifier = locale.identifier.replacingOccurrences(of: "_", with: "-").lowercased()
        if identifier.hasPrefix("zh") {
            return identifier.contains("hant") || identifier.contains("tw")
                || identifier.contains("hk") || identifier.contains("mo") ? .繁体中文 : .简体中文
        }
        return allCases.first { identifier.hasPrefix($0.rawValue) } ?? .英语
    }
}

nonisolated struct Today推荐多语言内容: Codable, Sendable {
    var description: [String: String]
    var introduction: [String: String]

    func 标题(locale: Locale, fallback: String) -> String {
        Self.文本(description, locale: locale, fallback: fallback)
    }

    func 正文(locale: Locale, fallback: String) -> String {
        Self.文本(introduction, locale: locale, fallback: fallback)
    }

    private static func 文本(_ values: [String: String], locale: Locale, fallback: String) -> String {
        let language = Today推荐语言.当前语言(locale)
        return values[language.rawValue] ?? values["default"] ?? fallback
    }
}

struct Today推荐正文: View {
    let description: String
    let author: String?
    @Environment(\.locale) private var locale

    private var text: AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        var result = (
            try? AttributedString(
                markdown: Today标准化Markdown换行(description),
                options: options
            )
        ) ?? AttributedString(description)

        result.font = .body
        for run in result.runs {
            guard let intent = run.inlinePresentationIntent else { continue }

            if intent.contains(.stronglyEmphasized),
               intent.contains(.emphasized) {
                result[run.range].font = .body.bold().italic()
            } else if intent.contains(.stronglyEmphasized) {
                result[run.range].font = .body.bold()
            } else if intent.contains(.emphasized) {
                result[run.range].font = .body.italic()
            }

            if intent.contains(.strikethrough) {
                result[run.range].strikethroughStyle = Text.LineStyle(
                    pattern: .solid
                )
            }
        }
        result.foregroundColor = .primary

        if let author = author?.trimmingCharacters(in: .whitespacesAndNewlines), !author.isEmpty {
            var credit = AttributedString("\n\n" + String(localized: "作者：\(author)", locale: locale))
            credit.font = .body
            credit.foregroundColor = .secondary
            result.append(credit)
        }
        return result
    }

    var body: some View {
        Text(text)
        .font(.body)
        .lineSpacing(5)
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

