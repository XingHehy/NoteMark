# Markdown 写法与 NoteMark 分类

NoteMark 的设置页按操作对象分为 **段落格式**、**结构** 和 **字体**。下表区分 Markdown 写法与目前已接入的自动转换。

| 分类 | 功能 | 常见 Markdown 写法 | NoteMark 当前状态 |
| --- | --- | --- | --- |
| 字体 | 加粗 | `**文字**`，也可写 `__文字__` | 已接入 `**文字**` |
| 字体 | 斜体 | `*文字*` 或 `_文字_` | 已接入 `_文字_` |
| 字体 | 删除线 | `~~文字~~` | 已接入 |
| 字体 | 高亮 | `==文字==` | 暂时关闭，输入保持原样；设置中隐藏了此项。这是 Obsidian 等工具使用的扩展语法，不属于 CommonMark 核心语法 |
| 字体 | 行内代码 | `` `代码` `` | 未接入，输入保持原样 |
| 结构 | 分割线 | 单独一行写 `---`、`***` 或 `___` | 已接入：在行首输入其中一种标记并按空格；三种标记可分别开关 |

当前已接入的段落快捷输入见 [README](../README.md)。其中 `[]` 加空格是 NoteMark 的核对清单简写；GitHub Flavored Markdown 中更常见的任务列表写法是 `- [ ]` 和 `- [x]`。NoteMark 的三个反引号加空格会切换 Apple 备忘录的等宽**段落**，并不解析 Markdown 围栏代码块。

注意：`---` 紧跟在一段文字下一行时，在 CommonMark 中也可能被解释为 Setext 二级标题，而不是分割线。

参考：[CommonMark 规范](https://spec.commonmark.org/spec)、[GFM 规范](https://github.github.com/gfm/)、[Obsidian 语法](https://obsidian.md/help/syntax)、[Apple 备忘录格式说明](https://support.apple.com/en-kw/guide/notes/apd1955d3b21/mac)。
