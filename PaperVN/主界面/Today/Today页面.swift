import AVKit
import Combine
import CoreImage
import CryptoKit
import Foundation
import ImageIO
import Observation
import SwiftUI
#if DEBUG
import UIKit
#endif


extension View {
    /// Today的页眉放在顶部安全区域里。Today隐藏了导航栏：iOS 26 只在“栏”下面画滚动边缘效果，
    /// 用 safeAreaInset 时状态栏下没有阴影，所以 iOS 26 用 safeAreaBar；iOS 27 用 safeAreaInset 本来就有，保持不变。
    @ViewBuilder
    func Today顶部页眉<Header: View>(@ViewBuilder _ header: () -> Header) -> some View {
        if #available(iOS 27.0, *) {
            self.safeAreaInset(edge: .top, spacing: 0, content: header)
        } else if #available(iOS 26.0, *) {
            self.safeAreaBar(edge: .top, spacing: 0, content: header)
        } else {
            self.safeAreaInset(edge: .top, spacing: 0, content: header)
        }
    }

    /// iOS 27 的状态栏本身带阴影，不再叠加顶部滚动边缘效果。
    /// iOS 26 仍用柔和边缘，但停在顶部（或往下拉）时隐藏：此时页眉下没有内容，系统会把边缘效果收起，
    /// 从详情页返回、在顶部慢慢下拉时就会看到收起的动画。始终让它处于收起状态，滚动后有内容到页眉下面才出现。
    @ViewBuilder
    func Today顶部滚动边缘(停在顶部: Bool) -> some View {
        if #available(iOS 27.0, *) {
            self.scrollEdgeEffectHidden(true, for: .top)
        } else if #available(iOS 26.0, *) {
            self.scrollEdgeEffectStyle(.soft, for: .top)
                .scrollEdgeEffectHidden(停在顶部, for: .top)
        } else {
            self
        }
    }

    /// 页眉上的圆形按钮：iOS 26 起是可交互的玻璃，更早系统用材质背景。
    @ViewBuilder
    func Today工具栏玻璃圆() -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular.interactive(), in: Circle())
        } else {
            self.background(.regularMaterial, in: Circle())
        }
    }

    @ViewBuilder
    func Today横向书架适配() -> some View {
        if UIDevice.current.userInterfaceIdiom == .pad {
            self.平台横向书架(窄窗口溢出: true)
        } else {
            self
                .padding(.horizontal, -20)
                .contentMargins(.horizontal, 20, for: .scrollContent)
                .scrollClipDisabled()
        }
    }

    /// Today停在顶部（或往下拉）时隐藏顶部滚动边缘效果。
    /// 将 `isAtTop` 隔离在独立 Modifier 内，避免每次离开/回到顶部触发整个 Today 页面所有栏目的重绘。
    func Today顶部自动滚动边缘() -> some View {
        modifier(Today顶部边缘隐藏())
    }
}

private struct Today顶部边缘隐藏: ViewModifier {
    @State private var isAtTop = true

    func body(content: Content) -> some View {
        content
            .Today顶部滚动边缘(停在顶部: isAtTop)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top <= 0.5
            } action: { _, atTop in
                if isAtTop != atTop { isAtTop = atTop }
            }
    }
}

@MainActor
@Observable
final class Today页眉滚动状态 {
    var opacity: CGFloat = 1
}

private struct Today滚动采样: Equatable {
    let headerOpacity: CGFloat
    let snowBucket: Int
}

nonisolated struct TodayDuo显示几何: Equatable, Sendable {
    var viewportSize = CGSize.zero
    var hasDivision = false
    var hasCornerCameraOcclusion = false
}

nonisolated enum Today故事书架布局: Equatable, Sendable {
    case compact
    case wide
    case duoPortrait

    var usesWideCardStyle: Bool {
        switch self {
        case .compact:
            false
        case .wide, .duoPortrait:
            true
        }
    }
}

struct Today页眉容器<Content: View>: View {
    let state: Today页眉滚动状态
    let maxWidth: CGFloat
    let content: Content

    init(
        state: Today页眉滚动状态,
        maxWidth: CGFloat,
        @ViewBuilder content: () -> Content
    ) {
        self.state = state
        self.maxWidth = maxWidth
        self.content = content()
    }

    var body: some View {
        content
            .frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .opacity(state.opacity)
            .allowsHitTesting(state.opacity > 0.05)
    }
}

struct Today页面: View {
    private static let isRunningForPreviews =
        ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"

    @Namespace private var namespace
    @EnvironmentObject private var auth: 用户登录
    @Environment(\.locale) private var locale
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var todayModel = Today视图模型()
    @StateObject private var systemStatusModel = 系统状态视图模型()
    @StateObject private var relatedNameModel = Today关联名称视图模型()
    @StateObject private var recommendationModel = Today推荐视图模型()
    @StateObject private var quoteModel = Today语录视图模型()
    @StateObject private var eventModel = PaperVN活动视图模型()

    @AppStorage(为你推荐设置.启用键)
    private var recommendationPreferenceAnalysisEnabled = true
    @AppStorage(App设置键.contentFilterEnabled) private var contentFilterEnabled = false
    @ObservedObject private var library = 本地资料库.shared
    @AppStorage(PaperVNConnect自动策略.自动转发状态键)
    private var connectEnabled = false
    @AppStorage(活动地区偏好.设置键)
    private var activityRegionSelection = 活动地区偏好.默认值
    @AppStorage(App设置键.preferredTitleLang)
    private var preferredTitleLang: 标题语言 = .original
    @AppStorage(App设置键.fallbackTitleLang)
    private var fallbackTitleLang: 标题语言 = .original
    @AppStorage(App设置键.allowUnofficialTitles)
    private var allowUnofficialTitles = false
    @AppStorage(App设置键.staffNameLang)
    private var staffNameLang: 制作人员语言 = .romaji
    @AppStorage(App设置键.todayPreviewDateOverride)
    private var todayPreviewDateOverride = ""
    @AppStorage(沉浸详情外观.设置键)
    private var 已存沉浸详情外观: 沉浸详情外观 = .clear
    private var immersiveDetailAppearance: 沉浸详情外观 {
        已存沉浸详情外观.平台生效值
    }

    @State private var displayConfig = Today显示配置.load()
    @State private var quoteCharacterDestination: 探索语录角色?
    @State private var quoteVisualNovelDestination: 探索语录作品?
    @State private var selectedIntroductionStory: Today故事?
    @State private var selectedStoryDetailID: String?
    /// 没有 PaperVN Senkou 时打开动画、漫画、轻小说的故事，弹出订阅页面（简报里另有一个，从简报上弹出）。
    @State private var 显示Senkou订阅 = false
    @State private var 简报显示Senkou订阅 = false
    /// 订阅页面从被点按的故事卡片放大弹出。
    @State private var Senkou转场ID = ""
    @ObservedObject private var senkou = PaperVNSenkou中心.shared

    private func 需要Senkou(_ story: Today故事) -> Bool {
        story.workID != nil && !senkou.已解锁
    }
    @State private var isTodayVisible = false
    @State private var todayHeaderScrollState = Today页眉滚动状态()
    private var 节日主题 = 节日主题中心.shared
    /// iPad 窗口模式下，左上角窗口控制按钮比安全区多占的高度
    @State private var 窗口控制留白: CGFloat = 0
    @State private var loadedAuxiliaryContentIdentity: String?
    @State private var duoDisplayGeometry = TodayDuo显示几何()
    @State private var 显示Today推荐页面 = false
    /// 每天第一次打开Today时显示简报；看完或跳过后记下日期（本地时区）。
    @AppStorage(App设置键.todayBriefingLastDate) private var briefingLastDate = ""
    @State private var showsBriefing = false
    /// 简报里点按的Today卡片：在简报里打开，不关闭简报。
    @State private var briefingIntroductionStory: Today故事?
    @State private var briefingStoryDetailID: String?
    @Namespace private var briefingNamespace
    #if DEBUG
    private static var didShowBriefingSample = false
    #endif

    private var contentIdentity: String {
        auth.token + "|" + auth.userID + "|"
            + String(recommendationPreferenceAnalysisEnabled) + "|"
            + String(connectEnabled) + "|"
            + activityRegionSelection + "|"
            + locale.identifier + "|" + todayPreviewDateOverride
    }

    private var relatedGlassPrimaryColor: Color {
        switch immersiveDetailAppearance {
        case .clear, .reduced:
            .white
        case .standard:
            colorScheme == .dark ? .white : .black
        }
    }

    /// 日期预览只在Xcode Canvas中可用；真机和模拟器上即使存有旧的预览日期也忽略。
    private var activePreviewDate: String? {
        guard Self.isRunningForPreviews else { return nil }
        let date = todayPreviewDateOverride.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        return Today日期工具.isValidFeedDate(date) ? date : nil
    }

