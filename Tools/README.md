# PaperVN 工具

以下命令均在仓库根目录执行。

## Paparu视觉小说图像数据集

`收集Paparu视觉小说图像数据集.py`使用项目内的
`PaperVN/Resources/vndb_id_connector.json`作为唯一的 VNDB、Steam 与 Bangumi ID 映射来源。
脚本按 VNDB ID 去重，因此同一部作品的多个发行版本不会变成多个识别类别。

默认选择映射文件中的前200部有 Steam 或 Bangumi ID 的作品，并且可以断点续跑：

```sh
python3 "Tools/收集Paparu视觉小说图像数据集.py"
```

输出默认写入 `../训练数据/Paparu图像数据集/`，包括：

- `dataset.sqlite3`：可断点续跑的状态、作品、角色、来源响应和图片清单；
- `images/`：下载的 VNDB、Steam、Bangumi 图片；
- `titles.jsonl`、`characters.jsonl`、`assets.jsonl`：供后续训练或索引使用的导出清单；
- `selected_titles.json`：本次固定选择的200部作品。

VNDB提供作品截图、封面和角色图片；Steam主要提供商店截图；Bangumi主要补充封面和作品元数据。
Bangumi或Steam某个ID不存在时会记录错误并继续处理其他来源。

手动补图时，将图片放进：

```text
../训练数据/Paparu图像数据集/manual/v123/
```

其中目录名必须是 VNDB ID。重新运行脚本后，图片会被复制到 `images/v123/manual/` 并写入同一份清单。

常用选项：

```sh
python3 "Tools/收集Paparu视觉小说图像数据集.py" --dry-run --limit 200
python3 "Tools/收集Paparu视觉小说图像数据集.py" --limit 200 --retry-failed
python3 "Tools/收集Paparu视觉小说图像数据集.py" --skip-bangumi
```

# 智能搜索模型

搜索页的智能搜索模型（Paper智能）在设备上做名称模糊匹配，搜索不向任何平台发请求，结果卡片的内容也来自设备，只有封面图片联网读取。从格式 5 起分成两部分：

- **名称库**：每个条目（视觉小说、角色、会社、制作人员、动画、漫画、轻小说）的全部名字、热度、作品组，以及搜索结果卡片要显示的详情。服务器上只有这一份（`/srv/papervn/library-matches/names/`，按类型和编号区间分片），后台“作品标题”和每天的新作品都直接写进它，发布到 `https://papervn.jizpaper.com/names/`（`PaperVN服务/deploy/vps/name-library.mjs`）。App 只下载 sha256 有变化的分片（`PaperVN/智能搜索/智能搜索模型下载.swift`）。
- **排序器**：排序器权重、读音表和召回参数，只在重新训练时改变，作为名称库的一个文件一起发布。

名称索引和读音索引不下发：App 在设备上从名称库构建模型文件（`Packages/Paper Intelligence` 的 `智能搜索索引构建`，第一次启动和名称库更新后各一次，几秒），服务器也用同样的方式构建（`PaperVN服务/deploy/vps/name-library.mjs` 的 `buildModel`）。两边必须逐字节一致，并且和训练时的索引一致：改构建方式后要跑 `node ../PaperVN服务/deploy/vps/name-library.mjs parity …` 并对比 App 构建出的文件。搜索代码只有两份：App 直接使用的公开 `Packages/Paper Intelligence`（Debug 下也按 `-O` 编译）和服务器的 `PaperVN服务/deploy/vps/hiro-search.mjs`，改搜索逻辑时两边一起改。训练方式与数据不公开。

App 安装包里预装一份名称库（`PaperVN/Resources/PaperVNNames.pvsn`，约 30 MB）。它不进仓库：克隆后先运行 `Tools/R2模型.sh 下载`（`archive.sh` 会自动运行），它按 `Tools/R2模型清单.txt` 从 R2 的 `Build/` 目录下载并核对校验值。打包前用服务器上最新的名称库重新生成（`node ../PaperVN服务/deploy/vps/name-library.mjs bundle <发布目录> PaperVN/Resources/PaperVNNames.pvsn`），再运行 `Tools/R2模型.sh 发布 PaperVN/Resources/PaperVNNames.pvsn` 上传并更新清单，提交清单。预装的比服务器旧也没关系，App 启动后只补下载有变化的分片。

