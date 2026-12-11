// 智能搜索的引擎、索引构建都在 Packages/Paper Intelligence 里（Debug 也按 -O 编译，搜索和构建索引不会慢几十倍），
// App 这边只负责模型文件放在哪里、名称库的静默更新，以及把详情解码成界面用的类型。
@_exported import PaperIntelligence

extension 智能搜索引擎 {
    /// App 用的引擎：模型文件由名称库在设备上构建（`智能搜索名称库更新`）；还没有能用的模型时先构建再读。
    nonisolated static let shared = 智能搜索引擎(
        模型URL: 智能搜索模型存储.模型URL,
        准备: { try await 智能搜索名称库更新.shared.确保模型() }
    )
}