    private var tomorrowFeedDate: String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Today日期工具.timeZone
        let tomorrow = calendar.date(
            byAdding: .day,
            value: 1,
            to: Date()
        ) ?? Date()
        return Today日期工具.string(from: tomorrow)
    }

    private var usesWideTodayLayout: Bool {
        horizontalSizeClass == .regular
            && (
                UIDevice.current.userInterfaceIdiom == .pad
                    || duoDisplayGeometry.hasDivision
            )
    }

    private var usesDuoInnerPortraitLayout: Bool {
        duoDisplayGeometry.hasDivision
            && duoDisplayGeometry.viewportSize.height
                > duoDisplayGeometry.viewportSize.width
    }

    private var usesDuoLandscapeNavigationTitle: Bool {
        let size = duoDisplayGeometry.viewportSize
        guard UIDevice.current.userInterfaceIdiom == .phone,
              size.width > size.height else {
            return false
        }
        return duoDisplayGeometry.hasDivision
            || duoDisplayGeometry.hasCornerCameraOcclusion
    }

    private var contentMaxWidth: CGFloat {
        usesWideTodayLayout ? .infinity : 680
    }

    private var systemStatusNotice: 系统状态提示? {
        #if DEBUG
        if let sample = 系统状态提示.launchArgumentSample { return sample }
        #endif
        return systemStatusModel.document?.notice
    }

    @ViewBuilder
    private var todayScrollContent: some View {
        VStack(
            alignment: .leading,
            spacing: usesWideTodayLayout ? 22 : 26
        ) {
            if let notice = systemStatusNotice {
                系统状态提示卡片(notice: notice)
            }

            if let document = systemStatusModel.document,
               document.summary(at: Date()) != nil {
                系统状态卡片(
                    document: document,
                    now: Date()
                )
            }

            // 月度 Replay：只在每月 1–7 日显示上个月的回顾（入口暂时隐藏，见 Replay中心.入口开放）
            if Replay中心.入口开放, !Self.isRunningForPreviews {
                Replay今日卡片()
            }

            todayStories

            if todayHasResolved && displayConfig.showUpdates {
                Today今日更新栏目(usesWideLayout: usesWideTodayLayout, zoom: namespace)
            }

            if todayHasResolved && displayConfig.showAiringSchedule && !senkou.隐藏延迟免费功能 {
                Today播出表栏目(usesWideLayout: usesWideTodayLayout, zoom: namespace)
            }

            if todayHasResolved && (showsRecommendations || sampleRecommendations != nil) {
                Today推荐列表(
                    items: (sampleRecommendations ?? (Self.isRunningForPreviews
                        ? []
                        : recommendationModel.recommendations)).filter { item in
                            guard senkou.隐藏延迟免费功能, case .作品 = item else { return true }
                            return false
                        },
                    isLoading: Self.isRunningForPreviews || sampleRecommendations != nil
                        ? false
                        : recommendationModel.isLoading,
                    hasLoaded: Self.isRunningForPreviews
                        || sampleRecommendations != nil
                        || recommendationModel.hasLoaded,
                    errorMessage: Self.isRunningForPreviews
                        ? nil
                        : recommendationModel.errorMessage,
                    usesWideLayout: usesWideTodayLayout,
                    onRetry: {
                        Task {
                            await loadCachedRecommendations()
                        }
                    },
                    onShow: { items in
                        recommendationModel.记录展示(items)
                    },
                    onOpen: { item in
                        recommendationModel.记录打开(item)
                    },
                    zoom: namespace
                )
            }

            if displayConfig.显示最近活动 && todayHasResolved {
                PaperVN活动栏目(
                    events: eventModel.events,
                    isLoading: eventModel.isLoading,
                    hasLoaded: eventModel.hasLoaded,
                    errorMessage: eventModel.errorMessage,
                    cardScene: .today,
                    title: eventModel.isPersonalized
                        ? String(localized: "与你相关的活动")
                        : nil,
                    hidesWhenEmpty: true,
                    onRetry: {
                        Task {
                            await loadRecentDatedEvents(
                                forceRefresh: true
                            )
                        }
                    }
                )
            }

            // 随机语录来自视觉小说的角色
            if todayHasResolved && displayConfig.showQuotes {
                Today语录栏目(
                    quote: quoteModel.quote,
                    isLoading: quoteModel.isLoading,
                    errorMessage: quoteModel.errorMessage,
                    onReload: {
                        Task { await quoteModel.load(forceRefresh: true) }
                    },
                    onSelectCharacter: { quoteCharacterDestination = $0 },
                    onSelectVisualNovel: { quoteVisualNovelDestination = $0 },
                    usesTodayContainerStyle: true,
                    usesWideLayout: usesWideTodayLayout
                )
            }
        }
        .frame(maxWidth: contentMaxWidth, alignment: .leading)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
    }

    var body: some View {
        // 用 GeometryReader 取宽度和左右安全区：它的尺寸只由容器决定，不会被铺到安全区外的 ScrollView 反过来撑大
        // （ScrollView 横向会按内容宽度定尺寸，用 onGeometryChange 量外框会互相锁死：转屏卡在竖屏宽度、Sidebar 展开时反复撑大）
        GeometryReader { proxy in
            // iPad：滚动视图铺到左右安全区（悬浮 Sidebar）下面，书架和背景滚动时可以延伸到 Sidebar 下面；
            // 内容和页眉再按安全区留白避开 Sidebar。iPhone 保持原样。
            let 铺到侧边 = UIDevice.current.userInterfaceIdiom == .pad
            let 目标排版 = Today横向排版(
                宽度: proxy.size.width,
                左留白: 铺到侧边 ? proxy.safeAreaInsets.leading : 0,
                右留白: 铺到侧边 ? proxy.safeAreaInsets.trailing : 0
            )
            let 排版 = 目标排版
            ScrollView(.vertical) {
                // 内容宽度固定为可用宽度：哪个子视图算出来比屏幕宽（例如异步载入后变长的文字），
                // 整页也不会变得可以左右拖动。故事和活动书架自己会画到边缘外，不受影响。
                // 不用 containerRelativeFrame：被横屏的运行视觉小说页面盖住时，它会停在旋转途中的宽度（402+31），转回竖屏也不更新
                // 不能用 safeAreaPadding：卡片里按安全区排版的文字和渐变遮罩会被一起挤偏。
                // 书架另外往左延伸到 Sidebar 下面（横向书架前导延伸），卡片滑到边缘前不会被卸载。
                todayScrollContent
                    .modifier(Today横向排版修饰(排版: 排版, 固定宽度: true))
                    #if DEBUG
                    .background {
                        Today临时滚动探针()
                            .allowsHitTesting(false)
                    }
                    #endif
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .scrollIndicators(.automatic)
            // 下面这些要直接挂在 ScrollView 上：页眉的 safeAreaInset 挂在 ScrollView 上，
            // 系统才会在状态栏和页眉下面画滚动阴影（隔一层 GeometryReader 就没有了）
            .Today顶部自动滚动边缘()
            .modifier(TodayDuoGeometryModifier(geometry: $duoDisplayGeometry))
            .onScrollGeometryChange(for: Today滚动采样.self) { geometry in
                let raw = geometry.contentOffset.y + geometry.contentInsets.top
                let offset = raw.isFinite ? max(0, raw) : 0
                let fadeStart: CGFloat = 8
                let fadeDistance: CGFloat = 52
                let opacity = min(
                    1,
                    max(0, 1 - (offset - fadeStart) / fadeDistance)
                )
                let clamped = raw.isFinite ? max(0, min(50_000, raw)) : 0
                let bucket = Int((clamped / 8).rounded())
                return Today滚动采样(headerOpacity: opacity, snowBucket: bucket)
            } action: { _, sample in
                if todayHeaderScrollState.opacity != sample.headerOpacity {
                    todayHeaderScrollState.opacity = sample.headerOpacity
                }
                if 节日主题.当前.是圣诞 {
                    圣诞积雪中心.shared.响应滚动格(sample.snowBucket)
                }
            }
            .Today顶部页眉 {
                if !usesDuoLandscapeNavigationTitle {
                    Today页眉容器(
                        state: todayHeaderScrollState,
                        maxWidth: contentMaxWidth
                    ) {
                        todayHeader
                    }
                    .modifier(Today横向排版修饰(排版: 排版, 固定宽度: false))
                }
            }
            .ignoresSafeArea(.container, edges: 铺到侧边 ? .horizontal : [])
        }
        .background {
            窗口控制留白读取 { 留白 in
                if 窗口控制留白 != 留白 { 窗口控制留白 = 留白 }
            }
            .allowsHitTesting(false)
        }
        .overlay(alignment: .top) {
            if 节日主题.当前.是圣诞 {
                圣诞顶部轻雪层(
                    活跃: isTodayVisible && !showsBriefing,
                    高度: 420 + 窗口控制留白
                )
                .ignoresSafeArea(edges: .top)
            }
        }
        .background(Color.平台分组背景.ignoresSafeArea())
        .onChange(of: showsBriefing) { _, shown in 开屏弹窗状态.shared.简报显示中 = shown }
        .sheet(isPresented: $showsBriefing, onDismiss: briefingDismissed) {
            NavigationStack {
                Today简报页面(
                    摘要: briefingDigest,
                    有精选: !(todayModel.feed.map(visibleStories)?.isEmpty ?? true),
                    示例: usesBriefingSample,
                    onFinish: { showsBriefing = false }
                ) {
                    briefingStories
                }
                .Senkou订阅弹出(isPresented: $简报显示Senkou订阅, zoomSourceID: Senkou转场ID, in: briefingNamespace)
                .navigationDestination(item: $briefingStoryDetailID) { storyID in
                    if let story = todayModel.feed?.stories.first(where: { $0.id == storyID }) {
                        storyVisualNovelDestination(story)
                            .navigationTransition(.zoom(
                                sourceID: storyDetailTransitionID(for: story),
                                in: briefingNamespace
                            ))
                    }
                }
                .sheet(item: $briefingIntroductionStory) { story in
                    Today介绍页面(
                        story: story,
                        imageURL: storyImageURL(for: story),
                        description: storyDescription(for: story)
                    )
                    .平台近全屏弹窗(dragIndicator: .visible)
                    .弹窗缩放转场(
                        sourceID: introductionTransitionID(for: story),
                        in: briefingNamespace
                    )
                }
            }
            .environmentObject(auth)
            // 默认大小（不是 0.98）；只能点按关闭按钮或看完后关闭
            .interactiveDismissDisabled()
            .navigationTransition(.zoom(sourceID: "TodayBriefing", in: namespace))
        }
        // 启动时的延迟免费说明关闭后再弹出
        .onChange(of: todayHasResolved && !开屏弹窗状态.shared.进行中, initial: true) { _, resolved in
            guard resolved, !Self.isRunningForPreviews else { return }
            #if DEBUG
            if usesBriefingSample {
                // 示例模式每次启动只自动弹出一次
                if !Self.didShowBriefingSample {
                    Self.didShowBriefingSample = true
                    showsBriefing = true
                }
                return
            }
            #endif
            if briefingLastDate != Self.briefingDate(), !开屏弹窗状态.shared.正在打开作品 {
                showsBriefing = true
            }
        }
        .sheet(item: $selectedIntroductionStory) { story in
            let imageURL = storyImageURL(for: story)
            Today介绍页面(
                story: story,
                imageURL: imageURL,
                description: storyDescription(for: story)
            )
            .平台近全屏弹窗(dragIndicator: .visible)
            .弹窗缩放转场(
                sourceID: introductionTransitionID(for: story),
                in: namespace
            )
        }
        .sheet(isPresented: $显示Today推荐页面) {
            Today推荐页面(vndbAccount: PaperAccount账户.shared.Today账户)
                .presentationDetents([.fraction(0.98)])
                .presentationBackgroundInteraction(.enabled)
                .transition(.scale(scale: 0.92).combined(with: .opacity))
        }
        .navigationDestination(item: $quoteCharacterDestination) { character in
            角色详情(
                characterID: character.id,
                auth: auth,
                initialName: character.name,
                initialOriginal: character.original,
                initialImage: character.image.map {
                    角色图片(
                        url: $0.url,
                        dims: $0.dims,
                        sexual: $0.sexual,
                        violence: $0.violence
                    )
                }
            )
        }
        .navigationDestination(item: $quoteVisualNovelDestination) { vn in
            视觉小说详情(
                vnID: vn.id,
                auth: auth,
                initialTitle: vn.title,
                initialTitles: vn.titles?.map {
                    用户多语言标题(
                        lang: $0.lang,
                        title: $0.title,
                        latin: $0.latin,
                        official: $0.official ?? false,
                        main: $0.main ?? false
                    )
                },
                initialImageURL: vn.image?.url,
                initialImageSexual: vn.image?.sexual,
                initialImageViolence: vn.image?.violence,
                initialImageDimensions: vn.image?.dims
            )
        }
        .Senkou订阅弹出(isPresented: $显示Senkou订阅, zoomSourceID: Senkou转场ID, in: namespace)
        .navigationDestination(item: $selectedStoryDetailID) { storyID in
            if let story = todayModel.feed?.stories.first(where: {
                $0.id == storyID
            }) {
                storyVisualNovelDestination(story)
                    .navigationTransition(.zoom(
                        sourceID: storyDetailTransitionID(for: story),
                        in: namespace
                    ))
            } else {
                平台内容不可用视图(
                    "Today不可用",
                    systemImage: "doc.text.image"
                )
            }
        }
        .task(id: contentIdentity) {
            await todayModel.load(
                localeIdentifier: locale.identifier,
                previewDate: activePreviewDate,
                connectEnabled: connectEnabled,
                forceRefresh: false
            )
            if 缓存策略.当前 == .more,
               let feed = todayModel.feed {
                VNDB服务.shared.prefetchVisualNovelGraph(
                    vnIDs: feed.stories.map(\.visualNovelID).filter { !$0.isEmpty }
                )
            }
            guard loadedAuxiliaryContentIdentity != contentIdentity else {
                return
            }

            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }

            async let quoteLoad: Void = quoteModel.load()
            async let recommendationLoad: Void = loadCachedRecommendations()
            if Self.isRunningForPreviews || !Today显示配置.显示最近活动板块 {
                _ = await (quoteLoad, recommendationLoad)
            } else {
                async let eventLoad: Void = loadRecentDatedEvents()
                _ = await (quoteLoad, recommendationLoad, eventLoad)
            }
            if 缓存策略.当前 == .more {
                let storyIDs = todayModel.feed?.stories.map(\.visualNovelID).filter { !$0.isEmpty } ?? []
                VNDB服务.shared.prefetchVisualNovelGraph(
                vnIDs: storyIDs + recommendationModel.recommendations
                    .filter { $0.类型 == .visualNovel }
                    .map(\.id)
                )
            }
            loadedAuxiliaryContentIdentity = contentIdentity
        }
        .task {
            guard !Self.isRunningForPreviews else { return }
            await systemStatusModel.load()
        }
        .task(id: todayModel.feed?.contentFingerprint) {
            await loadRelatedNamesIfAvailable()
        }
        .task(id: "\(enabledContentTypes.map(\.rawValue).sorted())|\(library.修订号)") {
            await loadScheduleSections()
        }
        .onChange(of: enabledContentTypes) { _, types in
            recommendationModel.更新显示类型(types)
            Task { await loadCachedRecommendations() }
        }
        // 资料库读出来以及之后每次变更（同步、编辑、加入作品）都重新计算为你推荐
        .task(id: library.已载入 ? library.修订号 : -1) {
            guard library.已载入 else { return }
            // 同步时资料库会连续变化好几次，停一下再算
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            await loadCachedRecommendations()
        }
        .onChange(of: scenePhase) { _, phase in
            let shouldReloadToday = phase == ScenePhase.active && isTodayVisible
            guard shouldReloadToday else { return }
            Task { await loadScheduleSections() }
            Task {
                await todayModel.load(
                    localeIdentifier: locale.identifier,
                    previewDate: activePreviewDate,
                    connectEnabled: connectEnabled
                )
            }
        }
        .onAppear {
            isTodayVisible = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).receive(on: RunLoop.main)) { _ in
            let config = Today显示配置.load()
            if config != displayConfig { displayConfig = config }
        }
        .onDisappear {
            isTodayVisible = false
            圣诞积雪中心.shared.重置滚动基线()
            todayModel.cancelPrefetch()
        }
        .navigationTitle("Today")
        .平台柔和滚动边缘(for: .top)
        .navigationBarTitleDisplayMode(.large)
        .toolbar(
            usesDuoLandscapeNavigationTitle ? .automatic : .hidden,
            for: .navigationBar
        )
        .toolbar {
            #if DEBUG
            if usesDuoLandscapeNavigationTitle && Self.isRunningForPreviews {
                ToolbarItem(placement: .topBarTrailing) {
                    todayDatePreviewMenu
                }
            }
            #endif
        }
        .statusBarHidden(false)
    }

    private var todayHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            Text("Today")
                .font(.largeTitle.weight(.bold))
                .fixedSize()
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 12)

            if todayHasResolved {
                // 和资料库工具栏上的按钮一样大：44pt 的玻璃圆，图标用工具栏的字号
                Button {
                    showsBriefing = true
                } label: {
                    Image(systemName: "sun.horizon")
                        .font(.body)
                        .foregroundStyle(.primary)
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .Today工具栏玻璃圆()
                .matchedTransitionSource(id: "TodayBriefing", in: namespace)
                .accessibilityLabel("今日简报")
            }

            #if DEBUG
            if Self.isRunningForPreviews {
                todayDatePreviewMenu
                .font(.title3.weight(.semibold))
                .液态玻璃按钮(in: Circle())
                .buttonBorderShape(.circle)
                .controlSize(.regular)
                .frame(width: 52, height: 52)
            }
            #endif
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // iPad 窗口模式下左上角有窗口控制按钮，整个页眉往下让开（占布局，下面的内容一起下移）
        .padding(.top, 窗口控制留白)
    }

    #if DEBUG
    private var todayDatePreviewMenu: some View {
        Menu {
            Button {
                todayPreviewDateOverride = ""
            } label: {
                Label("使用联网日期", systemImage: "network")
            }

            Button {
                todayPreviewDateOverride = tomorrowFeedDate
            } label: {
                Label("预览明天", systemImage: "calendar.badge.clock")
            }
        } label: {
            Image(
                systemName: activePreviewDate == nil
                    ? "calendar.badge.clock"
                    : "calendar.badge.checkmark"
            )
            .frame(width: 30, height: 30)
        }
        .accessibilityLabel(
            activePreviewDate == nil ? "Today日期预览" : "正在预览Today日期"
        )
    }
    #endif

    @ViewBuilder
    private var todayStories: some View {
        if let feed = todayModel.feed {
            let stories = visibleStories(feed)
            let groups = storyGroups(from: stories)
            let shelfLayout = storyShelfLayout

            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 20) {
                    switch shelfLayout {
                    case .duoPortrait:
                        ForEach(stories) { story in
                            storyUnit(
                                story,
                                isGrouped: false,
                                cardAspectRatio: Today布局.iPadCardAspectRatio
                            )
                            .containerRelativeFrame(
                                .horizontal,
                                count: 4,
                                span: 3,
                                spacing: 20
                            )
                        }

                        添加推荐卡片(cardAspectRatio: Today布局.iPadCardAspectRatio)
                            .containerRelativeFrame(
                                .horizontal,
                                count: 4,
                                span: 3,
                                spacing: 20
                            )
                    case .wide:
                        ForEach(stories) { story in
                            storyUnit(
                                story,
                                isGrouped: false,
                                cardAspectRatio: Today布局.iPadCardAspectRatio
                            )
                            .containerRelativeFrame(
                                .horizontal,
                                count: 2,
                                span: 1,
                                spacing: 20
                            )
                        }

                        添加推荐卡片(cardAspectRatio: Today布局.iPadCardAspectRatio)
                            .containerRelativeFrame(
                                .horizontal,
                                count: 2,
                                span: 1,
                                spacing: 20
                            )
                    case .compact:
                        ForEach(Array(groups.enumerated()), id: \.offset) { _, stories in
                            if stories.count > 1 {
                                groupedStoryUnit(stories)
                            } else if let story = stories.first {
                                storyUnit(story, isGrouped: false)
                            }
                        }
                        // 宽度约为屏幕的七分之六，右边露出下一张
                        .containerRelativeFrame(
                            .horizontal,
                            count: 7,
                            span: 6,
                            spacing: 20
                        )

                        添加推荐卡片(cardAspectRatio: Today布局.cardAspectRatio)
                            .containerRelativeFrame(
                                .horizontal,
                                count: 7,
                                span: 6,
                                spacing: 20
                            )
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(
                .viewAligned(limitBehavior: .alwaysByOne)
            )
            .Today横向书架适配()
        } else if todayModel.isTodayUnavailable {
            平台内容不可用视图 {
                Label("Today不可用", systemImage: "doc.text.image")
            } description: {
                Text("开发者太懒了还没有准备今天的Today内容～")
            }
            .padding(24)
            .frame(maxWidth: .infinity, minHeight: 220)
            .background(
                Color.secondary.opacity(0.07),
                in: RoundedRectangle(cornerRadius: 20, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(Color.primary.opacity(0.10), lineWidth: 0.5)
            }
        } else if todayModel.isUnsupportedContent {
            平台内容不可用视图 {
                Label("Today不可用", systemImage: "doc.text.image")
            } description: {
                Text("更新到最新版本以查看此页面。")
            }
            .padding(24)
            .frame(maxWidth: .infinity, minHeight: 220)
            .background(
                Color.secondary.opacity(0.07),
                in: RoundedRectangle(cornerRadius: 20, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(Color.primary.opacity(0.10), lineWidth: 0.5)
            }
        } else if let errorMessage = todayModel.errorMessage {
            平台内容不可用视图 {
                Label("Today不可用", systemImage: "wifi.exclamationmark")
            } description: {
                Text(verbatim: errorMessage)
            } actions: {
                Button("重试") {
                    Task {
                        await todayModel.load(
                            localeIdentifier: locale.identifier,
                            previewDate: activePreviewDate,
                            connectEnabled: connectEnabled,
                            forceRefresh: true
                        )
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, minHeight: 220)
            .background(
                Color.secondary.opacity(0.07),
                in: RoundedRectangle(cornerRadius: 20, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(Color.primary.opacity(0.10), lineWidth: 0.5)
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("正在加载…")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(nil)
                .accessibilityElement(children: .combine)
                Today故事加载骨架列表(layout: loadingStoryShelfLayout)
            }
        }
    }

    private var storyShelfLayout: Today故事书架布局 {
        if usesDuoInnerPortraitLayout {
            return .duoPortrait
        }
        return usesWideTodayLayout ? .wide : .compact
    }

    private var loadingStoryShelfLayout: Today故事书架布局 {
        if usesDuoInnerPortraitLayout {
            return .duoPortrait
        }
        return usesWideTodayLayout ? .wide : .compact
    }

    /// 故事卡片架最后一张，打开推荐视觉小说页面。
    private func 添加推荐卡片(cardAspectRatio: CGFloat) -> some View {
        Today添加推荐卡片(cardAspectRatio: cardAspectRatio, usesWideLayout: usesWideTodayLayout) {
            显示Today推荐页面 = true
        }
    }

    @ViewBuilder
    private func groupedStoryUnit(_ stories: [Today故事], inBriefing: Bool = false) -> some View {
        let usesIPadStyle = usesWideTodayLayout
        let containerPadding = usesIPadStyle
            ? Today布局.iPadGroupedContainerPadding
            : Today布局.groupedContainerPadding
        let containerCornerRadius = usesIPadStyle
            ? Today布局.iPadGroupedContainerCornerRadius
            : Today布局.groupedContainerCornerRadius

        Group {
            if usesIPadStyle {
                HStack(alignment: .top, spacing: 20) {
                    ForEach(stories) { story in
                        storyUnit(
                            story,
                            isGrouped: true,
                            cardAspectRatio: Today布局.iPadCardAspectRatio,
                            inBriefing: inBriefing
                        )
                            .frame(maxWidth: .infinity)
                    }
                }
            } else {
                LazyVStack(spacing: Today布局.groupedContainerPadding) {
                    ForEach(stories) { story in
                        storyUnit(story, isGrouped: true, inBriefing: inBriefing)
                    }
                }
            }
        }
        .padding(containerPadding)
        .background(
            Color.secondary.opacity(0.14),
            in: RoundedRectangle(
                cornerRadius: containerCornerRadius,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: containerCornerRadius,
                style: .continuous
            )
            .stroke(
                Color.primary.opacity(0.10),
                lineWidth: 0.5
            )
        }
    }

    private func storyGroups(from stories: [Today故事]) -> [[Today故事]] {
        var groups: [[Today故事]] = []

        for story in stories {
            guard let groupID = story.groupID?.trimmingCharacters(
                in: .whitespacesAndNewlines
            ), !groupID.isEmpty else {
                groups.append([story])
                continue
            }

            if let lastGroupID = groups.last?.first?.groupID?.trimmingCharacters(
                in: .whitespacesAndNewlines
            ), lastGroupID == groupID {
                groups[groups.count - 1].append(story)
            } else {
                groups.append([story])
            }
        }

        return groups
    }

    @ViewBuilder
    /// - Parameter inBriefing: 在每日简报里：点按后在简报里打开（介绍页叠在简报上、详情页在简报里推入），不关闭简报。
    private func storyUnit(
        _ story: Today故事,
        isGrouped: Bool,
        cardAspectRatio: CGFloat = Today布局.cardAspectRatio,
        inBriefing: Bool = false
    ) -> some View {
        let relatedItems = relatedItems(for: story)
        let imageURL = storyImageURL(for: story)
        let hasIntroduction = story.introduction != nil
        let transitionID = hasIntroduction
            ? introductionTransitionID(for: story)
            : storyDetailTransitionID(for: story)
        let transitionNamespace = inBriefing ? briefingNamespace : namespace
        let openStory: (() -> Void) = {
            switch (hasIntroduction, inBriefing) {
            case (true, false): selectedIntroductionStory = story
            case (false, false):
                if 需要Senkou(story) {
                    Senkou转场ID = storyDetailTransitionID(for: story)
                    显示Senkou订阅 = true
                } else {
                    selectedStoryDetailID = story.id
                }
            case (true, true): briefingIntroductionStory = story
            case (false, true):
                if 需要Senkou(story) {
                    Senkou转场ID = storyDetailTransitionID(for: story)
                    简报显示Senkou订阅 = true
                } else {
                    briefingStoryDetailID = story.id
                }
            }
        }
        let accessibilityHint = hasIntroduction ? "查看Today介绍" : "查看详情"
        let cornerRadius = usesWideTodayLayout
            ? (isGrouped
                ? Today布局.iPadGroupedCardCornerRadius
                : Today布局.iPadStoryCornerRadius)
            : (isGrouped
                ? Today布局.groupedCardCornerRadius
                : Today布局.storyCornerRadius)
        let relatedContentHeight = Today布局.relatedContentHeight(
            itemCount: relatedItems.count
        )
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                Today故事卡片(
                    story: story,
                    description: storyDescription(for: story),
                    attachedToRelatedContent: true,
                    cardAspectRatio: cardAspectRatio,
                    cornerRadius: cornerRadius,
                    transitionSourceID: transitionID,
                    transitionNamespace: transitionNamespace,
                    onOpen: openStory,
                    openAccessibilityHint: accessibilityHint
                )

                Color.clear
                    .frame(
                        height: relatedContentHeight
                            + Today布局.relatedGlassInset
                    )
            }

            relatedLinks(
                for: story,
                items: relatedItems,
                cornerRadius: cornerRadius,
                transitionNamespace: transitionNamespace
            )
        }
        .background {
            let coverBackground = Today故事封面背景(
                url: imageURL,
                relatedItemCount: relatedItems.count,
                cardAspectRatio: story.video == nil
                    ? cardAspectRatio
                    : Today布局.videoCardAspectRatio,
                bottomContentHeight: relatedContentHeight
                    + Today布局.relatedGlassInset
            )

            if story.video == nil {
                coverBackground
                    .matchedTransitionSource(
                        id: transitionID,
                        in: transitionNamespace
                    )
            } else {
                coverBackground
            }
        }
        .平台卡片容器(
            background: isGrouped
                ? Color.平台系统背景
                : Color.secondary.opacity(0.07),
            stroke: Color.primary.opacity(0.08),
            cornerRadius: cornerRadius,
            lightModeShadowOpacity: 0,
            shadowRadius: 18,
            shadowY: 0
        )
    }

    /// 视觉小说的推荐需要登录 VNDB；动画、漫画与轻小说按本地资料库推荐，不需要。
    private var showsRecommendations: Bool {
        recommendationPreferenceAnalysisEnabled
            && !enabledContentTypes.isEmpty
            && !library.条目.isEmpty
    }

    private var enabledContentTypes: Set<作品类型> {
        // “显示类型”只影响搜索结果，Today 显示所有类型；隐藏延迟免费功能时只有视觉小说
        senkou.隐藏延迟免费功能 ? [.visualNovel] : Set(作品类型.allCases)
    }

    private var todayHasResolved: Bool {
        todayModel.feed != nil
            || todayModel.isTodayUnavailable
            || todayModel.isUnsupportedContent
            || todayModel.errorMessage != nil
    }

    /// Debug 构建带 `-TodayBriefingSample` 启动参数、又没有真实推荐时，用示例作品预览“为你推荐”。
    private var sampleRecommendations: [为你推荐条目]? {
        #if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("-TodayBriefingSample"),
              recommendationModel.recommendations.isEmpty else { return nil }
        return [预览数据.芙莉莲, 预览数据.孤独摇滚, 预览数据.药屋少女, 预览数据.我推的孩子, 预览数据.狼与香辛料, 预览数据.剑风传奇]
            .map { work in
                .作品(作品推荐项(
                    作品: 作品搜索结果(
                        id: 作品搜索结果.编号(类型: work.类型, malID: work.malID),
                        类型: work.类型,
                        malID: work.malID,
                        aniListID: work.aniListID,
                        标题: work.罗马字,
                        多语言标题: work.多语言标题,
                        封面: work.封面,
                        年份: work.发行日期.flatMap { Int($0.prefix(4)) }
                    ),
                    分数: 1
                ))
            }
        #else
        return nil
        #endif
    }

    private static func briefingDate() -> String {
        Today放送表模型.日历.startOfDay(for: Date()).formatted(.iso8601.year().month().day())
    }

    private var briefingDigest: [Today摘要] {
        let digest = todayModel.feed?.digest ?? []
        #if DEBUG
        if digest.isEmpty, usesBriefingSample {
            return Today摘要.示例
        }
        #endif
        return digest
    }

    /// 简报第二页：当天的Today卡片从上到下排列，宽度占满，不显示推荐入口卡片。
    @ViewBuilder
    private var briefingStories: some View {
        if let feed = todayModel.feed {
            VStack(spacing: 20) {
                ForEach(Array(storyGroups(from: visibleStories(feed)).enumerated()), id: \.offset) { _, stories in
                    if stories.count > 1 {
                        groupedStoryUnit(stories, inBriefing: true)
                    } else if let story = stories.first {
                        storyUnit(story, isGrouped: false, inBriefing: true)
                    }
                }
            }
        }
    }

    /// 看完或点按关闭都算看过今天的简报。
    private func briefingDismissed() {
        briefingLastDate = Self.briefingDate()
    }

    private var usesBriefingSample: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-TodayBriefingSample")
        #else
        false
        #endif
    }

    /// 播出表（今日更新也用它）与今日生日。各自按日期和有效期判断是否需要重新请求。
    private func loadScheduleSections() async {
        guard !Self.isRunningForPreviews else { return }
        let types = enabledContentTypes
        await library.等待载入()
        let entries = library.条目
        let sample = usesBriefingSample
        await withTaskGroup(of: Void.self) { group in
            if types.contains(.anime) {
                group.addTask { await Today放送表模型.shared.载入() }
            }
            group.addTask { await Today资料库生日模型.shared.载入(资料库: entries, 类型: types) }
            // Debug 预览：资料库里没有角色时用较受欢迎的角色代替
            if sample {
                group.addTask { await Today生日模型.shared.载入(类型: types) }
            }
        }
    }

    private func loadCachedRecommendations() async {
        guard showsRecommendations,
              !Self.isRunningForPreviews else {
            return
        }
        await recommendationModel.loadRecommendations(
            类型: enabledContentTypes,
            包含成人内容: !contentFilterEnabled
        )
    }

    private func loadRecentDatedEvents(
        forceRefresh: Bool = false
    ) async {
        guard Today显示配置.显示最近活动板块 else { return }
        await eventModel.loadForLibrary(
            token: auth.token,
            userID: auth.userID,
            forceRefresh: forceRefresh
        )
    }

    private func loadRelatedNamesIfAvailable() async {
        guard let feed = todayModel.feed else { return }
        await relatedNameModel.load(stories: feed.stories)
    }

    private func storyImageURL(for story: Today故事) -> URL? {
        if let workID = story.workID {
            return story.image?.url ?? relatedNameModel.workNames[workID]?.封面.flatMap(URL.init(string:))
        }
        return story.image?.url
            ?? relatedNameModel.visualNovelNames[story.visualNovelID]?.imageURL
    }

    /// 关闭的作品类型的故事不显示。
    private func visibleStories(_ feed: Today内容) -> [Today故事] {
        feed.stories.filter { enabledContentTypes.contains($0.作品类型) }
    }

    private func introductionTransitionID(for story: Today故事) -> String {
        "today.introduction.\(story.id)"
    }

    private func storyDetailTransitionID(for story: Today故事) -> String {
        "today.detail.\(story.id)"
    }

    private func storyDescription(for story: Today故事) -> AttributedString {
        let baseDescription = AttributedString(story.description)
        guard let character = story.related.first(where: { $0.type == .character }) else {
            return baseDescription
        }

        let matchedName = [character.title, character.original]
            .compactMap { $0 }
            .first { !$0.isEmpty && story.description.contains($0) }
        guard let matchedName,
              let range = story.description.range(of: matchedName) else {
            return baseDescription
        }

        let metadata = relatedNameModel.characterNames[character.id]
        let displayedCharacterName = 人物名称工具.显示名称(
            name: metadata?.name ?? character.title,
            original: metadata?.original ?? character.original,
            偏好: staffNameLang
        )
        func surroundingText(_ text: String) -> AttributedString {
            var result = AttributedString(text)
            result.font = .system(.title3, weight: .bold)
            return result
        }

        var result = surroundingText(String(story.description[..<range.lowerBound]))
        result.append(
            标题工具.生成富文本(
                文本: displayedCharacterName,
                isJapanese: staffNameLang == .original,
                基础大小: staffNameLang == .original
                    ? Today字体.birthdayJapaneseSize
                    : 20,
                是粗体: true,
                日文字体名称: "HiraginoSans-W6",
                系统字体粗细: .bold,
                语言来源已知: false,
                空格视为日语: true
            )
        )
        result.append(surroundingText(String(story.description[range.upperBound...])))
        return result
    }

    @ViewBuilder
    private func relatedLinks(
        for story: Today故事,
        items relatedItems: [Today关联内容],
        cornerRadius: CGFloat,
        transitionNamespace: Namespace.ID
    ) -> some View {
        let contentHeight = Today布局.relatedContentHeight(
            itemCount: relatedItems.count
        )
        let glassRowHeight = Today布局.relatedGlassRowHeight(
            itemCount: relatedItems.count
        )
        VStack(spacing: 0) {
            ForEach(Array(relatedItems.enumerated()), id: \.element.id) {
                index,
                item in
                HStack(spacing: 12) {
                    Image(systemName: relatedIcon(for: item.type))
                        .font(.headline)
                        .foregroundStyle(relatedGlassPrimaryColor.opacity(0.9))
                        .frame(width: 24)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(relatedLabel(for: item.type))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(relatedGlassPrimaryColor.opacity(0.78))

                        relatedName(for: item)
                            .foregroundStyle(relatedGlassPrimaryColor)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    Senkou导航链接(需要订阅: item.type.作品类型.map { $0 != .visualNovel } ?? false) {
                        relatedDestination(item, story: story)
                    } label: {
                        Text("查看")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(relatedGlassPrimaryColor)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 7)
                            .background(
                                relatedGlassPrimaryColor.opacity(0.18),
                                in: Capsule()
                            )
                            .overlay {
                                Capsule()
                                    .stroke(
                                        relatedGlassPrimaryColor.opacity(0.24),
                                        lineWidth: 0.5
                                    )
                            }
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .frame(height: glassRowHeight)

                if index < relatedItems.count - 1 {
                    Rectangle()
                        .fill(relatedGlassPrimaryColor.opacity(0.22))
                        .frame(height: Today布局.relatedDividerHeight)
                        .padding(.leading, 52)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: contentHeight)
        .沉浸详情玻璃(
            immersiveDetailAppearance,
            in: RoundedRectangle(
                cornerRadius: max(
                    cornerRadius - Today布局.relatedGlassInset,
                    0
                ),
                style: .continuous
            )
        )
        .padding(.horizontal, Today布局.relatedGlassInset)
        .padding(.bottom, Today布局.relatedGlassInset)
    }

    private func relatedItems(for story: Today故事) -> [Today关联内容] {
        let items = story.related.filter { item in
            !senkou.隐藏延迟免费功能 || item.type.作品类型.map { $0 == .visualNovel } ?? true
        }
        if items.contains(where: {
            $0.type == story.主关联类型 && $0.id == story.主作品ID
        }) {
            return items
        }

        return [
            Today关联内容(
                type: story.主关联类型,
                id: story.主作品ID,
                title: story.accessibilityTitle,
                original: nil
            )
        ] + items
    }

    @ViewBuilder
    private func relatedName(for item: Today关联内容) -> some View {
        switch item.type {
        case .visualNovel:
            let metadata = relatedNameModel.visualNovelNames[item.id]
            let title = 标题工具.获取主标题(
                titles: metadata?.titles,
                defaultTitle: metadata?.title ?? item.title,
                偏好: preferredTitleLang,
                回退: fallbackTitleLang,
                允许非官方: allowUnofficialTitles
            )
            多语言列表文本(
                title,
                层级: .主标题,
                日文字体名称: "HiraginoSans-W6",
                系统字体粗细: .bold,
                语言来源已知: title.languageCode != nil
            )
        case .character:
            let metadata = relatedNameModel.characterNames[item.id]
            let name = 人物名称工具.显示名称(
                name: metadata?.name ?? item.title,
                original: metadata?.original ?? item.original,
                偏好: staffNameLang
            )
            多语言列表文本(
                文本: name,
                isJapanese: staffNameLang == .original,
                层级: .主标题,
                日文字体名称: "HiraginoSans-W6",
                系统字体粗细: .bold,
                语言来源已知: false,
                空格视为日语: true
            )
        case .anime, .manga, .lightNovel:
            let metadata = relatedNameModel.workNames[item.id]
            let title = 标题工具.获取主标题(
                titles: metadata?.多语言标题,
                defaultTitle: metadata?.标题 ?? item.title,
                偏好: preferredTitleLang,
                回退: fallbackTitleLang,
                允许非官方: allowUnofficialTitles
            )
            多语言列表文本(
                title,
                层级: .主标题,
                日文字体名称: "HiraginoSans-W6",
                系统字体粗细: .bold,
                语言来源已知: title.languageCode != nil
            )
        }
    }

    /// 动画、漫画与轻小说的详情页。
    @ViewBuilder
    private func workDestination(id: String, title: String) -> some View {
        if let metadata = relatedNameModel.workNames[id] {
            作品详情(目标: metadata.详情目标)
        } else if let parsed = 作品搜索结果.解析(id) {
            作品详情(目标: 作品详情目标(
                kind: parsed.类型 == .anime ? .anime : .manga,
                malID: parsed.malID,
                标题: title,
                封面: nil,
                aniListID: parsed.aniListID,
                bangumiID: parsed.bangumiID,
                类型: parsed.类型
            ))
        } else {
            平台内容不可用视图("Today不可用", systemImage: "doc.text.image")
        }
    }

    @ViewBuilder
    private func relatedDestination(
        _ item: Today关联内容,
        story: Today故事
    ) -> some View {
        switch item.type {
        case .visualNovel:
            let metadata = relatedNameModel.visualNovelNames[item.id]
            视觉小说详情(
                vnID: item.id,
                auth: auth,
                initialTitle: metadata?.title ?? item.title,
                initialTitles: metadata?.titles,
                initialImageURL: metadata?.imageURL?.absoluteString
                    ?? storyImageURL(for: story)?.absoluteString,
                initialImageDimensions: metadata?.imageDimensions
            )
        case .character:
            let metadata = relatedNameModel.characterNames[item.id]
            角色详情(
                characterID: item.id,
                auth: auth,
                initialName: metadata?.name ?? item.title,
                initialOriginal: metadata?.original ?? item.original,
                initialImage: nil
            )
        case .anime, .manga, .lightNovel:
            workDestination(id: item.id, title: item.title)
        }
    }

    private func relatedIcon(for type: Today关联类型) -> String {
        switch type {
        case .character: "person.crop.rectangle.stack"
        default: type.作品类型?.symbolName ?? 作品类型.visualNovel.symbolName
        }
    }

    private func relatedLabel(
        for type: Today关联类型
    ) -> LocalizedStringKey {
        switch type {
        case .character: "相关角色"
        default: "相关作品"
        }
    }

    @ViewBuilder
    private func storyVisualNovelDestination(
        _ story: Today故事
    ) -> some View {
        if let workID = story.workID {
            workDestination(id: workID, title: story.accessibilityTitle)
        } else {
            storyVisualNovelDetail(story)
        }
    }

    private func storyVisualNovelDetail(
        _ story: Today故事
    ) -> some View {
        let metadata = relatedNameModel.visualNovelNames[story.visualNovelID]
        return 视觉小说详情(
            vnID: story.visualNovelID,
            auth: auth,
            initialTitle: metadata?.title ?? story.accessibilityTitle,
            initialTitles: metadata?.titles,
            initialImageURL: metadata?.imageURL?.absoluteString
                ?? storyImageURL(for: story)?.absoluteString,
            initialImageDimensions: metadata?.imageDimensions
        )
    }
}

/// Today故事卡片架最后一张，打开推荐视觉小说页面；高度与只有一条相关链接的故事卡片对齐。
struct Today添加推荐卡片: View {
    let cardAspectRatio: CGFloat
    let usesWideLayout: Bool
    let action: () -> Void

    var body: some View {
        let cornerRadius = usesWideLayout
            ? Today布局.iPadStoryCornerRadius
            : Today布局.storyCornerRadius

        Button(action: action) {
            VStack(spacing: 0) {
                Color.clear
                    .aspectRatio(cardAspectRatio, contentMode: .fit)
                Color.clear
                    .frame(
                        height: Today布局.relatedContentHeight(itemCount: 1)
                            + Today布局.relatedGlassInset
                    )
            }
            .overlay {
                VStack(spacing: 14) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(.tint)

                    VStack(spacing: 6) {
                        Text("推荐作品")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.primary)

                        Text("用更多的视觉小说把Today填满吧～")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.center)
                }
                .padding(24)
            }
            .contentShape(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .平台卡片容器(
            background: Color.secondary.opacity(0.07),
            stroke: Color.primary.opacity(0.08),
            cornerRadius: cornerRadius,
            lightModeShadowOpacity: 0,
            shadowRadius: 18,
            shadowY: 0
        )
        .accessibilityHint("打开推荐作品页面")
    }
}

struct Today故事加载骨架列表: View {
    let layout: Today故事书架布局

    var body: some View {
        switch layout {
        case .duoPortrait:
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 20) {
                    ForEach(
                        Array([1, 2, 1, 1].enumerated()),
                        id: \.offset
                    ) { _, relatedItemCount in
                        Today故事加载骨架卡片(
                            relatedItemCount: relatedItemCount,
                            cardAspectRatio: Today布局.iPadCardAspectRatio,
                            cornerRadius: Today布局.iPadStoryCornerRadius
                        )
                        .containerRelativeFrame(
                            .horizontal,
                            count: 4,
                            span: 3,
                            spacing: 20
                        )
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(
                .viewAligned(limitBehavior: .alwaysByOne)
            )
            .Today横向书架适配()
        case .wide:
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 20) {
                    ForEach(
                        Array([1, 2, 1, 1].enumerated()),
                        id: \.offset
                    ) { _, relatedItemCount in
                        Today故事加载骨架卡片(
                            relatedItemCount: relatedItemCount,
                            cardAspectRatio: Today布局.iPadCardAspectRatio,
                            cornerRadius: Today布局.iPadStoryCornerRadius
                        )
                        .containerRelativeFrame(
                            .horizontal,
                            count: 2,
                            span: 1,
                            spacing: 20
                        )
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(
                .viewAligned(limitBehavior: .alwaysByOne)
            )
            .Today横向书架适配()
        case .compact:
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 20) {
                    Today故事加载骨架卡片(relatedItemCount: 1)
                        .containerRelativeFrame(.horizontal, count: 7, span: 6, spacing: 20)
                    Today故事加载骨架卡片(relatedItemCount: 2)
                        .containerRelativeFrame(.horizontal, count: 7, span: 6, spacing: 20)
                    groupedSkeleton
                        .containerRelativeFrame(.horizontal, count: 7, span: 6, spacing: 20)
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByOne))
            .Today横向书架适配()
        }
    }

    @ViewBuilder
    private var groupedSkeleton: some View {
        let containerPadding = layout.usesWideCardStyle
            ? Today布局.iPadGroupedContainerPadding
            : Today布局.groupedContainerPadding
        let containerCornerRadius = layout.usesWideCardStyle
            ? Today布局.iPadGroupedContainerCornerRadius
            : Today布局.groupedContainerCornerRadius

        Group {
            if layout.usesWideCardStyle {
                HStack(alignment: .top, spacing: 20) {
                    groupedSkeletonCard
                    groupedSkeletonCard
                }
            } else {
                verticalGroupedSkeletonContent
            }
        }
        .padding(containerPadding)
        .background(
            Color.secondary.opacity(0.14),
            in: RoundedRectangle(
                cornerRadius: containerCornerRadius,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: containerCornerRadius,
                style: .continuous
            )
                .stroke(Color.primary.opacity(0.10), lineWidth: 0.5)
        }
    }

    private var groupedSkeletonCard: some View {
        Today故事加载骨架卡片(
            relatedItemCount: 1,
            isGrouped: true,
            cardAspectRatio: layout.usesWideCardStyle
                ? Today布局.iPadCardAspectRatio
                : Today布局.cardAspectRatio,
            cornerRadius: layout.usesWideCardStyle
                ? Today布局.iPadGroupedCardCornerRadius
                : Today布局.groupedCardCornerRadius
        )
        .frame(maxWidth: .infinity)
    }

    private var verticalGroupedSkeletonContent: some View {
        VStack(spacing: Today布局.groupedContainerPadding) {
            groupedSkeletonCard
            groupedSkeletonCard
        }
    }
}

struct Today故事加载骨架卡片: View {
    let relatedItemCount: Int
    var isGrouped = false
    var cardAspectRatio: CGFloat = Today布局.cardAspectRatio
    var cornerRadius: CGFloat = Today布局.storyCornerRadius

    var body: some View {
        let relatedContentHeight = Today布局.relatedContentHeight(
            itemCount: relatedItemCount
        )
        let relatedGlassRowHeight = Today布局.relatedGlassRowHeight(
            itemCount: relatedItemCount
        )

        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 0) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color.secondary.opacity(0.24))
                        .frame(width: 88, height: 14)

                    Spacer(minLength: 0)

                    VStack(alignment: .leading, spacing: 7) {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(Color.secondary.opacity(0.24))
                            .frame(maxWidth: 250)
                            .frame(height: 19)
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(Color.secondary.opacity(0.20))
                            .frame(maxWidth: 180)
                            .frame(height: 19)
                    }
                }
                .padding(18)
            }
            .aspectRatio(cardAspectRatio, contentMode: .fit)
            // 同一书架的卡片一样高：相关作品多的卡片封面区会变矮，等比缩小后宽度也会变窄，
            // 底色铺满整张卡片的宽度、占位条靠左，免得左边露出一条浅色
            .frame(maxWidth: .infinity, alignment: .leading)
            // 用视图作背景：样式背景会套用卡片容器的圆角，封面区底部两角会变圆
            .background { Color.secondary.opacity(0.12) }

            ZStack(alignment: .bottom) {
                Color.secondary.opacity(0.12)

                VStack(spacing: 0) {
                    ForEach(0..<relatedItemCount, id: \.self) { index in
                        if index > 0 {
                            Rectangle()
                                .fill(Color.primary.opacity(0.12))
                                .frame(height: Today布局.relatedDividerHeight)
                                .padding(.leading, 52)
                        }

                        HStack(spacing: 12) {
                            Circle()
                                .fill(Color.secondary.opacity(0.28))
                                .frame(width: 24, height: 24)

                            VStack(alignment: .leading, spacing: 6) {
                                RoundedRectangle(
                                    cornerRadius: 4,
                                    style: .continuous
                                )
                                .fill(Color.secondary.opacity(0.28))
                                .frame(width: 60, height: 11)
                                RoundedRectangle(
                                    cornerRadius: 4,
                                    style: .continuous
                                )
                                .fill(Color.secondary.opacity(0.34))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .frame(height: 15)
                            }

                            Spacer(minLength: 8)

                            RoundedRectangle(
                                cornerRadius: 12,
                                style: .continuous
                            )
                            .fill(Color.secondary.opacity(0.24))
                            .frame(width: 52, height: 30)
                        }
                        .padding(.horizontal, 16)
                        .frame(height: relatedGlassRowHeight)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: relatedContentHeight)
                .background(
                    Color.secondary.opacity(0.10),
                    in: RoundedRectangle(
                        cornerRadius: max(
                            cornerRadius - Today布局.relatedGlassInset,
                            0
                        ),
                        style: .continuous
                    )
                )
                .padding(.horizontal, Today布局.relatedGlassInset)
                .padding(.bottom, Today布局.relatedGlassInset)
            }
            .frame(maxWidth: .infinity)
            .frame(height: relatedContentHeight + Today布局.relatedGlassInset)
        }
        .平台卡片容器(
            background: isGrouped
                ? Color.平台系统背景
                : Color.secondary.opacity(0.07),
            stroke: Color.primary.opacity(0.08),
            cornerRadius: cornerRadius,
            lightModeShadowOpacity: 0,
            shadowRadius: 18,
            shadowY: 0
        )
    }
}

/// Today卡片与每日摘要的介绍页：顶部是封面（向下渐淡、模糊），下面是 Markdown 正文。

#Preview {
    NavigationStack {
        Today页面()
    }
    .environmentObject(用户登录(previewing: true))
    .environmentObject(Bangumi账户(previewing: true))
    .environmentObject(MyAnimeList账户(previewing: true))
}

