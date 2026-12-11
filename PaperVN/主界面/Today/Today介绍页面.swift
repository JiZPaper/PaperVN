import AVKit
import Combine
import CoreImage
import CryptoKit
import Foundation
import ImageIO
import Observation
import SwiftUI


struct Today介绍页面: View {
    let imageURL: URL?
    let visualNovelID: String
    let eyebrow: String
    let description: AttributedString
    let releaseDate: String?
    let introduction: Today介绍内容?
    /// 社区推荐的卡片：介绍里没写作者时，按作品与日期查投稿人。
    let 投稿查询: (vnID: String, date: String)?

    @Environment(\.dismiss) private var dismiss
    @State private var 投稿作者: String?

    init(
        story: Today故事,
        imageURL: URL?,
        description: AttributedString
    ) {
        self.imageURL = imageURL
        visualNovelID = story.visualNovelID
        eyebrow = story.eyebrow
        self.description = description
        releaseDate = story.releaseDate
        introduction = story.introduction
        let date = String(story.id.prefix(10))
        投稿查询 = story.introduction?.author == nil
            && date.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil
            ? (story.主作品ID, date) : nil
    }

    init(
        imageURL: URL?,
        visualNovelID: String,
        eyebrow: String,
        description: AttributedString,
        releaseDate: String?,
        introduction: Today介绍内容
    ) {
        self.imageURL = imageURL
        self.visualNovelID = visualNovelID
        self.eyebrow = eyebrow
        self.description = description
        self.releaseDate = releaseDate
        self.introduction = introduction
        投稿查询 = nil
    }

    var body: some View {
        NavigationStack {
            Group {
                if let introduction, introduction.isSupported {
                    ScrollView(.vertical) {
                        VStack(spacing: 0) {
                            Today介绍封面(
                                url: imageURL,
                                visualNovelID: visualNovelID,
                                eyebrow: eyebrow,
                                description: description,
                                releaseDate: releaseDate
                            )

                            Today介绍Markdown内容(
                                blocks: introduction.blocks,
                                author: introduction.author ?? 投稿作者
                            )
                            .frame(maxWidth: 680, alignment: .leading)
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, 24)
                            .padding(.top, 24)
                            .padding(.bottom, 36)
                        }
                    }
                    .coordinateSpace(name: "TodayIntroductionScroll")
                    .background(Color.平台系统背景)
                    .ignoresSafeArea(edges: .top)
                } else {
                    平台内容不可用视图 {
                        Label("Today不可用", systemImage: "doc.text.image")
                    } description: {
                        Text("更新到最新版本以查看此页面。")
                    }
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            .平台柔和滚动边缘(for: .top)
            .toolbar {
                ToolbarItem(placement: .平台关闭操作) {
                    Button {
                        dismiss()
                    } label: {
                        Label("关闭", systemImage: "xmark")
                    }
                }
            }
        }
        .statusBarHidden(false)
        .task(id: 投稿查询.map { "\($0.vnID)#\($0.date)" }) {
            guard let 投稿查询 else { return }
            投稿作者 = try? await PaperVNToday推荐服务()
                .获取公开推荐(vnID: 投稿查询.vnID, displayDate: 投稿查询.date)?.nickname
        }
    }
}

struct Today介绍封面: View {
    let url: URL?
    let visualNovelID: String
    let eyebrow: String
    let description: AttributedString
    let releaseDate: String?

    @State private var image: CGImage?

