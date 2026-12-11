import Combine
import Foundation
import SwiftUI

@MainActor
final class Today关联名称视图模型: ObservableObject {
    @Published private(set) var visualNovelNames: [
        String: Today视觉小说名称
    ] = [:]
    @Published private(set) var characterNames: [
        String: Today角色名称
    ] = [:]
    /// 动画、漫画与轻小说的标题和封面。
    @Published private(set) var workNames: [String: 作品搜索结果] = [:]

    private var loadingVisualNovelIDs: Set<String> = []
    private var loadingCharacterIDs: Set<String> = []

    func load(stories: [Today故事]) async {
        let visualNovelIDs = Set(
            stories.flatMap { story in
                [story.visualNovelID]
                    + story.related.compactMap { item in
                        item.type == .visualNovel ? item.id : nil
                    }
            }
            .filter { !$0.isEmpty }
        )
        let workIDs = Set(
            stories.flatMap { story in
                [story.workID].compactMap { $0 }
                    + story.related.compactMap { item in
                        item.type.作品类型 == nil || item.type == .visualNovel ? nil : item.id
                    }
            }
        )
        .subtracting(workNames.keys)
        if !workIDs.isEmpty {
            let loaded = await 作品聚合搜索.shared.详情(Array(workIDs))
            if !loaded.isEmpty {
                workNames.merge(loaded) { _, new in new }
            }
        }
        let characterIDs = Set(
            stories.flatMap { story in
                story.related.compactMap { item in
                    item.type == .character ? item.id : nil
                }
            }
        )

        let pendingVisualNovelIDs = visualNovelIDs
            .subtracting(visualNovelNames.keys)
            .subtracting(loadingVisualNovelIDs)
        let pendingCharacterIDs = characterIDs
            .subtracting(characterNames.keys)
            .subtracting(loadingCharacterIDs)

        loadingVisualNovelIDs.formUnion(pendingVisualNovelIDs)
        loadingCharacterIDs.formUnion(pendingCharacterIDs)
        defer {
            loadingVisualNovelIDs.subtract(pendingVisualNovelIDs)
            loadingCharacterIDs.subtract(pendingCharacterIDs)
        }

        var loadedVisualNovelNames: [String: Today视觉小说名称] = [:]
        var missingVNIDs: [String] = []
        if !pendingVisualNovelIDs.isEmpty {
            // 优先查本地 PaperVNNames.pvsn（零网络延迟）
            let localVNData = await 智能搜索引擎.shared.详情(Array(pendingVisualNovelIDs))
            let decodedLocal: [String: Today视觉小说名称] = await Task.detached(priority: .userInitiated) {
                struct 本地视觉小说摘要: Decodable {
                    struct 图片: Decodable {
                        let url: String?
                        let thumbnail: String?
                        let dims: [Int]?
                    }
                    let id: String
                    let title: String
                    let titles: [用户多语言标题]?
                    let image: 图片?
                }
                let decoder = JSONDecoder()
                var map: [String: Today视觉小说名称] = [:]
                for (id, data) in localVNData {
                    if let vn = try? decoder.decode(本地视觉小说摘要.self, from: data) {
                        map[id] = Today视觉小说名称(
                            id: vn.id,
                            title: vn.title,
                            titles: vn.titles,
                            imageURL: (vn.image?.url ?? vn.image?.thumbnail).flatMap(URL.init(string:)),
                            imageDimensions: vn.image?.dims
                        )
                    }
                }
                return map
            }.value
            for id in pendingVisualNovelIDs {
                if let hit = decodedLocal[id] {
                    loadedVisualNovelNames[id] = hit
                } else {
                    missingVNIDs.append(id)
                }
            }
            if !loadedVisualNovelNames.isEmpty {
                visualNovelNames.merge(loadedVisualNovelNames) { _, new in new }
                loadedVisualNovelNames.removeAll()
            }
        }

        if !missingVNIDs.isEmpty {
            await withTaskGroup(of: (String, Today视觉小说名称)?.self) { group in
                for id in missingVNIDs {
                    group.addTask {
                        guard !Task.isCancelled else { return nil }
                        guard let name = try? await Today名称服务.shared.fetchVisualNovelName(id: id) else {
                            return nil
                        }
                        return (id, name)
                    }
                }
                for await pair in group {
                    if let (id, name) = pair {
                        loadedVisualNovelNames[id] = name
                    }
                }
            }
            if !loadedVisualNovelNames.isEmpty {
                visualNovelNames.merge(loadedVisualNovelNames) { _, new in new }
            }
        }

        var loadedCharacterNames: [String: Today角色名称] = [:]
        var missingCharIDs: [String] = []
        if !pendingCharacterIDs.isEmpty {
            let localCharData = await 智能搜索引擎.shared.详情(Array(pendingCharacterIDs))
            let decodedLocalChars: [String: Today角色名称] = await Task.detached(priority: .userInitiated) {
                struct 本地角色摘要: Decodable {
                    let id: String
                    let name: String
                    let original: String?
                }
                let decoder = JSONDecoder()
                var map: [String: Today角色名称] = [:]
                for (id, data) in localCharData {
                    if let ch = try? decoder.decode(本地角色摘要.self, from: data) {
                        map[id] = Today角色名称(id: ch.id, name: ch.name, original: ch.original)
                    }
                }
                return map
            }.value
            for id in pendingCharacterIDs {
                if let hit = decodedLocalChars[id] {
                    loadedCharacterNames[id] = hit
                } else {
                    missingCharIDs.append(id)
                }
            }
            if !loadedCharacterNames.isEmpty {
                characterNames.merge(loadedCharacterNames) { _, new in new }
                loadedCharacterNames.removeAll()
            }
        }

        if !missingCharIDs.isEmpty {
            await withTaskGroup(of: (String, Today角色名称)?.self) { group in
                for id in missingCharIDs {
                    group.addTask {
                        guard !Task.isCancelled else { return nil }
                        guard let name = try? await Today名称服务.shared.fetchCharacterName(id: id) else {
                            return nil
                        }
                        return (id, name)
                    }
                }
                for await pair in group {
                    if let (id, name) = pair {
                        loadedCharacterNames[id] = name
                    }
                }
            }
            if !loadedCharacterNames.isEmpty {
                characterNames.merge(loadedCharacterNames) { _, new in new }
            }
        }
    }
}