已发布的旧版 App 用的格式 3 模型仍在 `https://r2-papervn.jizpaper.com/Resources/PaperVNSmartSearch.pvss`，不要覆盖或删除（格式 4 没有发布过）。

# “为你推荐”模型

“为你推荐”里的动画、漫画、轻小说与视觉小说都来自同一个模型 `PaperVN/Resources/PaperVNWorkRecommendation.pvwr`（App 端代码在 `PaperVN/非用户界面/推荐/`）。和 Hiro智能一样，仓库里只有模型文件，训练方式与数据不公开。

设备上每次打开 Today 时按资料库重新计算，只要几毫秒，不需要登录 VNDB，也没有后台分析。App 安装包里预装了一份，更新放在 `https://r2-papervn.jizpaper.com/Resources/PaperVNWorkRecommendation.pvwr`；服务器上的模型比正在用的新（标识开头的构建日期更晚）时，App 会弹出“更新“为你推荐”模型”提示。发布新模型时同样要让 App 资源和 R2 上的文件一致：

```sh
R2_ACCOUNT_ID=… R2_ACCESS_KEY_ID=… R2_SECRET_ACCESS_KEY=… R2_BUCKET=papervn \
  python3 Tools/上传到R2.py PaperVN/Resources/PaperVNWorkRecommendation.pvwr Resources/PaperVNWorkRecommendation.pvwr
```

文件格式：`PVWR`、UInt32 标识长度、标识、UInt32 原文长度、raw DEFLATE 压缩的 JSON；作品编号与智能搜索模型相同（`作品搜索结果.编号`）。

# 视觉小说引擎库

运行视觉小说用到的两个引擎库体积很大，不进仓库，第一次编译或归档前要在本机编好（`Tools/archive.sh` 缺库时会中止）：

```sh
Tools/构建Siglus.sh     # siglus_rs（MPL-2.0）→ Dependencies/Siglus/SiglusCore.xcframework，约 15 分钟
Tools/构建KiriKiri.sh   # krkr2（MIT）→ Dependencies/KiriKiri/KiriKiriCore.xcframework 和界面资源，第一次约 1 小时
```

源码放在仓库外的 `../第三方源码/`：`siglus_rs`、`krkr2`、`vcpkg`（`git clone` 对应仓库即可，提交号记在 `Dependencies/Siglus/SIGLUS_RS_COMMIT` 和 `Dependencies/KiriKiri/KRKR2_COMMIT`）。需要 rustup（`aarch64-apple-ios`、`aarch64-apple-ios-sim`）以及 Homebrew 的 `nasm`、`yasm`、`bison`。PaperVN 对 krkr2 的修改在 `Dependencies/KiriKiri/patches/krkr2-ios.patch`，脚本会自动打上；两个脚本都会顺便更新许可页面用的依赖列表（`PaperVN服务/deploy/vps/legal/license/`）。

# 归档与上传

App Store 版本只支持 iOS 26 及以上，TestFlight 构建开放到 iOS 18。项目 Release 配置的部署目标是 26.0（在 Xcode 里直接 Archive 得到的就是上架构建），Debug 配置是 18.0（日常编译即可发现未加 `#available` 守卫的新 API）。

```sh
Tools/archive.sh testflight            # 最低 iOS 18，归档后在 Organizer 中打开
Tools/archive.sh testflight --upload   # 最低 iOS 18，直接上传到 App Store Connect
Tools/archive.sh appstore              # 最低 iOS 26
Tools/archive.sh appstore --upload
```

脚本会检查主程序与扩展的 `MinimumOSVersion`，不符合预期时中止。上传使用 `ExportOptions-AppStoreConnect.plist`，build 号由 App Store Connect 自动递增，需要本机 Xcode 已登录开发者账户。

同一版本号下会有两个构建：iOS 18 构建只分发给 TestFlight 测试组，提交审核时必须选择最低 iOS 26 的构建。
