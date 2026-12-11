import SwiftUI
import UIKit
import WidgetKit

// MARK: - 共用

enum 小组件格式 {
    private static let 间距规则 = try! NSRegularExpression(
        pattern: #"(?<=[\p{Han}\p{Hiragana}\p{Katakana}ー々〆])[\s\u00A0\u202F]+(?=[A-Za-z0-9])|(?<=[A-Za-z0-9])[\s\u00A0\u202F]+(?=[\p{Han}\p{Hiragana}\p{Katakana}ー々〆])"#
    )

    /// 放送时间。和 App 一样去掉中日文与数字之间的空格（“下午 11:30”）。
    static func 时间(_ date: Date) -> String {
        let text = date.formatted(date: .omitted, time: .shortened)
        return 间距规则.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
    }

    /// 作品名与人名：日文用冬青黑体 W6，其他用系统字体。
    static func 标题字体(日语: Bool, 大小: CGFloat, 粗细: Font.Weight = .bold) -> Font {
        日语 ? .custom("HiraginoSans-W6", size: 大小) : .system(size: 大小, weight: 粗细)
    }

    static let 首页 = URL(string: "papervn://today")!
}

/// App 事先存进 App Group 的图片，铺满所在区域（靠上对齐，角色的脸一般在上半部分）。没有图片时是一块底色。
struct 小组件图像: View {
    let 地址: String?
    var 占位符号 = "photo"
    /// 把上下的渐暗直接画进图片里。透明、着色模式下系统只取视图的不透明度再统一上色，
    /// 叠在图片上的黑色渐变会变成一片白雾；图片是按亮度去色后上色的，所以渐暗只能画在图片里。
    var 压暗 = false