struct Today显示配置: Codable, Equatable {
    /// Today 的“最近活动”板块总开关。关着时隐藏 Today 中的最近活动板块与对应设置开关，也不再为 Today 拉取活动；代码与用户原设置保留。
    static let 显示最近活动板块 = false

    var showEvents = true
    var showQuotes = true
    var showUpdates = true
    var showAiringSchedule = true

    var 显示最近活动: Bool {
        Self.显示最近活动板块 && showEvents
    }

    private static let localStorageKey = "todayDisplayConfiguration"
    private static let cloudStorageKey = "todayDisplayConfiguration"
    private static let iCloudSyncSettingKey = 偏好数据iCloud同步设置.启用键

    static let 设置键 = localStorageKey

    static func load() -> Today显示配置 {
        let defaults = UserDefaults.standard
        let cloudStore = NSUbiquitousKeyValueStore.default
        let iCloudEnabled = defaults.bool(forKey: iCloudSyncSettingKey)

        if iCloudEnabled,
           let cloudData = cloudStore.data(forKey: cloudStorageKey),
           let cloudConfig = try? JSONDecoder().decode(Today显示配置.self, from: cloudData) {
            return cloudConfig
        }

        guard let localData = defaults.data(forKey: localStorageKey),
              let localConfig = try? JSONDecoder().decode(Today显示配置.self, from: localData) else {
            return Today显示配置()
        }
        return localConfig
    }

    func save() {
        let defaults = UserDefaults.standard
        let cloudStore = NSUbiquitousKeyValueStore.default
        let iCloudEnabled = defaults.bool(forKey: Self.iCloudSyncSettingKey)

        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.localStorageKey)

            if iCloudEnabled {
                cloudStore.set(data, forKey: Self.cloudStorageKey)
                cloudStore.synchronize()
            }
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        showEvents = try container.decodeIfPresent(Bool.self, forKey: .showEvents) ?? true
        showQuotes = try container.decodeIfPresent(Bool.self, forKey: .showQuotes) ?? true
        showUpdates = try container.decodeIfPresent(Bool.self, forKey: .showUpdates) ?? true
        showAiringSchedule = try container.decodeIfPresent(Bool.self, forKey: .showAiringSchedule) ?? true
    }

    init(showEvents: Bool = true, showQuotes: Bool = true) {
        self.showEvents = showEvents
        self.showQuotes = showQuotes
    }

    private enum CodingKeys: String, CodingKey {
        case showEvents, showQuotes, showUpdates, showAiringSchedule
    }
}
