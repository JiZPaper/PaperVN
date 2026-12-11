import Foundation
import Observation
#if os(iOS) || os(visionOS)
import UIKit
#endif

/// 名称库静默更新：启动和回到前台时读取服务器清单（/names/manifest.json），只下载 sha256 有变化的分片，
/// 齐了以后在设备上重新构建模型文件，替换后搜索立即用上。不显示任何提示。
///
/// 分片和排序器按内容寻址：先找 App 内置的名称库（PaperVNNames.pvsn），再找下载过的，都没有才下载。
/// 构建出的模型记着用的是哪一版名称库（头里的 modelIdentifier），和要用的版本不同时才重新构建。
actor 智能搜索名称库更新 {
    static let shared = 智能搜索名称库更新()

    static let 清单地址 = URL(string: "https://papervn.jizpaper.com/names/manifest.json")!
    static let 文件地址 = URL(string: "https://papervn.jizpaper.com/names/")!
    /// 回到前台时最多每 30 分钟读取一次清单。
    private static let 检查间隔: TimeInterval = 30 * 60

    private var 上次检查: Date?
    private var 正在检查 = false
    private var 构建任务: Task<Void, Error>?
    private var 内置: 内置名称库文件?

    // MARK: 内置名称库

    /// "PVSN" | 版本 UInt32 | 头长度 UInt32 | 头 JSON {manifest, files: {文件名: [偏移, 长度]}} | 文件内容
    private final class 内置名称库文件: @unchecked Sendable {
        let 清单: 智能搜索名称库清单
        let 文件: [String: [Int]]
        let 映射: 只读映射文件

        init(url: URL) throws {
            映射 = try 只读映射文件(url: url)
            let 开头 = Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: 映射.起点), count: min(映射.长度, 1 << 20), deallocator: .none)
            guard 开头.count >= 12, 开头.prefix(4) == Data("PVSN".utf8) else { throw 智能搜索模型错误.文件无效 }
            let 头长度 = Int(开头[8]) | Int(开头[9]) << 8 | Int(开头[10]) << 16 | Int(开头[11]) << 24
            guard 12 + 头长度 <= 开头.count else { throw 智能搜索模型错误.文件无效 }
            struct 头: Decodable {
                let manifest: 智能搜索名称库清单
                let files: [String: [Int]]
            }
            let 头内容 = try JSONDecoder().decode(头.self, from: 开头[12..<(12 + 头长度)])
            清单 = 头内容.manifest
            文件 = 头内容.files
        }

        func 数据(_ 文件名: String) -> Data? {
            guard let 范围 = 文件[文件名], 范围.count == 2, 范围[0] + 范围[1] <= 映射.长度 else { return nil }
            return Data(bytes: 映射.起点 + 范围[0], count: 范围[1])
        }
    }

    private func 读取内置名称库() -> 内置名称库文件? {
        if let 内置 { return 内置 }
        guard let url = 智能搜索模型存储.内置名称库URL else { return nil }
        内置 = try? 内置名称库文件(url: url)
        return 内置
    }

    // MARK: 清单

    private func 下载的清单() -> 智能搜索名称库清单? {
        (try? Data(contentsOf: 智能搜索模型存储.下载清单URL)).flatMap { try? JSONDecoder().decode(智能搜索名称库清单.self, from: $0) }
    }

    /// 要用的名称库：下载的清单不比内置的旧时用下载的。
    func 当前清单() -> 智能搜索名称库清单? {
        let 内置 = 读取内置名称库()?.清单
        guard let 下载 = 下载的清单() else { return 内置 }
        guard let 内置 else { return 下载 }
        return 下载.时间 >= 内置.时间 ? 下载 : 内置
    }

    /// 分片或排序器的原始内容（压缩的）：先找内置的，再找下载的。
    private func 文件(_ 项: 智能搜索名称库清单.文件) -> Data? {
        if let 数据 = 读取内置名称库()?.数据(项.file) { return 数据 }
        let url = 智能搜索模型存储.分片目录.appendingPathComponent(项.file)
        return try? Data(contentsOf: url, options: .mappedIfSafe)
    }

    private func 有文件(_ 项: 智能搜索名称库清单.文件) -> Bool {
        读取内置名称库()?.文件[项.file] != nil
            || FileManager.default.fileExists(atPath: 智能搜索模型存储.分片目录.appendingPathComponent(项.file).path)
    }

    // MARK: 更新

    /// 读取服务器清单；有新版本时下载缺少的分片，齐了就重新构建。失败时下次再试，已下载的分片保留。
    func 检查更新(忽略间隔: Bool = false) async {
        if !忽略间隔, let 上次检查, Date.now.timeIntervalSince(上次检查) < Self.检查间隔 { return }
        guard !正在检查 else { return }
        正在检查 = true
        上次检查 = .now
        defer { 正在检查 = false }

        var request = URLRequest(url: Self.清单地址, timeoutInterval: 15)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let 服务器 = try? JSONDecoder().decode(智能搜索名称库清单.self, from: data),
              服务器.format == Int(智能搜索索引构建.格式版本),
              服务器.shards.count == 服务器.shardCount else { return }
        if let 当前 = 当前清单(), 当前.version == 服务器.version || 当前.时间 > 服务器.时间 {
            try? await 确保模型()
            return
        }
        do {
            try 智能搜索模型存储.创建目录()
            let 缺少 = ([服务器.ranker] + 服务器.shards).filter { !有文件($0) }
            try await withThrowingTaskGroup(of: Void.self) { group in
                var 剩下 = 缺少[...]
                // 同时下载 4 个
                for _ in 0..<min(4, 剩下.count) {
                    let 项 = 剩下.removeFirst()
                    group.addTask { try await Self.下载(项) }
                }
                while try await group.next() != nil {
                    if let 项 = 剩下.popFirst() {
                        group.addTask { try await Self.下载(项) }
                    }
                }
            }
            try data.write(to: 智能搜索模型存储.下载清单URL, options: .atomic)
        } catch {
            return
        }
        try? await 确保模型()
    }

    /// 下载一个分片：解压后的 sha256 对上才保存。
    private static func 下载(_ 项: 智能搜索名称库清单.文件) async throws {
        let url = 文件地址.appendingPathComponent(项.file)
        let (data, response) = try await URLSession.shared.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              智能搜索索引构建.sha256(try 智能搜索索引构建.解压(data)) == 项.sha256 else {
            throw 智能搜索模型错误.服务器响应无效
        }
        let 目标 = 智能搜索模型存储.分片目录.appendingPathComponent(项.file)
        try data.write(to: 目标, options: .atomic)
    }

    // MARK: 构建

    /// 模型文件不是当前名称库构建的（或者还没有）时构建，完成后才返回。正在构建时等它完成。
    func 确保模型() async throws {
        if let 构建任务 {
            try await 构建任务.value
            return
        }
        guard let 清单 = 当前清单() else { throw 智能搜索模型错误.文件无效 }
        if 智能搜索模型存储.读取标识(智能搜索模型存储.模型URL) == 清单.version { return }
        let 文件表 = Dictionary(([清单.ranker] + 清单.shards).compactMap { 项 in 文件(项).map { (项.file, $0) } }) { a, _ in a }
        guard 文件表.count == 清单.shards.count + 1 else { throw 智能搜索模型错误.文件无效 }
        let 任务 = Task.detached(priority: .utility) {
            await MainActor.run { 智能搜索模型下载状态.shared.开始构建() }
            // 构建中途切到后台时向系统多要一点时间做完，免得下次打开又从头构建
            let 后台任务 = await Self.开始后台任务()
            defer {
                Task { @MainActor in
                    智能搜索模型下载状态.shared.结束构建()
                    Self.结束后台任务(后台任务)
                }
            }
            // 构建要几秒到一两分钟（Debug 版）的整段计算：放到单独的线程上，
            // 不占 Swift 并发的协作线程（线程数有限，占着会让搜索等其他异步任务全部等它做完）
            try await withCheckedThrowingContinuation { (继续: CheckedContinuation<Void, Error>) in
                DispatchQueue.global(qos: .utility).async {
                    do {
                        try Self.构建(清单: 清单, 文件表: 文件表)
                        继续.resume()
                    } catch {
                        继续.resume(throwing: error)
                    }
                }
            }
        }
        构建任务 = 任务
        defer { 构建任务 = nil }
        try await 任务.value
        await 智能搜索引擎.shared.卸载()
        清理(清单)
        await MainActor.run {
            智能搜索模型下载状态.shared.refresh()
            NotificationCenter.default.post(name: .智能搜索模型已更新, object: nil)
        }
    }

    private nonisolated static func 构建(清单: 智能搜索名称库清单, 文件表: [String: Data]) throws {
        let 排序器数据 = try 智能搜索索引构建.解压(文件表[清单.ranker.file]!)
        guard 智能搜索索引构建.sha256(排序器数据) == 清单.ranker.sha256 else { throw 智能搜索模型错误.文件无效 }
        let 排序器 = try JSONDecoder().decode(智能搜索排序器文件.self, from: 排序器数据)
        var 条目: [智能搜索索引构建.条目] = []
        条目.reserveCapacity(清单.shards.reduce(0) { $0 + ($1.count ?? 0) })
        for 分片 in 清单.shards {
            let 内容 = try 智能搜索索引构建.解压(文件表[分片.file]!)
            guard 智能搜索索引构建.sha256(内容) == 分片.sha256 else { throw 智能搜索模型错误.文件无效 }
            条目.append(contentsOf: try 智能搜索索引构建.读取分片(内容))
        }
        条目.sort { ($0.类型, $0.编号) < ($1.类型, $1.编号) }
        try 智能搜索模型存储.创建目录()
        let 临时 = 智能搜索模型存储.目录.appendingPathComponent("\(智能搜索模型存储.文件名).building")
        try? FileManager.default.removeItem(at: 临时)
        try 智能搜索索引构建.构建(条目: 条目, 排序器: 排序器, 清单: 清单, 输出: 临时)
        条目 = []
        // 完整读一遍确认能用，再替换
        let 文件 = try 智能搜索模型文件(url: 临时)
        _ = try 智能搜索名称索引(文件: 文件)
        _ = try 智能搜索排序器(数据: 文件.数据段("ranker"))
        _ = try FileManager.default.replaceItemAt(智能搜索模型存储.模型URL, withItemAt: 临时)
    }

    #if os(iOS) || os(visionOS)
    /// 时间用完的回调里要用到 beginBackgroundTask 返回的编号：放在主线程的对象里（直接捕获变量再赋值会有并发警告）
    @MainActor private final class 后台任务标识 {
        var 值 = UIBackgroundTaskIdentifier.invalid
    }

    @MainActor private static func 开始后台任务() -> UIBackgroundTaskIdentifier {
        let 标识 = 后台任务标识()
        标识.值 = UIApplication.shared.beginBackgroundTask(withName: "智能搜索构建") {
            // 时间用完：构建在 App 挂起时暂停，回到前台后接着做
            UIApplication.shared.endBackgroundTask(标识.值)
        }
        return 标识.值
    }

    @MainActor private static func 结束后台任务(_ 标识: UIBackgroundTaskIdentifier) {
        guard 标识 != .invalid else { return }
        UIApplication.shared.endBackgroundTask(标识)
    }
    #else
    @MainActor private static func 开始后台任务() -> Int { 0 }
    @MainActor private static func 结束后台任务(_ 标识: Int) {}
    #endif

    /// 删掉当前名称库用不到的下载文件。
    private func 清理(_ 清单: 智能搜索名称库清单) {
        let 需要 = Set(([清单.ranker] + 清单.shards).map(\.file))
        let 目录 = 智能搜索模型存储.分片目录
        for 名字 in (try? FileManager.default.contentsOfDirectory(atPath: 目录.path)) ?? [] where !需要.contains(名字) {
            try? FileManager.default.removeItem(at: 目录.appendingPathComponent(名字))
        }
        if let 下载 = 下载的清单(), 下载.version != 清单.version {
            try? FileManager.default.removeItem(at: 智能搜索模型存储.下载清单URL)
        }
    }

    /// 删除下载的更新，恢复使用 App 内置的名称库。
    func 删除下载() async throws {
        await 智能搜索引擎.shared.卸载()
        try 智能搜索模型存储.删除()
        try await 确保模型()
    }
}