    var body: some View {
        GeometryReader { proxy in
            let pullDistance = max(
                proxy.frame(in: .named("TodayIntroductionScroll")).minY,
                0
            )

            ZStack(alignment: .top) {
                if pullDistance > 0 {
                    Today介绍封面顶部模糊延展(
                        image: image,
                        width: proxy.size.width,
                        height: pullDistance + 64
                    )
                    .平台背景延伸效果()
                }

                ZStack {
                    // 底图延伸到 iPhone Duo 侧边竖栏下面，文字仍留在安全区内
                    ZStack {
                        Color.secondary.opacity(0.12)

                        if let image {
                            let cover = Image(decorative: image, scale: 1)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: proxy.size.width, height: proxy.size.height)

                            ZStack {
                                cover

                                cover
                                    .scaleEffect(1.10)
                                    .blur(radius: 28)
                                    .mask {
                                        LinearGradient(
                                            stops: [
                                                .init(color: .clear, location: 0.32),
                                                .init(color: .black.opacity(0.30), location: 0.58),
                                                .init(color: .black, location: 1)
                                            ],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    }
                                }
                            .mask {
                                LinearGradient(
                                    stops: [
                                        .init(color: .black, location: 0),
                                        .init(color: .black, location: 0.56),
                                        .init(color: .black.opacity(0.42), location: 0.82),
                                        .init(color: .clear, location: 1)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            }
                        }

                        LinearGradient(
                            colors: [.black.opacity(0.22), .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .allowsHitTesting(false)

                        LinearGradient(
                            colors: [.clear, .black.opacity(0.68)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .allowsHitTesting(false)
                    }
                    .平台背景延伸效果()

                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: eyebrow)
                            .font(.subheadline.weight(.bold))

                        Spacer(minLength: 0)

                        Text(description)
                            .font(.title.weight(.bold))
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)

                        if let releaseDate {
                            Text(verbatim: releaseDate)
                                .font(.subheadline.weight(.semibold))
                                .opacity(0.88)
                        }
                    }
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.28), radius: 3, y: 1)
                    .frame(
                        maxWidth: .infinity,
                        maxHeight: .infinity,
                        alignment: .topLeading
                    )
                    .padding(24)
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                .offset(y: pullDistance)
            }
            .frame(
                width: proxy.size.width,
                height: proxy.size.height + pullDistance,
                alignment: .top
            )
            .offset(y: -pullDistance)
        }
        .frame(height: Today布局.introductionCoverHeight)
        .task(id: "\(url?.absoluteString ?? "")#\(visualNovelID)") {
            image = nil
            var imageURL = url
            if imageURL == nil, !visualNovelID.isEmpty {
                imageURL = try? await Today名称服务.shared
                    .fetchVisualNovelName(id: visualNovelID)
                    .imageURL
            }
            guard let imageURL else { return }
            do {
                let loadedImage = try await Today图片加载器.shared.image(
                    from: imageURL,
                    maximumPixelSize: 1_800
                )
                guard !Task.isCancelled else { return }
                image = loadedImage
            } catch is CancellationError {
                return
            } catch {
                return
            }
        }
    }
}

struct Today介绍封面顶部模糊延展: View {
    let image: CGImage?
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        ZStack {
            Color.secondary.opacity(0.12)

            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: width, height: Today布局.introductionCoverHeight)
                    .scaleEffect(1.10)
                    .blur(radius: 30)
                    .frame(
                        width: width,
                        height: height,
                        alignment: .top
                    )
            }
        }
        .frame(width: width, height: height)
        .clipped()
        .allowsHitTesting(false)
    }
}

struct Today介绍Markdown内容: View {
    let blocks: [Today介绍段落]
    var author: String? = nil
    @Environment(\.locale) private var locale

    private var attributedText: AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        var result = AttributedString()

        for block in blocks {
            var fragment = (
                try? AttributedString(
                    markdown: Today标准化Markdown换行(block.markdown),
                    options: options
                )
            ) ?? AttributedString(block.markdown)

            fragment.font = .body
            for run in fragment.runs {
                guard let intent = run.inlinePresentationIntent else {
                    continue
                }

                if intent.contains(.stronglyEmphasized),
                   intent.contains(.emphasized) {
                    fragment[run.range].font = .body.bold().italic()
                } else if intent.contains(.stronglyEmphasized) {
                    fragment[run.range].font = .body.bold()
                } else if intent.contains(.emphasized) {
                    fragment[run.range].font = .body.italic()
                }

                if intent.contains(.strikethrough) {
                    fragment[run.range].strikethroughStyle = Text.LineStyle(
                        pattern: .solid
                    )
                }
            }
            fragment.foregroundColor = block.style == .secondary
                ? .secondary
                : .primary
            result.append(fragment)
        }

        if let author = author?.trimmingCharacters(in: .whitespacesAndNewlines),
           !author.isEmpty {
            var credit = AttributedString("\n\n")
            credit.append(AttributedString(String(localized: "作者：\(author)", locale: locale)))
            credit.font = .body
            credit.foregroundColor = .secondary
            result.append(credit)
        }

        return result
    }

    var body: some View {
        Text(attributedText)
            .font(.body)
            .lineSpacing(5)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

func Today标准化Markdown换行(_ text: String) -> String {
    text
        .replacingOccurrences(of: "\r\n", with: "\n")
        .replacingOccurrences(of: "\\r\\n", with: "\n")
        .replacingOccurrences(of: "\\n", with: "\n")
        .replacingOccurrences(of: "/n", with: "\n")
}

