import Combine
import Foundation
import SwiftUI

struct 视觉小说统一评分标签: View {
    let vndbID: String
    let vndbRating: Double?
    let vndbVoteCount: Int?
    var includesVoteCount = false

    @AppStorage(评分设置.来源键(.visualNovel))
    private var ratingSources = ""
    @AppStorage(评分设置.方式键(.visualNovel))
    private var ratingMethod = 评分计算方式.weighted.rawValue
    @State private var rating: 统一视觉小说评分?

    init(
        vndbID: String,
        vndbRating: Double?,
        vndbVoteCount: Int?,
        includesVoteCount: Bool = false
    ) {
        self.vndbID = vndbID
        self.vndbRating = vndbRating
        self.vndbVoteCount = vndbVoteCount
        self.includesVoteCount = includesVoteCount
        let initial = 评分设置.已选平台(.visualNovel) != [.vndb] ? nil : vndbRating.map {
            统一视觉小说评分(score: $0 / 10, voteCount: vndbVoteCount)
        }
        _rating = State(initialValue: initial)
    }

    var body: some View {
        // 不用 Group：Group 把修饰符分给每个子视图，还没有评分时没有子视图，.task 不会运行，评分永远载入不出来
        ZStack {
            if let rating {
                HStack(spacing: 2) {
                    Image(systemName: "chart.bar.xaxis")
                    Text(verbatim: includesVoteCount ? rating.detailedText : rating.shortText)
                }
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .task(id: "\(vndbID)|\(ratingSources)|\(ratingMethod)") {
            rating = await 视觉小说外部数据服务.shared.rating(
                vndbID: vndbID,
                vndbRating: vndbRating,
                vndbVoteCount: vndbVoteCount
            )
        }
    }
}

/// 读取与 `视觉小说统一评分标签` 相同的评分，显示交给调用方；还没有评分时什么都不显示。
/// 作品列表的各种样式（胶囊、表格等）用它，评分不存在时不会留下空的胶囊或空行。
struct 视觉小说统一评分内容<Content: View>: View {
    let vndbID: String
    let vndbRating: Double?
    let vndbVoteCount: Int?
    @ViewBuilder let content: (String) -> Content

    @AppStorage(评分设置.来源键(.visualNovel))
    private var ratingSources = ""
    @AppStorage(评分设置.方式键(.visualNovel))
    private var ratingMethod = 评分计算方式.weighted.rawValue
    @State private var rating: 统一视觉小说评分?

    init(
        vndbID: String,
        vndbRating: Double?,
        vndbVoteCount: Int?,
        @ViewBuilder content: @escaping (String) -> Content
    ) {
        self.vndbID = vndbID
        self.vndbRating = vndbRating
        self.vndbVoteCount = vndbVoteCount
        self.content = content
        let initial = 评分设置.已选平台(.visualNovel) != [.vndb] ? nil : vndbRating.map {
            统一视觉小说评分(score: $0 / 10, voteCount: vndbVoteCount)
        }
        _rating = State(initialValue: initial)
    }

    var body: some View {
        // 同上，不用 Group。还没有评分时 ZStack 宽度为 0，列表的元数据布局不给它留位置
        ZStack {
            if let rating {
                content(rating.shortText)
            }
        }
        .task(id: "\(vndbID)|\(ratingSources)|\(ratingMethod)") {
            rating = await 视觉小说外部数据服务.shared.rating(
                vndbID: vndbID,
                vndbRating: vndbRating,
                vndbVoteCount: vndbVoteCount
            )
        }
    }
}