extension Notification.Name {
    /// 名称库换成新版本、模型重新构建以后（作品标题等跟着重新读取）。
    static let 智能搜索模型已更新 = Notification.Name("PaperVN.smartSearchModelUpdated")
}

/// 服务器上比本地新的智能搜索模型。格式 5 静默更新，不再提示；保留这个类型给设置里的提示框用。
nonisolated struct 智能搜索模型更新: Sendable, Equatable {
    let modelIdentifier: String
    let bytes: Int64?

    var sizeText: String? {
        bytes.map(推荐模型下载状态.文件大小文本)
    }
}

/// 设置里显示的智能搜索模型状态。名称库静默更新，这里只在构建模型时显示进度。
@MainActor
@Observable
final class 智能搜索模型下载状态 {
    static let shared = 智能搜索模型下载状态()

    /// 正在构建模型（第一次启动或名称库更新以后）。
    private(set) var isDownloading = false
    /// 正在构建、而且还没有能用的模型（第一次启动）：搜索要等它完成，搜索页显示提示。
    /// 名称库更新后的重新构建不算，那时搜索照常用旧的模型。
    private(set) var 正在首次准备 = false
    private(set) var isInstalling = false
    private(set) var progress = 0.0
    private(set) var downloadError: String?
    private(set) var isModelAvailable = false
    private(set) var hasDownloadedUpdate = false
    /// 只有设置页显示占用空间时才枚举分片。
    var downloadedSize: Int64 { hasDownloadedUpdate ? 智能搜索模型存储.已下载文件大小 : 0 }
    private(set) var serverFileSize: Int64?
    /// 格式 5 不再提示更新，始终为 nil。
    var availableUpdate: 智能搜索模型更新?
    var updateError: String?