#if DEBUG
#Preview("Today：推荐视觉小说卡片") {
    ScrollView {
        Today添加推荐卡片(cardAspectRatio: Today布局.cardAspectRatio, usesWideLayout: false) {}
            .padding(20)
    }
}

#Preview("Today：推荐视觉小说卡片（iPad）", traits: .landscapeLeft) {
    ScrollView {
        Today添加推荐卡片(cardAspectRatio: Today布局.iPadCardAspectRatio, usesWideLayout: true) {}
            .frame(maxWidth: 520)
            .padding(20)
    }
}
#endif

nonisolated struct Today横向排版: Equatable, Sendable {
    var 宽度: CGFloat
    var 左留白: CGFloat
    var 右留白: CGFloat
}

/// 按排版设置宽度和左右留白
struct Today横向排版修饰: ViewModifier {
    var 排版: Today横向排版
    let 固定宽度: Bool

    func body(content: Content) -> some View {
        content
            .frame(width: 固定宽度 ? 排版.宽度 : nil)
            .environment(\.横向书架前导延伸, 排版.左留白)
            .padding(.leading, 排版.左留白)
            .padding(.trailing, 排版.右留白)
    }
}

/// 读取窗口控制按钮（iPad 窗口模式左上角的红绿灯）在顶部比安全区多占的高度。SwiftUI 没有现成的值，
/// 用 UIKit 的布局区域：纵向避让角落的安全区减去普通安全区。
struct 窗口控制留白读取: UIViewRepresentable {
    let 变化: (CGFloat) -> Void