    var body: some View {
        GeometryReader { proxy in
            if let file = 小组件图片.文件(地址), let image = UIImage(contentsOfFile: file.path) {
                if 压暗, proxy.size.width > 0, proxy.size.height > 0 {
                    Image(uiImage: Self.合成(image, 尺寸: proxy.size))
                        .resizable()
                        .widgetAccentedRenderingMode(.accentedDesaturated)
                } else {
                    Color.clear
                        .overlay(alignment: .top) {
                            Image(uiImage: image)
                                .resizable()
                                .widgetAccentedRenderingMode(.accentedDesaturated)
                                .scaledToFill()
                        }
                        .clipped()
                }
            } else {
                ZStack {
                    Rectangle().fill(.quaternary)
                    Image(systemName: 占位符号)
                        .font(.title2)
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    /// 按所在区域裁好（铺满、靠上），再画上渐暗：上面一点给左上角的图标和时间，下面的给名字与标题。
    private static func 合成(_ image: UIImage, 尺寸 size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat.preferred()
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let scale = max(size.width / image.size.width, size.height / image.size.height)
            let width = image.size.width * scale
            image.draw(in: CGRect(x: (size.width - width) / 2, y: 0, width: width, height: image.size.height * scale))
            // 透明模式下图片按亮度变成半透明的玻璃，字是白的：要压得比平时重，名字才读得出来
            let stops: [(CGFloat, CGFloat)] = [(0, 0.55), (0.3, 0.15), (0.42, 0.2), (0.62, 0.68), (1, 0.94)]
            guard let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: stops.map { UIColor.black.withAlphaComponent($0.1).cgColor } as CFArray,
                locations: stops.map(\.0)
            ) else { return }
            context.cgContext.drawLinearGradient(
                gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: []
            )
        }
    }
}

/// 小号小组件的整幅图片。平时放在小组件的背景里；透明、着色模式和待机显示时系统会拿掉背景，
/// 这时改画在内容里，否则小组件上只剩几行字。两个小组件都要挂 `.contentMarginsDisabled()`。
struct 小组件整幅图片: ViewModifier {
    /// 没有可显示的内容时为 false，用普通的底色。
    let 有图: Bool
    let 地址: String?
    let 占位符号: String

    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    @Environment(\.widgetContentMargins) private var margins

    func body(content: Content) -> some View {
        // 小组件停用了系统的内容边距（否则内容画不到边缘），文字的边距在这里补上，图片不留边
        content
            .padding(margins)
            .background {
                if 有图, renderingMode != .fullColor || !showsBackground {
                    小组件图像(地址: 地址, 占位符号: 占位符号, 压暗: true)
                        .clipShape(ContainerRelativeShape())
                }
            }
            .containerBackground(for: .widget) {
                if 有图 {
                    小组件图像(地址: 地址, 占位符号: 占位符号)
                        .overlay { 小组件渐暗() }
                } else {
                    Color(.systemBackground)
                }
            }
    }
}

extension View {
    /// 压在图片上的白字的阴影。透明、着色模式下阴影也会被统一上色成一圈白晕，不加。
    @ViewBuilder
    func 小组件文字阴影(_ renderingMode: WidgetRenderingMode, 不透明度: Double = 0.4, 半径: CGFloat = 2) -> some View {
        if renderingMode == .fullColor {
            shadow(color: .black.opacity(不透明度), radius: 半径)
        } else {
            self
        }
    }
}

/// 图片下半部分渐暗，让压在上面的白字看得清。
struct 小组件渐暗: View {
    var body: some View {
        LinearGradient(
            stops: [
                .init(color: .black.opacity(0), location: 0.4),
                .init(color: .black.opacity(0.35), location: 0.65),
                .init(color: .black.opacity(0.82), location: 1),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

/// 没有内容、被隐藏或需要打开 App 时的说明。
struct 小组件提示: View {
    let 符号: String
    let 文字: Text

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: 符号)
                .font(.title2)
                .foregroundStyle(.tertiary)
            文字
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension View {
    /// 状态不是“正常”时换成对应的说明。
    @ViewBuilder
    func 按状态显示(_ state: 小组件状态, 符号: String) -> some View {
        switch state {
        case .正常:
            self
        case .已隐藏:
            Text(verbatim: "PaperVN")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .需要更新:
            小组件提示(符号: 符号, 文字: Text("打开PaperVN以更新"))
        }
    }
}

// MARK: - 今日生日

/// 只有小号：一个角色的图片铺满，左上角是蛋糕，下面是名字与作品。和 Today 里的生日卡片一样。
struct 生日小组件界面: View {
    let entry: 生日条目

    @Environment(\.widgetRenderingMode) private var renderingMode

    private var character: 小组件生日? {
        entry.状态 == .正常 ? entry.显示的角色(1).first : nil
    }

    var body: some View {
        content
            .modifier(小组件整幅图片(有图: character != nil, 地址: character?.图片, 占位符号: "birthday.cake"))
            .widgetURL(character?.链接.flatMap(URL.init(string:)) ?? 小组件格式.首页)
    }

    @ViewBuilder
    private var content: some View {
        if let character {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 0) {
                    HStack(spacing: 4) {
                        Image(systemName: "birthday.cake.fill")
                        if entry.是明天 {
                            Text("明日")
                        }
                    }
                    .font(.caption.weight(.bold))
                    Spacer(minLength: 0)
                    if entry.角色.count > 1 {
                        下一个按钮
                    }
                }
                .小组件文字阴影(renderingMode, 不透明度: 0.5, 半径: 3)
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: character.名字)
                        .font(小组件格式.标题字体(日语: character.名字是日语, 大小: 15))
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                    if let work = character.作品, !work.isEmpty {
                        Text(verbatim: work)
                            .font(.caption2)
                            .opacity(0.8)
                            .lineLimit(1)
                    }
                }
                .小组件文字阴影(renderingMode)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        } else {
            小组件提示(符号: "birthday.cake", 文字: Text("没有角色生日"))
                .按状态显示(entry.状态, 符号: "birthday.cake")
        }
    }

    /// 不止一个角色过生日时在右上角，轻点换下一个。点按区域比图标大一圈，免得点到整个小组件打开 App。
    private var 下一个按钮: some View {
        Button(intent: PaperVNNextBirthdayIntent()) {
            Image(systemName: "chevron.forward")
                .font(.caption.weight(.bold))
                .padding(.leading, 14)
                .padding(.bottom, 10)
                .padding([.top, .trailing], 2)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("下一个角色"))
    }
}

// MARK: - 今日播出

struct 放送小组件界面: View {
    let entry: 放送条目

    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        let poster = family == .systemSmall && entry.状态 == .正常 ? featured : nil
        Group {
            switch family {
            case .accessoryRectangular: accessory
            case .systemSmall: small
            case .systemMedium: list(showsHeader: false)
            default: list(showsHeader: true)
            }
        }
        .modifier(小组件整幅图片(有图: poster != nil, 地址: poster?.封面, 占位符号: "play.square.stack"))
        .widgetURL(entry.状态 == .正常 ? link(featured) : 小组件格式.首页)
    }

    /// 下一部要播出的；今天的都播完了是最后一部。
    private var featured: 小组件放送? {
        entry.下一部.map { entry.放送[$0] } ?? entry.放送.last
    }

    private var empty: some View {
        小组件提示(
            符号: "play.square.stack",
            文字: entry.仅资料库 ? Text("资料库中没有今日播出的作品") : Text("没有播出的作品")
        )
    }

    private func link(_ item: 小组件放送?) -> URL {
        item?.链接.flatMap(URL.init(string:)) ?? 小组件格式.首页
    }

    private func isNext(_ item: 小组件放送) -> Bool {
        entry.下一部.map { entry.放送[$0].id == item.id } ?? false
    }

    /// 小号：下一部作品的海报铺满，左上角是放送时间，下面是标题与第几话。
    @ViewBuilder
    private var small: some View {
        if let item = featured {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: 小组件格式.时间(item.放送时间))
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    // 透明、着色模式下胶囊会和白字涂成同一种颜色，只留文字
                    .padding(.horizontal, renderingMode == .fullColor ? 8 : 0)
                    .padding(.vertical, renderingMode == .fullColor ? 4 : 0)
                    .background {
                        if renderingMode != .fullColor {
                            EmptyView()
                        } else if isNext(item) {
                            Capsule().fill(.tint)
                        } else {
                            Capsule().fill(.black.opacity(0.45))
                        }
                    }
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: item.标题)
                        .font(小组件格式.标题字体(日语: item.标题是日语, 大小: 15))
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                    放送说明(item: item, 显示时间: false, 是下一部: false)
                        .opacity(0.85)
                }
                .小组件文字阴影(renderingMode)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .按状态显示(entry.状态, 符号: "play.square.stack")
        } else {
            empty.按状态显示(entry.状态, 符号: "play.square.stack")
        }
    }

    /// 中号与大号：按放送时间排列的作品，放得下几行就显示几行。
    @ViewBuilder
    private func list(showsHeader: Bool) -> some View {
        let rowHeight: CGFloat = 38
        let spacing: CGFloat = 6
        Group {
            if entry.放送.isEmpty {
                empty
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    if showsHeader {
                        HStack(spacing: 5) {
                            Image(systemName: "play.square.stack.fill")
                            Text("今日播出")
                            Spacer(minLength: 0)
                            Text(entry.date, format: .dateTime.month().day().weekday(.abbreviated))
                        }
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                    }
                    GeometryReader { proxy in
                        let count = max(1, Int((proxy.size.height + spacing) / (rowHeight + spacing)))
                        VStack(alignment: .leading, spacing: spacing) {
                            ForEach(entry.显示的放送(count)) { item in
                                Link(destination: link(item)) {
                                    放送行(item: item, 是下一部: isNext(item), 已播出: item.放送时间 <= entry.date)
                                        .frame(height: rowHeight)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                }
            }
        }
        .按状态显示(entry.状态, 符号: "play.square.stack")
    }

    /// 锁定屏幕：下一部作品的时间、话数与标题。
    @ViewBuilder
    private var accessory: some View {
        VStack(alignment: .leading, spacing: 1) {
            if entry.状态 == .正常, let item = featured {
                HStack(spacing: 4) {
                    Image(systemName: "play.square.stack.fill")
                    Text(verbatim: 小组件格式.时间(item.放送时间))
                        .monospacedDigit()
                    Text("第\(item.话数)话")
                }
                .font(.headline)
                .widgetAccentable()
                Text(verbatim: item.标题)
                    .lineLimit(2)
            } else {
                HStack(spacing: 4) {
                    Image(systemName: "play.square.stack.fill")
                    Text("今日播出")
                }
                .font(.headline)
                .widgetAccentable()
                if entry.状态 == .需要更新 {
                    Text("打开PaperVN以更新")
                        .foregroundStyle(.secondary)
                } else if entry.状态 == .正常 {
                    (entry.仅资料库 ? Text("资料库中没有今日播出的作品") : Text("没有播出的作品"))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 放送时间、第几话，以及资料库里的状态。
private struct 放送说明: View {
    let item: 小组件放送
    let 显示时间: Bool
    let 是下一部: Bool

    var body: some View {
        HStack(spacing: 6) {
            if 显示时间 {
                Text(verbatim: 小组件格式.时间(item.放送时间))
                    .fontWeight(.bold)
                    .monospacedDigit()
                    .foregroundStyle(是下一部 ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            }
            Text("第\(item.话数)话")
            if let status = item.状态 {
                Text(verbatim: status)
                    .fontWeight(.semibold)
            }
        }
        .font(.caption2)
        .lineLimit(1)
    }
}

private struct 放送行: View {
    let item: 小组件放送
    let 是下一部: Bool
    let 已播出: Bool

    var body: some View {
        HStack(spacing: 10) {
            小组件图像(地址: item.封面, 占位符号: "play.square.stack")
                .aspectRatio(1 / 1.42, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: item.标题)
                    .font(小组件格式.标题字体(日语: item.标题是日语, 大小: 13, 粗细: .semibold))
                    .lineLimit(1)
                放送说明(item: item, 显示时间: true, 是下一部: 是下一部)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        // 和 Today 的播出表一样，已经播出的淡一些
        .opacity(已播出 ? 0.6 : 1)
    }
}
