# Paper Intelligence

PaperVN 搜索页智能搜索模型（Paper智能）的设备端名称模糊匹配，抽成独立的 Swift Package。读取 `.pvss` 模型文件，按名称搜索视觉小说、角色、会社、制作人员、动画、漫画和轻小说；查询文本不会离开设备。

PaperVN App 直接使用这个 Package（搜索引擎、名称索引、排序器和从名称库构建模型文件），App 里只剩模型文件放在哪里、名称库的静默更新和把详情解码成界面用的类型（`PaperVN/智能搜索/`）。这个 Package 在 Debug 下也按 `-O` 编译：名称匹配和构建索引都是大量循环，不优化时慢几十倍。

## 模型文件

本 Package 不附带模型，支持格式 4 和格式 5 的模型文件（两者的索引部分相同）。

格式 4 的模型在：

```
https://r2-papervn.jizpaper.com/Resources/PaperVNSmartSearch-v4.pvss
```

（格式 3 的旧模型仍在 `Resources/PaperVNSmartSearch.pvss`，供旧版 App 使用，本 Package 不再支持。）

格式 5 不再整个下发：App 从名称库（`https://papervn.jizpaper.com/names/manifest.json` 列出的分片）在设备上构建模型文件（本 Package 的 `智能搜索索引构建`），名称库每天更新新作品。索引和格式 4 相同，另外带着搜索结果卡片的详情（`命中.详情`、`详情(_:)`）和手动标题（`手动标题()`）。模型搜索时按内存映射读取，不会整个复制进内存。

## 使用

```swift
import PaperIntelligence

let 引擎 = 智能搜索引擎(模型URL: 模型文件URL)
let 结果 = try await 引擎.搜索("Ever17")
for 命中 in 结果.命中 {
    print(命中.类型, 命中.编号, 命中.概率)
}
```

- `编号`：视觉小说、角色、会社、制作人员是 VNDB 编号（如 `v17`、`c6487`、`p98`、`s216`）；动画、漫画、轻小说是 `a`、`m`、`n` 加 MAL ID。
- `空概率`：输入不像任何一个名字的概率。
- `系列`：同系列的视觉小说这个值相同；`所属作品`：角色的主要出场作品。
- `智能搜索模型文件.读取标识(url)` 只读文件开头就能取得模型标识，开头的日期可以用来比较新旧。
- 替换模型文件后调用 `卸载()`，下次搜索时重新加载。
- `智能搜索引擎(模型URL:准备:)`：模型文件还读不出来时先调用 `准备`（例如从名称库构建），完成后再读。

## 文件格式

`"PVSS"` | 格式版本 UInt32 | 头长度 UInt32 | 头 JSON | 各段数据（16 字节对齐，小端序）。头 JSON 的 `sections` 记录各段的偏移和长度。目前只支持格式版本 4：在名称片段索引之外还有读音索引（汉字的拼音、假名的罗马字，读音表和规则在 `phonetic` 段里，随模型下发），排序器还会用到编辑距离、名字标记、数字和条目的静态特征。

## 测试

```sh
swift test
```

默认使用 App 里预装的模型，也可以用环境变量 `PAPER_INTELLIGENCE_MODEL` 指定模型文件；找不到模型时跳过测试。环境变量 `PAPER_INTELLIGENCE_PARITY` 指定一份一致性样例（生成模型时一起输出的查询与前 5 个结果）时，会检查这里算出的结果和生成模型时的一致。

## 许可

CC BY-SA 4.0（见 `LICENSE`）。模型里的中文标题、别名和标签来自 [Bangumi](https://bgm.tv/) wiki 数据存档（[bangumi/Archive](https://github.com/bangumi/Archive)），这部分仍受 Bangumi 的条款约束。模型的训练方式与数据不公开。