    func makeUIView(context: Context) -> 读取视图 {
        let view = 读取视图()
        view.isUserInteractionEnabled = false
        view.变化 = 变化
        return view
    }

    func updateUIView(_ view: 读取视图, context: Context) {
        view.变化 = 变化
    }

    final class 读取视图: UIView {
        var 变化: ((CGFloat) -> Void)?
        private var 上次: CGFloat?

        override func layoutSubviews() {
            super.layoutSubviews()
            读取()
        }

        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            读取()
        }

        private func 读取() {
            var 留白: CGFloat = 0
            if #available(iOS 26.0, *), window != nil {
                let 避让 = edgeInsets(for: .safeArea(cornerAdaptation: .vertical))
                留白 = max(避让.top - safeAreaInsets.top, 0).rounded()
            }
            guard 留白 != 上次 else { return }
            上次 = 留白
            // 布局过程中不改 SwiftUI 状态
            DispatchQueue.main.async { [变化] in 变化?(留白) }
        }
    }
}

#if DEBUG
/// 临时排查 Today 下拉后停顿并瞬移回去的只读探针（排查完即删）。
private struct Today临时滚动探针: View {
    @Environment(\.refresh) private var refreshAction

    var body: some View {
        Today临时滚动探针视图(hasEnvRefresh: refreshAction != nil)
    }
}

