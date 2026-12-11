import Foundation

/// 格式 5：名称库（`智能搜索名称库更新`）在设备上构建出模型文件，放在 Application Support/PaperVNNames/。
/// App 安装包里预装一份名称库（PaperVNNames.pvsn），第一次启动时从它构建。
nonisolated enum 智能搜索模型存储 {
    static let 文件名 = "PaperVNSearch.pvss"

    static var 目录: URL {
        FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first!
            .appendingPathComponent("PaperVNNames", isDirectory: true)
    }

    /// 构建出的模型文件。
    static var 模型URL: URL {
        目录.appendingPathComponent(文件名)
    }

    /// 下载的分片和排序器（按文件名，文件名里带着内容的 sha256）。
    static var 分片目录: URL {
        目录.appendingPathComponent("shards", isDirectory: true)
    }

    /// 最近一次完整下载的服务器清单。
    static var 下载清单URL: URL {
        目录.appendingPathComponent("manifest.json")
    }

    /// App 安装包里预装的名称库。
    static var 内置名称库URL: URL? {
        Bundle.main.url(forResource: "PaperVNNames", withExtension: "pvsn")
    }

    /// 当前可以使用的模型文件。
    static var 当前URL: URL? {
        读取标识(模型URL) == nil ? nil : 模型URL
    }

    /// 有可以使用的模型。
    static var 已安装: Bool {
        当前URL != nil
    }

    /// 用了从服务器下载的名称库（不只是内置的）。
    static var 已下载更新: Bool {
        FileManager.default.fileExists(atPath: 下载清单URL.path)
    }

    /// 格式 4 及更早的下载（整个模型文件）不再使用。
    static func 清理过期的下载() {
        let 旧目录 = 目录.deletingLastPathComponent().appendingPathComponent("PaperVNSmartSearch", isDirectory: true)
        if FileManager.default.fileExists(atPath: 旧目录.path) {
            try? FileManager.default.removeItem(at: 旧目录)
        }
    }

    /// 读取模型标识（名称库的版本，如 "202611141230-1c066ae53088"）；不是当前格式的文件返回 nil。
    static func 读取标识(_ url: URL) -> String? {
        读取头(url)?.modelIdentifier
    }

    static func 读取头(_ url: URL) -> 智能搜索模型文件.头信息? {
        guard let 句柄 = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? 句柄.close() }
        guard let 开头 = try? 句柄.read(upToCount: 65_536) else { return nil }
        return try? 智能搜索模型文件.读取头(开头)
    }

    static var 已下载文件大小: Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: 目录,
            includingPropertiesForKeys: [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey]
        ) else {
            return 0
        }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(
                forKeys: [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey]
            ), values.isRegularFile == true else {
                continue
            }
            total += Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
        }
        return total
    }

    static func 创建目录() throws {
        for directory in [目录, 分片目录] {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        var directory = 目录
        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        try directory.setResourceValues(resourceValues)
    }

    static func 删除() throws {
        if FileManager.default.fileExists(atPath: 目录.path) {
            try FileManager.default.removeItem(at: 目录)
        }
    }
}
