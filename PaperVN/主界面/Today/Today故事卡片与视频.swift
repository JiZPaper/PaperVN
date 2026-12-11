import AVKit
import Combine
import CoreImage
import CryptoKit
import Foundation
import ImageIO
import Observation
import SwiftUI


enum Today字体 {
    static let birthdayJapaneseSize: CGFloat = 19
}

struct Today故事卡片: View {
    let story: Today故事
    let description: AttributedString
    var attachedToRelatedContent = false
    let cardAspectRatio: CGFloat
    let cornerRadius: CGFloat
    let transitionSourceID: String
    let transitionNamespace: Namespace.ID
    let onOpen: (() -> Void)?
    let openAccessibilityHint: String

    var body: some View {
        let cardContent = Group {
            if let videoURL = story.video?.url {
                Today故事视频(
                    url: videoURL,
                    eyebrow: story.eyebrow,
                    description: description,
                    releaseDate: story.releaseDate,
                    accessibilityTitle: story.accessibilityTitle,
                    transitionSourceID: transitionSourceID,
                    transitionNamespace: transitionNamespace,
                    onOpen: onOpen,
                    openAccessibilityHint: openAccessibilityHint
                )
            } else if let onOpen {
                Button(action: onOpen) {
                    Today故事图片(
                        eyebrow: story.eyebrow,
                        description: description,
                        releaseDate: story.releaseDate
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(
                        RoundedRectangle(
                            cornerRadius: cornerRadius,
                            style: .continuous
                        )
                    )
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(
                    RoundedRectangle(
                        cornerRadius: cornerRadius,
                        style: .continuous
                    )
                )
                .accessibilityLabel(story.accessibilityTitle)
                .accessibilityHint(Text(verbatim: openAccessibilityHint))
            } else {
                Today故事图片(
                    eyebrow: story.eyebrow,
                    description: description,
                    releaseDate: story.releaseDate
                )
            }
        }

        let attachedCardContent = Group {
            if attachedToRelatedContent {
                cardContent
            } else {
                cardContent
                    .clipShape(
                        RoundedRectangle(cornerRadius: 26, style: .continuous)
                    )
            }
        }
        Group {
            if story.video == nil {
                attachedCardContent.aspectRatio(
                    cardAspectRatio,
                    contentMode: .fit
                )
            } else {
                attachedCardContent
            }
        }
        .frame(maxWidth: .infinity)
        .圣诞卡片动态积雪(
            圆角: attachedToRelatedContent ? cornerRadius : 26,
            相位种子: story.id.hashValue
        )
        .contentShape(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        )
    }
}

private nonisolated final class Today视频播放状态: @unchecked Sendable {
    static let shared = Today视频播放状态()

    private let lock = NSLock()
    private var positions: [String: Double] = [:]
    private var mutedValues: [String: Bool] = [:]

    func position(for key: String) -> Double {
        lock.lock()
        defer { lock.unlock() }
        return positions[key] ?? 0
    }

    func setPosition(_ position: Double, for key: String) {
        guard position.isFinite, position >= 0 else { return }
        lock.lock()
        positions[key] = position
        lock.unlock()
    }

    func isMuted(for key: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return mutedValues[key] ?? true
    }

    func setMuted(_ isMuted: Bool, for key: String) {
        lock.lock()
        mutedValues[key] = isMuted
        lock.unlock()
    }
}

@MainActor
final class Today视频音频会话 {
    static let shared = Today视频音频会话()

    private var activePlayers: [String: Bool] = [:]

    func update(playerKey: String, isMuted: Bool) {
        activePlayers[playerKey] = isMuted
        configureSession()
    }

    func remove(playerKey: String) {
        activePlayers.removeValue(forKey: playerKey)
        if activePlayers.isEmpty {
            try? AVAudioSession.sharedInstance().setActive(
                false,
                options: .notifyOthersOnDeactivation
            )
        } else {
            configureSession()
        }
    }

    private func configureSession() {
        let hasAudiblePlayer = activePlayers.values.contains(false)
        let session = AVAudioSession.sharedInstance()
        let category: AVAudioSession.Category = hasAudiblePlayer
            ? .playback
            : .ambient

        try? session.setCategory(
            category,
            mode: .moviePlayback,
            options: [.mixWithOthers]
        )
    }
}

actor Today视频缓存 {
    static let shared = Today视频缓存()

    private let fileManager = FileManager.default
    private let rootDirectory: URL
    private var downloadTasks: [String: Task<Void, Never>] = [:]
    private var lastCleanupDay: String?

    init() {
        let cachesDirectory = fileManager.urls(
            for: .cachesDirectory,
            in: .userDomainMask
        ).first!
        rootDirectory = cachesDirectory.appendingPathComponent(
            "PaperVNTodayVideos-v1",
            isDirectory: true
        )
        try? fileManager.createDirectory(
            at: rootDirectory,
            withIntermediateDirectories: true
        )
    }

    func cleanupExpired() {
        let currentDay = Today日期工具.string(from: Date())
        guard lastCleanupDay != currentDay else { return }
        lastCleanupDay = currentDay
        guard let entries = try? fileManager.contentsOfDirectory(
            at: rootDirectory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        for entry in entries {
            guard entry.lastPathComponent != currentDay else { continue }
            try? fileManager.removeItem(at: entry)
        }
    }

    func playableURL(for remoteURL: URL) -> URL {
        cleanupExpired()

        let day = Today日期工具.string(from: Date())
        let targetURL = cacheTarget(for: remoteURL, day: day)

        return fileManager.fileExists(atPath: targetURL.path)
            ? targetURL
            : remoteURL
    }

    func cacheInBackground(_ remoteURL: URL) {
        cleanupExpired()

        let day = Today日期工具.string(from: Date())
        let directory = rootDirectory.appendingPathComponent(
            day,
            isDirectory: true
        )
        let targetURL = cacheTarget(for: remoteURL, day: day)
        let taskKey = "\(day)#\(remoteURL.absoluteString)"

        guard !fileManager.fileExists(atPath: targetURL.path),
              downloadTasks[taskKey] == nil else { return }

        let task = Task<Void, Never>(priority: .utility) { [self] in
            do {
                try fileManager.createDirectory(
                    at: directory,
                    withIntermediateDirectories: true
                )
                let (temporaryURL, response) = try await URLSession.shared.download(
                    from: remoteURL
                )
                guard let httpResponse = response as? HTTPURLResponse,
                      (200..<300).contains(httpResponse.statusCode) else {
                    throw Today服务错误.invalidResponse
                }
                if fileManager.fileExists(atPath: targetURL.path) {
                    try fileManager.removeItem(at: targetURL)
                }
                try fileManager.moveItem(at: temporaryURL, to: targetURL)
            } catch {
            }
            downloadTasks[taskKey] = nil
        }
        downloadTasks[taskKey] = task
    }

    private func cacheTarget(for remoteURL: URL, day: String) -> URL {
        let digest = SHA256.hash(data: Data(remoteURL.absoluteString.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
        let extensionName = remoteURL.pathExtension.isEmpty
            ? "mp4"
            : remoteURL.pathExtension
        return rootDirectory
            .appendingPathComponent(day, isDirectory: true)
            .appendingPathComponent(
                "\(digest).\(extensionName)",
                isDirectory: false
            )
    }
}

struct Today故事视频: View {
    let url: URL
    let eyebrow: String
    let description: AttributedString
    let releaseDate: String?
    let accessibilityTitle: String
    let transitionSourceID: String
    let transitionNamespace: Namespace.ID
    let onOpen: (() -> Void)?
    let openAccessibilityHint: String

    @State private var player: AVQueuePlayer?
    @State private var looper: AVPlayerLooper?
    @State private var timeObserver: Any?
    @State private var isMuted = true

    private let playbackState = Today视频播放状态.shared
    private let audioSession = Today视频音频会话.shared

    private var playbackKey: String {
        url.absoluteString
    }

    private var audioSessionKey: String {
        transitionSourceID + "#" + playbackKey
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .bottomTrailing) {
                if let onOpen {
                    Button(action: onOpen) {
                        videoContent(size: proxy.size)
                    }
                    .buttonStyle(.plain)
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .contentShape(Rectangle())
                    .accessibilityLabel(accessibilityTitle)
                    .accessibilityHint(Text(verbatim: openAccessibilityHint))
                    .matchedTransitionSource(
                        id: transitionSourceID,
                        in: transitionNamespace
                    )
                } else {
                    videoContent(size: proxy.size)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }

                Button {
                    let nextValue = !isMuted
                    isMuted = nextValue
                    playbackState.setMuted(nextValue, for: playbackKey)
                    audioSession.update(
                        playerKey: audioSessionKey,
                        isMuted: nextValue
                    )
                    player?.isMuted = nextValue
                } label: {
                    Image(
                        systemName: isMuted
                            ? "speaker.slash.fill"
                            : "speaker.wave.2.fill"
                    )
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 32, height: 32)
                }
                .液态玻璃按钮(in: Circle())
                .buttonBorderShape(.circle)
                .controlSize(.small)
                .frame(width: 44, height: 44)
                .accessibilityLabel(isMuted ? "取消静音" : "静音")
                .padding(12)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .aspectRatio(Today布局.videoCardAspectRatio, contentMode: .fit)
        .task(id: url) {
            guard player == nil else { return }

            let playableURL = await Today视频缓存.shared.playableURL(for: url)
            guard !Task.isCancelled, player == nil else { return }

            let queuePlayer = AVQueuePlayer()
            let item = AVPlayerItem(url: playableURL)
            let playerLooper = AVPlayerLooper(
                player: queuePlayer,
                templateItem: item
            )
            let muted = playbackState.isMuted(for: playbackKey)
            let savedPosition = playbackState.position(for: playbackKey)

            audioSession.update(playerKey: audioSessionKey, isMuted: muted)
            queuePlayer.isMuted = muted
            queuePlayer.actionAtItemEnd = .none
            isMuted = muted
            player = queuePlayer
            looper = playerLooper

            installTimeObserver(on: queuePlayer)

            if savedPosition > 0 {
                await queuePlayer.seek(
                    to: CMTime(seconds: savedPosition, preferredTimescale: 600),
                    toleranceBefore: .zero,
                    toleranceAfter: .zero
                )
            }
            queuePlayer.play()

            if !playableURL.isFileURL {
                await Today视频缓存.shared.cacheInBackground(url)
            }
        }
        .onAppear {
            if let player {
                installTimeObserver(on: player)
                player.play()
            }
        }
        .onDisappear {
            saveAndPause()
            audioSession.remove(playerKey: audioSessionKey)
            if let timeObserver,
               let player {
                player.removeTimeObserver(timeObserver)
                self.timeObserver = nil
            }
        }
    }

    @ViewBuilder
    private func videoContent(size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            Group {
                if let player {
                    VideoPlayer(player: player)
                        .frame(width: size.width, height: size.height)
                        .allowsHitTesting(false)
                } else {
                    Color.secondary.opacity(0.12)
                        .frame(width: size.width, height: size.height)
                }
            }
            .background(Color.secondary.opacity(0.12))

            LinearGradient(
                colors: [.black.opacity(0.34), .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 112)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .allowsHitTesting(false)

            LinearGradient(
                colors: [.clear, .black.opacity(0.82)],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 4) {
                Text(description)
                    .font(.title3.weight(.bold))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                if let releaseDate {
                    Text(verbatim: releaseDate)
                        .font(.subheadline.weight(.semibold))
                        .opacity(0.88)
                }
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.24), radius: 3, y: 1)
            .allowsHitTesting(false)
            .frame(
                maxWidth: .infinity,
                maxHeight: .infinity,
                alignment: .bottomLeading
            )
            .padding(18)

            Text(verbatim: eyebrow)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.28), radius: 3, y: 1)
                .padding(18)
                .allowsHitTesting(false)
        }
        .frame(width: size.width, height: size.height)
    }

    private func installTimeObserver(on player: AVQueuePlayer) {
        guard timeObserver == nil else { return }
        let state = playbackState
        let key = playbackKey
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(value: 1, timescale: 2),
            queue: .main
        ) { time in
            guard time.isNumeric else { return }
            state.setPosition(time.seconds, for: key)
        }
    }