private struct Today临时滚动探针视图: UIViewRepresentable {
    let hasEnvRefresh: Bool

    func makeUIView(context: Context) -> 探针UIView {
        let view = 探针UIView()
        view.hasEnvRefresh = hasEnvRefresh
        return view
    }

    func updateUIView(_ uiView: 探针UIView, context: Context) {
        if uiView.hasEnvRefresh != hasEnvRefresh {
            uiView.hasEnvRefresh = hasEnvRefresh
            print("[TodayScrollProbe] envRefresh changed -> \(hasEnvRefresh)")
        }
        uiView.绑定()
    }

    static func dismantleUIView(_ uiView: 探针UIView, coordinator: ()) {
        uiView.解绑()
    }

    final class 探针UIView: UIView {
        var hasEnvRefresh = false
        private weak var scrollView: UIScrollView?
        private var offsetObs: NSKeyValueObservation?
        private var adjInsetObs: NSKeyValueObservation?
        private var insetObs: NSKeyValueObservation?
        private var rcObs: NSKeyValueObservation?
        private var lastFromTop: CGFloat = 0
        private var lastLogTime: TimeInterval = 0
        private var t0: TimeInterval = ProcessInfo.processInfo.systemUptime

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            backgroundColor = .clear
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil {
                解绑()
            } else {
                绑定()
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            绑定()
        }

