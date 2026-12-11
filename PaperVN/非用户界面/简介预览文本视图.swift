import SwiftUI

struct 简介预览文本视图: View {
    let text: String
    let lineLimit: Int
    var onTruncationChange: ((Bool) -> Void)? = nil

    @State private var visibleHeight: CGFloat = 0
    @State private var fullHeight: CGFloat = 0
    @State private var prefixHeights: [String: CGFloat] = [:]

    var body: some View {
        let computedLines = Self.computeLines(text)
        let candidates = Self.computeBlankLineCandidates(lines: computedLines, lineLimit: lineLimit)
        let preview = Self.computePreviewText(
            lines: computedLines,
            candidates: candidates,
            lineLimit: lineLimit,
            prefixHeights: prefixHeights
        )

        Text(verbatim: preview)
            .lineLimit(lineLimit)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { newHeight in
                if abs(visibleHeight - newHeight) > 0.5 {
                    visibleHeight = newHeight
                }
            }
            .background(alignment: .topLeading) {
                measurementViews(lines: computedLines, candidates: candidates)
                    .hidden()
                    .accessibilityHidden(true)
            }
            .onChange(of: isTruncated, initial: true) { _, newValue in
                onTruncationChange?(newValue)
            }
    }

    private var isTruncated: Bool {
        visibleHeight > 0 && fullHeight > visibleHeight + 1
    }

    /// 合并连续空行后的显示文本。
    private static func computeLines(_ text: String) -> [String] {
        var result: [String] = []
        for line in 简介预览文本处理.外部显示文本(text)
            .components(separatedBy: "\n") {
            if 简介预览文本处理.是空白行(line),
               result.last.map(简介预览文本处理.是空白行) ?? true {
                continue
            }
            result.append(简介预览文本处理.是空白行(line) ? "" : line)
        }
        return result
    }

    /// 后面还有内容、且可能落在最后一行可见位置（index < lineLimit）的空行位置。
    private static func computeBlankLineCandidates(lines: [String], lineLimit: Int) -> [Int] {
        guard lineLimit >= 2 else { return [] }
        let upperBound = min(lineLimit, lines.count - 1)
        guard upperBound > 1 else { return [] }
        return (1..<upperBound).filter { lines[$0].isEmpty }
    }

    private static func prefix(lines: [String], before index: Int) -> String {
        lines[..<index].joined(separator: "\n")
    }

    // SwiftUI 对中日文按词断行，无法用 TextKit 复现，
    // 因此直接用隐藏的 Text 量出空行前那段文字占几行。
    @ViewBuilder
    private func measurementViews(lines: [String], candidates: [Int]) -> some View {
        ZStack(alignment: .topLeading) {
            let fullText = lines.joined(separator: "\n")
            // 只需量到 lineLimit + 1 行即可判断是否截断，无需排版整篇长简介
            measuredText(fullText, lineLimit: lineLimit + 1) {
                if abs(fullHeight - $0) > 0.5 {
                    fullHeight = $0
                }
            }
            .id(fullText)

            let candidatePrefixes = candidates.map { Self.prefix(lines: lines, before: $0) }
            // 以文字本身为标识，文字变化时重建视图以重新触发测量。
            ForEach(candidatePrefixes, id: \.self) { prefix in
                measuredText(prefix, lineLimit: lineLimit) {
                    let key = "all|\(prefix)"
                    if abs((prefixHeights[key] ?? -1) - $0) > 0.5 {
                        prefixHeights[key] = $0
                    }
                }
                measuredText(prefix, lineLimit: lineLimit - 1) {
                    let key = "fits|\(prefix)"
                    if abs((prefixHeights[key] ?? -1) - $0) > 0.5 {
                        prefixHeights[key] = $0
                    }
                }
                if lineLimit >= 3 {
                    measuredText(prefix, lineLimit: lineLimit - 2) {
                        let key = "short|\(prefix)"
                        if abs((prefixHeights[key] ?? -1) - $0) > 0.5 {
                            prefixHeights[key] = $0
                        }
                    }
                }
            }
        }
    }

    private func measuredText(
        _ string: String,
        lineLimit: Int?,
        onHeight: @escaping (CGFloat) -> Void
    ) -> some View {
        Text(verbatim: string)
            .lineLimit(lineLimit)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { newHeight in
                onHeight(newHeight)
            }
    }

    /// 空行前的文字正好占 lineLimit - 1 行，即该空行落在最后一行可见位置。
    private static func blankLineIsLastVisible(
        lines: [String],
        index: Int,
        lineLimit: Int,
        prefixHeights: [String: CGFloat]
    ) -> Bool {
        let prefix = prefix(lines: lines, before: index)
        guard let all = prefixHeights["all|\(prefix)"],
              let fits = prefixHeights["fits|\(prefix)"],
              all > 0,
              abs(all - fits) < 0.5 else {
            return false
        }
        guard lineLimit >= 3 else { return true }
        guard let short = prefixHeights["short|\(prefix)"] else {
            return false
        }
        return short < fits - 0.5
    }

    private static func computePreviewText(
        lines: [String],
        candidates: [Int],
        lineLimit: Int,
        prefixHeights: [String: CGFloat]
    ) -> String {
        // 最后一行可见的是空行且后面还有内容时，系统不会显示省略号，手动补上。
        guard let index = candidates.first(where: {
            blankLineIsLastVisible(
                lines: lines,
                index: $0,
                lineLimit: lineLimit,
                prefixHeights: prefixHeights
            )
        }) else {
            return lines.joined(separator: "\n")
        }
        return (lines[..<index] + ["…"]).joined(separator: "\n")
    }
}
