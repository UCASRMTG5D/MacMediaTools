# BUG_KNOWLEDGE.md（经验条目入口）

> 本项目的避坑经验已并入开发者本地统一经验库，不随公开仓库分发。
>
> 修改代码前请阅读本地统一经验库。本文件仅说明到哪里找、以及本项目有哪些条目。

## 本项目相关的经验分区

| 分区 | 内容 |
|------|------|
| `universal` | 排查与修复方法论，任何改动前都读 |
| `swiftui-macos` | 布局模板、嵌套分栏、手势冲突（另见 `AGENTS.md`） |
| `media-processing` | 像素格式、UTType、帧质量评分 |
| `build-deploy` | 安装路径、签名、构建缓存 |
| `file-io` | 沙盒导出、ExFAT、写覆盖 |

## 本项目沉淀的条目

| 条目 | 主题 |
|------|------|
| SW-01 | NavigationSplitView 详情区必须约束填充 |
| SW-02 | 详情区禁止嵌套 HSplitView / NSSplitView |
| SW-05 | Image.aspectRatio 在 ZStack 中需显式填满 |
| SW-06 | ScrollView 内禁止用 .offset() 拖动 |
| MP-01 | UTType 禁止强制解包动态 UTI |
| MP-02 | AVFoundation 像素格式字节序因架构而异 |
| MP-03 | CGContext 禁止直接用源图 bitmapInfo |
| MP-04 | 图像质量绝对阈值不可跨视频通用 |
| MP-05 | 视频帧去重须用时序滑动窗口 |
| BD-01 | 安装路径禁止降级到 ~/Applications |
| IO-02 | 沙盒导出：源文件授权 ≠ 目录写权限 |
| IO-03 | ExFAT「已锁定」先查格式与扩展名一致性 |

## 贡献经验

复盘文档放项目 `bug-reports/` 目录，提炼后写入开发者本地统一经验库；
若条目只对本项目成立，在条目内注明适用范围。