        func 绑定() {
            guard window != nil else { return }
            guard let sv = 查找滚动视图() else { return }
            guard scrollView !== sv else { return }
            解绑()
            scrollView = sv
            t0 = ProcessInfo.processInfo.systemUptime
            lastFromTop = sv.contentOffset.y + sv.adjustedContentInset.top

            let rcDesc = 描述刷新控件(sv.refreshControl)
            let subviewsDesc = sv.subviews.map { "\(type(of: $0))(\(Int($0.frame.origin.y)),\(Int($0.frame.height)))" }.joined(separator: ", ")
            print("[TodayScrollProbe] ATTACH os=\(UIDevice.current.systemVersion) model=\(UIDevice.current.model) sv=\(type(of: sv)) envRefresh=\(hasEnvRefresh) rc=\(rcDesc) bV=\(sv.bouncesVertically) aBV=\(sv.alwaysBounceVertical) offY=\(fmt(sv.contentOffset.y)) insetTop=\(fmt(sv.contentInset.top)) adjTop=\(fmt(sv.adjustedContentInset.top)) subviews=[\(subviewsDesc)]")

            sv.panGestureRecognizer.addTarget(self, action: #selector(处理拖动(_:)))
            offsetObs = sv.observe(\.contentOffset, options: [.new]) { [weak self] sv, _ in
                guard Thread.isMainThread else { return }
                MainActor.assumeIsolated { self?.记录偏移(sv) }
            }
            adjInsetObs = sv.observe(\.adjustedContentInset, options: [.new]) { [weak self] sv, _ in
                guard Thread.isMainThread else { return }
                MainActor.assumeIsolated { self?.记录状态("ADJ_INSET", sv) }
            }
            insetObs = sv.observe(\.contentInset, options: [.new]) { [weak self] sv, _ in
                guard Thread.isMainThread else { return }
                MainActor.assumeIsolated { self?.记录状态("INSET", sv) }
            }
            rcObs = sv.observe(\.refreshControl, options: [.new]) { [weak self] sv, _ in
                guard Thread.isMainThread else { return }
                MainActor.assumeIsolated { self?.记录状态("RC_CHANGE", sv) }
            }
        }

        func 解绑() {
            offsetObs?.invalidate()
            offsetObs = nil
            adjInsetObs?.invalidate()
            adjInsetObs = nil
            insetObs?.invalidate()
            insetObs = nil
            rcObs?.invalidate()
            rcObs = nil
            scrollView?.panGestureRecognizer.removeTarget(self, action: #selector(处理拖动(_:)))
            scrollView = nil
        }

        @objc private func 处理拖动(_ gesture: UIPanGestureRecognizer) {
            guard let sv = scrollView else { return }
            switch gesture.state {
            case .began, .ended, .cancelled:
                记录状态("PAN_\(gesture.state.rawValue)", sv)
            default:
                break
            }
        }

        private func 记录偏移(_ sv: UIScrollView) {
            let fromTop = sv.contentOffset.y + sv.adjustedContentInset.top
            let delta = fromTop - lastFromTop
            let now = ProcessInfo.processInfo.systemUptime
            let isNegativeRegion = fromTop < -1 || lastFromTop < -1
            let bigJump = abs(delta) >= 18 && !sv.isTracking && !sv.isDragging

            if bigJump {
                记录状态("JUMP(d=\(fmt(delta)))", sv)
                let stack = Thread.callStackSymbols.prefix(12).joined(separator: "\n  ")
                print("[TodayScrollProbe] JUMP_STACK:\n  \(stack)")
                lastFromTop = fromTop
                lastLogTime = now
                return
            }

            if isNegativeRegion && (abs(delta) >= 8 || now - lastLogTime >= 0.12) {
                记录状态("PULL", sv)
                lastFromTop = fromTop
                lastLogTime = now
            } else if abs(delta) >= 2 && !isNegativeRegion && lastFromTop < -1 {
                记录状态("SETTLED", sv)
                lastFromTop = fromTop
                lastLogTime = now
            }
        }

        private func 记录状态(_ tag: String, _ sv: UIScrollView) {
            let dt = ProcessInfo.processInfo.systemUptime - t0
            let fromTop = sv.contentOffset.y + sv.adjustedContentInset.top
            let rcDesc = 描述刷新控件(sv.refreshControl)
            let anyRefreshChild = sv.subviews.first { $0 is UIRefreshControl }.map { 描述刷新控件($0 as? UIRefreshControl) } ?? "none"
            print("[TodayScrollProbe] +\(String(format: "%.3f", dt))s \(tag) fromTop=\(fmt(fromTop)) offY=\(fmt(sv.contentOffset.y)) insetTop=\(fmt(sv.contentInset.top)) adjTop=\(fmt(sv.adjustedContentInset.top)) track=\(sv.isTracking ? 1 : 0) drag=\(sv.isDragging ? 1 : 0) decel=\(sv.isDecelerating ? 1 : 0) rc=\(rcDesc) childRC=\(anyRefreshChild)")
        }

        private func 描述刷新控件(_ rc: UIRefreshControl?) -> String {
            guard let rc else { return "nil" }
            return "\(type(of: rc))(refreshing=\(rc.isRefreshing),hidden=\(rc.isHidden),alpha=\(fmt(rc.alpha)),frame=\(rc.frame))"
        }

        private func fmt(_ v: CGFloat) -> String {
            String(format: "%.1f", v)
        }

        private func 查找滚动视图() -> UIScrollView? {
            var current = superview
            while let view = current {
                if let sv = view as? UIScrollView { return sv }
                current = view.superview
            }
            return nil
        }
    }
}
#endif
