# BUG_KNOWLEDGE.md（入口）

> ⚠️ **本项目不再维护独立的经验库副本。**
>
> 统一经验库位于：
>
> ```
> ~/Documents/开发文档/BUG_KNOWLEDGE.md
> ```
>
> 修改代码前必读。`universal` 分区（U-01 ~ U-07）对所有项目强制适用，
> 其余分区按本次改动的技术域选择性阅读。

## 为什么改成单一入口

此前 MacMediaTools 与 MediaDownloader 各有一份经验库，导致：

- 同一条方法论（如「静默降级必须告警」「签名变化使授权失效」）在两处重复沉淀，措辞还不一致；
- 新项目（MediaDownloader）没有经验库，本次排查的教训无处落盘；
- 无法按「适用范围」检索，只能按项目翻找。

现已合并为单一文件，条目带稳定 ID（`U-*` / `SW-*` / `MP-*` / `BD-*` / `IO-*` / `NET-*`）
与「适用范围」分区，`关联条目` 字段用于交叉引用。

## 本项目的快捷入口

| 本项目常踩的分区 | 说明 |
|------------------|------|
| `universal` | U-01 ~ U-07，任何改动前都读 |
| `swiftui-macos` | 布局模板、嵌套分栏、手势冲突（见 `AGENTS.md`） |
| `media-processing` | 像素格式、UTType、帧质量评分 |
| `build-deploy` | BD-01 ~ BD-06，安装与签名 |
| `file-io` | 沙盒导出、ExFAT、写覆盖 |

## 如何补充经验

1. 复盘文档放 `~/Documents/开发文档/MacMediaTools/bug/bug-report-*.md`；
2. 用 `bug-knowledge-curator` skill 提炼，**写入统一经验库**（不是本项目）；
3. 若条目只对本项目成立，在条目里注明适用范围，而不是另建文件。
