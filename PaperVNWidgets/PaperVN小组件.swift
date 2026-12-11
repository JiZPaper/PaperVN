import SwiftUI
import WidgetKit

@main
struct PaperVN小组件: WidgetBundle {
    var body: some Widget {
        今日生日小组件()
        今日播出小组件()
    }
}

/// 资料库里玩过或看过的作品中，今天过生日的角色（今天没有时显示明天的）。
struct 今日生日小组件: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: 小组件存储.生日种类, provider: 生日时间线()) { entry in
            生日小组件界面(entry: entry)
        }
        .configurationDisplayName("今日生日")
        .description("查看资料库中玩过或看过的作品里今天过生日的角色。")
        // 透明、着色模式下图片画在内容里，要能铺到边缘；边距由界面自己留
        .contentMarginsDisabled()
        .supportedFamilies([.systemSmall])
    }
}

/// 今天播出的动画，与 Today 的放送表相同；可以设置成只显示资料库中的作品。
struct 今日播出小组件: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: 小组件存储.放送种类,
            intent: PaperVNAiringWidgetIntent.self,
            provider: 放送时间线()
        ) { entry in
            放送小组件界面(entry: entry)
        }
        .configurationDisplayName("今日播出")
        .description("查看今天播出的动画与播出时间。")
        // 透明、着色模式下图片画在内容里，要能铺到边缘；边距由界面自己留
        .contentMarginsDisabled()
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular])
    }
}