    var progressPercent: Int {
        min(max(Int(progress * 100), 0), 100)
    }

    var serverFileSizeText: String? {
        serverFileSize.map(推荐模型下载状态.文件大小文本)
    }

    private init() {
        refresh()
    }

    func refresh() {
        isModelAvailable = 智能搜索模型存储.已安装 || 智能搜索模型存储.内置名称库URL != nil
        hasDownloadedUpdate = 智能搜索模型存储.已下载更新
    }

    func 开始构建() {
        isDownloading = true
        isInstalling = true
        正在首次准备 = !智能搜索模型存储.已安装
    }

    func 结束构建() {
        isDownloading = false
        isInstalling = false
        正在首次准备 = false
        refresh()
    }

    func refreshServerFileSize() async {}

    /// 启动和回到前台时调用：清理旧格式的下载、确保模型已构建、静默检查名称库更新。
    func checkForUpdate() async {
        智能搜索模型存储.清理过期的下载()
        refresh()
        try? await 智能搜索名称库更新.shared.确保模型()
        // 先把搜索要用的索引准备好，第一次搜索也不用等。偏好分数要等资料库读出来，在确定资料库所有者以后预热
        Task {
            await 智能搜索引擎.shared.预热()
        }
        await 智能搜索名称库更新.shared.检查更新()
    }

    func ignore(_ update: 智能搜索模型更新) {
        availableUpdate = nil
    }

    func installUpdate() async {
        availableUpdate = nil
        await download()
    }

    func downloadReportingErrors() async {
        await download()
        if let downloadError {
            updateError = downloadError
        }
    }

    func download() async {
        downloadError = nil
        do {
            try await 智能搜索名称库更新.shared.确保模型()
            await 智能搜索名称库更新.shared.检查更新(忽略间隔: true)
        } catch {
            downloadError = error.localizedDescription
        }
        refresh()
    }

    /// 删除下载的更新，恢复使用 App 内置的名称库。
    func deleteModel() async throws {
        try await 智能搜索名称库更新.shared.删除下载()
        refresh()
    }
}

#if DEBUG
extension 智能搜索模型下载状态 {
    /// 预览用：显示下载或安装中的状态，不发起下载。
    func 预览下载(进度 value: Double?, 正在安装 installing: Bool = false) {
        isDownloading = value != nil || installing
        isInstalling = installing
        progress = value ?? 0
    }
}
#endif
