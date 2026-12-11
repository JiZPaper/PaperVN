#if os(iOS)
import SwiftUI

/// 引导和语言设置使用相同的标题选择与冲突处理。
struct 作品标题设置区: View {
    @AppStorage(App设置键.preferredTitleLang) private var preferredTitleLang: 标题语言 = .original
    @AppStorage(App设置键.fallbackTitleLang) private var fallbackTitleLang: 标题语言 = .original
    @AppStorage(App设置键.subTitleLang) private var subTitleLang: 副标题语言 = .none
    @AppStorage(App设置键.allowUnofficialTitles) private var allowUnofficialTitles = false

    var body: some View {
        Section {
            Picker("偏好语言", selection: $preferredTitleLang) {
                ForEach(标题语言.allCases) { language in
                    Text(verbatim: language.localizedTitle)
                        .tag(language)
                }
            }

            Picker("备用语言", selection: $fallbackTitleLang) {
                ForEach(标题语言.allCases) { language in
                    Text(verbatim: language.localizedTitle)
                        .tag(language)
                        .disabled(
                            preferredTitleLang != .original
                                && language == preferredTitleLang
                        )
                }
            }
            .disabled(preferredTitleLang == .original)

            Picker("副标题语言", selection: $subTitleLang) {
                ForEach(副标题语言.allCases) { language in
                    Text(verbatim: language.localizedTitle)
                        .tag(language)
                        .disabled(
                            language != .none
                                && language.对应的标题语言 == preferredTitleLang
                        )
                }
            }

            Toggle("非官方标题", isOn: $allowUnofficialTitles)
        } header: {
            Text("标题")
        } footer: {
            Text("PaperVN按照“偏好语言＞备用语言＞默认标题”的顺序获取标题。")
        }
        .onChange(of: preferredTitleLang) { _, newValue in
            normalizeTitleLanguageSettings(preferred: newValue)
        }
        .onChange(of: fallbackTitleLang) { _, newValue in
            if preferredTitleLang != .original,
               newValue == preferredTitleLang {
                fallbackTitleLang = .original
            }
        }
        .onChange(of: subTitleLang) { _, newValue in
            if newValue != .none,
               newValue.对应的标题语言 == preferredTitleLang {
                subTitleLang = .none
            }
        }
        .onAppear {
            normalizeTitleLanguageSettings(preferred: preferredTitleLang)
        }
    }

    private func normalizeTitleLanguageSettings(preferred: 标题语言) {
        if preferred == .original || fallbackTitleLang == preferred {
            fallbackTitleLang = .original
        }

        if subTitleLang != .none,
           subTitleLang.对应的标题语言 == preferred {
            subTitleLang = .none
        }
    }
}

struct 显示类型设置区: View {
    @AppStorage(作品类型显示设置.键(.anime)) private var animeEnabled = true
    @AppStorage(作品类型显示设置.键(.manga)) private var mangaEnabled = true
    @AppStorage(作品类型显示设置.键(.lightNovel)) private var lightNovelEnabled = true
    @AppStorage(作品类型显示设置.键(.visualNovel)) private var visualNovelEnabled = true

    private func binding(_ type: 作品类型) -> Binding<Bool> {
        switch type {
        case .anime: $animeEnabled
        case .manga: $mangaEnabled
        case .lightNovel: $lightNovelEnabled
        case .visualNovel: $visualNovelEnabled
        }
    }

    private var enabledCount: Int {
        [animeEnabled, mangaEnabled, lightNovelEnabled, visualNovelEnabled].filter { $0 }.count
    }

    var body: some View {
        Section {
            ForEach([作品类型.visualNovel, .anime, .manga, .lightNovel]) { type in
                let isOn = binding(type)
                Button {
                    isOn.wrappedValue.toggle()
                } label: {
                    HStack {
                        Label(type.localizedTitle, systemImage: type.symbolName)
                            .foregroundStyle(.primary)
                        Spacer(minLength: 12)
                        if isOn.wrappedValue {
                            Image(systemName: "checkmark")
                                .fontWeight(.semibold)
                                .foregroundStyle(.tint)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // 至少保留一种类型
                .disabled(isOn.wrappedValue && enabledCount == 1)
                .accessibilityAddTraits(isOn.wrappedValue ? .isSelected : [])
            }
        } footer: {
            Text("在搜索结果中只显示选中的类型。")
        }
    }
}
#endif
