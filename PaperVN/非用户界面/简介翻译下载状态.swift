import Observation
import SwiftUI

@MainActor
@Observable
final class 简介翻译下载状态 {
    static let shared = 简介翻译下载状态()

    var isDownloading = false
    var progress = 0.0
    var stage: VNDB简介翻译下载阶段 = .connecting
    var source: VNDB简介翻译数据源 = VNDB简介翻译数据源.优先顺序().first ?? .github
    var downloadError: String?
    var downloadedAt = VNDB简介人工翻译.完整下载日期
    var availableUpdate: VNDB简介翻译版本?
    var updateError: String?
    private var downloadGeneration = UUID()
    private var isCheckingForUpdate = false
    private var lastUpdateCheck: Date?

    private static let 忽略版本设置键 = "ignoredDescriptionTranslationRevision"

    var statusText: String { stage.localizedTitle(source: source) }

    var progressPercent: Int {
        min(max(Int(progress * 100), 0), 100)
    }

    private init() {}

    func download() async {
        guard !isDownloading else { return }
        downloadError = await runDownload()
    }

    func checkForUpdate() async {
        guard !isCheckingForUpdate,
              !isDownloading,
              availableUpdate == nil,
              VNDB简介人工翻译.已有完整下载,
              VNDB简介翻译模式.current != .openSourceFetch else {
            return
        }
        if let lastUpdateCheck,
           Date().timeIntervalSince(lastUpdateCheck) < 30 * 60 {
            return
        }

        isCheckingForUpdate = true
        lastUpdateCheck = Date()
        defer { isCheckingForUpdate = false }

        guard let update = await VNDB简介人工翻译.检查完整翻译文件更新(),
              update.revision != UserDefaults.standard.string(
                forKey: Self.忽略版本设置键
              ),
              !isDownloading else {
            return
        }
        availableUpdate = update
    }

    func ignore(_ update: VNDB简介翻译版本) {
        UserDefaults.standard.set(
            update.revision,
            forKey: Self.忽略版本设置键
        )
        availableUpdate = nil
    }

    func installUpdate() async {
        availableUpdate = nil
        guard !isDownloading else { return }
        updateError = await runDownload()
    }

    private func runDownload() async -> String? {
        isDownloading = true
        progress = 0
        stage = .connecting
        downloadError = nil
        updateError = nil
        let generation = UUID()
        downloadGeneration = generation

        return await performDownload(generation: generation)
    }

    private func performDownload(generation: UUID) async -> String? {
        defer {
            if downloadGeneration == generation {
                isDownloading = false
            }
        }

        do {
            try await VNDB简介人工翻译.下载完整翻译文件(
                progress: { fraction in
                    await MainActor.run { [weak self] in
                        guard let self,
                              self.downloadGeneration == generation else { return }
                        self.progress = max(self.progress, fraction)
                    }
                },
                stage: { stage in
                    await MainActor.run { [weak self] in
                        guard let self,
                              self.downloadGeneration == generation,
                              stage.rawValue >= self.stage.rawValue else { return }
                        self.stage = stage
                    }
                },
                source: { source in
                    await MainActor.run { [weak self] in
                        guard let self,
                              self.downloadGeneration == generation else { return }
                        self.source = source
                        self.stage = .connecting
                        self.progress = 0
                    }
                }
            )
            guard downloadGeneration == generation else { return nil }
            downloadedAt = VNDB简介人工翻译.完整下载日期 ?? Date()
            UserDefaults.standard.set(
                true,
                forKey: VNDB简介人工翻译.完整下载设置键
            )
            return nil
        } catch is CancellationError {
            return nil
        } catch let error as URLError where error.code == .cancelled {
            return nil
        } catch {
            guard downloadGeneration == generation else { return nil }
            return error.localizedDescription
        }
    }
}
