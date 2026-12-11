import SwiftUI

/// 某个标签、制作人员或会社的视觉小说，滚动到底时载入下一页。和搜索结果一样可以切换网格或列表（表格）。
struct Mac视觉小说一览: View {
    let 来源: 探索视觉小说来源
    let 标题: String

    @StateObject private var model: 探索分页视图模型
    @作品列表标题偏好读取 private var 标题偏好
    /// 与搜索结果共用（iOS 上制作人员与会社的作品一览也跟随搜索结果的列表设置）
    @AppStorage(App设置键.macSearchLayout) private var 布局: Mac显示方式 = .grid

    init(来源: 探索视觉小说来源, 标题: String) {
        self.来源 = 来源
        self.标题 = 标题
        _model = StateObject(wrappedValue: 探索分页视图模型(source: .visualNovel(来源)))
    }

    var body: some View {
        Group {
            if model.itemsAreEmpty, let error = model.errorMessage {
                Mac载入视图(正在载入: false, 错误: error, 重试: { Task { await model.loadFirstPage(forceRefresh: true) } }) { EmptyView() }
            } else if model.itemsAreEmpty, model.initialLoadState == .finished {
                ContentUnavailableView("没有作品", systemImage: "zipper.page")
            } else if 布局 == .list {
                Mac作品表格(行们: model.visualNovels.map { item in
                    Mac作品表格行(
                        id: item.id, 内容: 作品列表行内容(item, 标题: 标题偏好),
                        封面: item.image?.url, 色情: item.image?.sexual, 暴力: item.image?.violence,
                        路由: .视觉小说(item.Mac入口)
                    )
                }) {
                    if let last = model.visualNovels.last { model.loadMoreIfNeeded(currentID: last.id) }
                }
            } else {
                ScrollView {
                    LazyVGrid(columns: Mac网格.作品列, alignment: .leading, spacing: 22) {
                        ForEach(model.visualNovels) { item in
                            NavigationLink(value: Mac路由.视觉小说(item.Mac入口)) {
                                Mac作品卡片(
                                    封面: item.image?.url, 色情: item.image?.sexual, 暴力: item.image?.violence,
                                    标题: 标题偏好.主标题(item.详情多语言标题, 默认: item.title), 说明: item.Mac说明
                                )
                            }
                            .buttonStyle(.plain)
                            .onAppear { model.loadMoreIfNeeded(currentID: item.id) }
                        }
                    }
                    .padding(24)
                    if model.isInitialLoading || model.isLoadingMore {
                        ProgressView().controlSize(.small).padding()
                    }
                }
            }
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationTitle(标题)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Mac显示方式选择(方式: $布局) }
        }
        .task {
            if model.itemsAreEmpty { await model.loadFirstPage() }
        }
    }
}