    private func saveAndPause() {
        guard let player else { return }
        let time = player.currentTime()
        if time.isNumeric {
            playbackState.setPosition(time.seconds, for: playbackKey)
        }
        player.pause()
    }
}

struct Today故事封面背景: View {
    let url: URL?
    let relatedItemCount: Int
    let cardAspectRatio: CGFloat
    let bottomContentHeight: CGFloat

    @State private var image: CGImage?

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.secondary.opacity(0.12)

                if let image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .scaledToFill()
                        .frame(
                            width: proxy.size.width,
                            height: proxy.size.height
                        )
                }

                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.36),
                        .init(color: .black.opacity(0.18), location: 0.58),
                        .init(color: .black.opacity(0.38), location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .task(
                id: "\(url?.absoluteString ?? "")#related=\(relatedItemCount)#width=\(Int(proxy.size.width.rounded()))"
            ) {
                guard let url, proxy.size.width > 0 else { return }
                do {
                    let images = try await Today图片加载器.shared.storyImages(
                        from: url,
                        relatedItemCount: relatedItemCount,
                        cardAspectRatio: cardAspectRatio,
                        relatedHeightRatio: bottomContentHeight
                            / proxy.size.width
                    )
                    guard !Task.isCancelled else { return }
                    image = images.full
                } catch is CancellationError {
                    return
                } catch {
                    return
                }
            }
        }
        .clipped()
        .allowsHitTesting(false)
    }
}

struct Today故事图片: View {
    let eyebrow: String
    let description: AttributedString
    let releaseDate: String?

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                LinearGradient(
                    colors: [.black.opacity(0.18), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: proxy.size.height * 0.30)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: eyebrow)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.28), radius: 3, y: 1)

                    Spacer(minLength: 0)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(description)
                            .font(.title3.weight(.bold))
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)

                        if let releaseDate {
                            Text(verbatim: releaseDate)
                                .font(.subheadline.weight(.semibold))
                                .opacity(0.88)
                        }
                    }
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
                }
                .frame(
                    maxWidth: .infinity,
                    maxHeight: .infinity,
                    alignment: .leading
                )
                .padding(18)
            }
            .clipped()
        }
    }
}

