import Combine
import Foundation
import SwiftUI
import UIKit

// Today的语录栏目与“为你推荐”的视图模型。

struct Today语录栏目: View {
    let quote: 探索语录?
    let isLoading: Bool
    let errorMessage: String?
    let onReload: () -> Void
    let onSelectCharacter: (探索语录角色) -> Void
    let onSelectVisualNovel: (探索语录作品) -> Void
    var usesTodayContainerStyle = false
    var usesWideLayout = false

    @AppStorage(App设置键.staffNameLang)
    private var staffNameLang: 制作人员语言 = .romaji
    @AppStorage(App设置键.preferredTitleLang)
    private var preferredTitleLang: 标题语言 = .original
    @AppStorage(App设置键.fallbackTitleLang)
    private var fallbackTitleLang: 标题语言 = .original
    @AppStorage(App设置键.allowUnofficialTitles)
    private var allowUnofficialTitles = false

    private var containerBackground: Color {
        usesTodayContainerStyle
            ? Color.平台次级分组背景
            : Color.secondary.opacity(0.08)
    }

    private var containerStroke: Color {
        usesTodayContainerStyle
            ? .clear
            : Color.secondary.opacity(0.24)
    }

    private var containerCornerRadius: CGFloat {
        usesTodayContainerStyle ? 28 : (usesWideLayout ? 20 : 26)
    }

    var body: some View {
        Group {
            if let quote {
                quoteContent(quote)
            } else if let errorMessage {
                探索加载失败提示(message: errorMessage, retry: onReload)
                    .frame(maxWidth: .infinity, minHeight: 128)
            } else {
                quotePlaceholder
            }
        }
        .listRowInsets(
            EdgeInsets(top: 0, leading: 0, bottom: 8, trailing: 0)
        )
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private var quotePlaceholder: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "quote.opening")
                .font(.title2)
                .foregroundStyle(.tertiary)

            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Color.secondary.opacity(0.14))
                .frame(maxWidth: .infinity)
                .frame(height: 15)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Color.secondary.opacity(0.1))
                .frame(width: 190, height: 15)

            Divider()
                .padding(.top, 2)

            ForEach(0..<2, id: \.self) { _ in
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color.secondary.opacity(0.12))
                        .frame(width: 20, height: 20)
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color.secondary.opacity(0.12))
                        .frame(width: 126, height: 14)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .平台卡片容器(
            background: containerBackground,
            stroke: containerStroke,
            cornerRadius: containerCornerRadius,
            lightModeShadowOpacity: 0,
            shadowRadius: 10,
            shadowY: 0
        )
        .accessibilityHidden(true)
    }

    private func quoteContent(_ quote: 探索语录) -> some View {
        Group {
            if usesWideLayout {
                HStack(alignment: .top, spacing: 18) {
                    quoteText(quote)
                        .padding(.vertical, 16)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if hasSources(quote) {
                        Divider()

                        quoteSources(quote)
                            .padding(.vertical, 16)
                            .frame(maxWidth: 360, alignment: .leading)
                    }
                }
                .padding(.horizontal, 18)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    quoteText(quote)
                        .padding(.vertical, 12)

                    if hasSources(quote) {
                        Divider()

                        quoteSources(quote)
                            .padding(.vertical, 12)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .平台卡片容器(
            background: containerBackground,
            stroke: containerStroke,
            cornerRadius: containerCornerRadius,
            lightModeShadowOpacity: 0,
            shadowRadius: 10,
            shadowY: 0
        )
    }

    private func quoteText(_ quote: 探索语录) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: "quote.opening")
                .font(.title2)
                .foregroundStyle(.secondary)

            Text(verbatim: quote.quote)
                .font(.body)
                .multilineTextAlignment(.leading)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func hasSources(_ quote: 探索语录) -> Bool {
        quote.character != nil || quote.visualNovel != nil
    }

    @ViewBuilder
    private func quoteSources(_ quote: 探索语录) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let character = quote.character {
                Button {
                    onSelectCharacter(character)
                } label: {
                    let name = 人物名称工具.显示名称(
                        name: character.name,
                        original: character.original,
                        偏好: staffNameLang
                    )
                    let localizedSource = String(
                        localized: "来自“\(name)”"
                    )
                    quoteSourceLabel(
                        icon: "person.crop.rectangle.stack",
                        text: 探索人物名称富文本(
                            localizedSource,
                            language: staffNameLang,
                            size: 16
                        )
                    )
                }
                .buttonStyle(.plain)
            }

            if let vn = quote.visualNovel {
                Button {
                    onSelectVisualNovel(vn)
                } label: {
                    quoteSourceLabel(
                        icon: "zipper.page",
                        text: Today语录来源文本.作品(
                            vn,
                            偏好: preferredTitleLang,
                            备用: fallbackTitleLang,
                            允许非官方标题: allowUnofficialTitles
                        )
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func quoteSourceLabel(
        icon: String,
        text: AttributedString
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(.secondary)
                .frame(width: 20, alignment: .center)
            Text(text)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}
