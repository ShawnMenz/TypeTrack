# TypeTrack

**[下载 macOS 版](https://github.com/ShawnMenz/TypeTrack/releases/latest/download/TypeTrack-macOS-universal.zip)** · [版本发布页](https://github.com/ShawnMenz/TypeTrack/releases) · [English](README.md) · [MIT 协议](LICENSE)

输入 LeetCode 题号，在 [Typora](https://typora.io/) 中打开一份 Markdown 笔记。写完题解，记录掌握程度，下次打开总览就能看到该复习哪些题。TypeTrack 在打开笔记或记录评分后自动退出，无需常驻后台。所有笔记保存在你选择的文件夹里。

> [!NOTE]
> **AI 辅助开发声明**  
> 本项目在代码实现、测试和文档编写中大量使用了 OpenAI Codex。应用运行时不调用 AI 服务。自动化测试覆盖了本地主要流程，第三方接口和编辑器行为仍可能变化。建议定期备份笔记。欢迎在 [Issues](https://github.com/ShawnMenz/TypeTrack/issues) 提交不含私人信息的最小复现示例。

## 快速开始

需要 **macOS 13 或更高版本**，并已安装 Typora。通用安装包支持 Apple 芯片和 Intel Mac。此版本暂未提供 Windows 应用。

1. 在[发布页](https://github.com/ShawnMenz/TypeTrack/releases/latest)下载 **TypeTrack-macOS-universal.zip**，解压并将 `TypeTrack.app` 移到「应用程序」。GitHub 自动生成的 Source code 只包含源码。建议仅保留一份应用，避免系统打开其他副本。
2. 首次启动时选择专用笔记目录，默认为 `~/Documents/TypeTrack`。可以直接输入路径。
3. 输入 `283` 并按 **⌘ Return**。Typora 会打开 `02 - Two Pointers` 中的 Move Zeroes 笔记。也可以粘贴 `283, 253, 1101` 批量导入，支持多行、题目短名及题目链接。
4. 写好题解并保存。按住 **⌘** 点击笔记里的「记录练习」，选择掌握程度。如果编辑器限制自定义链接，可在 TypeTrack 搜索题号，点击对应行右侧的评分按钮。
5. 在 TypeTrack 按 **⌘D** 打开总览。点击题名回到笔记。跨天后点击「刷新今日计划」或重新启动应用，即可重新计算到期题目。

应用使用临时签名，未经过 Apple 公证。若 macOS 阻止打开下载的应用，可以按下方说明从源码构建。发布页附有 SHA-256 校验文件。

## 复习安排

新题导入后只标记为「未练」。首次评分才开始排期。每次评分都从当天算起，按本地日历计算下一次复习日期。总览将逾期最久的题排在前面，同时按知识点和难度统计进度，并显示连续练习天数。

| 评分 | 判断标准 | 默认间隔 |
| --- | --- | --- |
| 🔴 重练 | 没有想出主要思路 | 1 天 |
| 🟡 巩固 | 思路清楚，写代码时卡住了 | 3 天 |
| 🟢 熟练 | 能够独立写对 | 7 天 |

在「设置（⌘,）→ 复习与导入」中，每档可以单独设为 1 到 3650 之间的整数天。新间隔从下一次评分开始生效，原有排期不变。同一天重复提交相同评分和相同到期日只记一次。改分会保留历史，按最新一次排期。

## 语言与笔记模板

在设置顶部切换界面和总览的语言。新笔记语言可以跟随界面，也可固定为英文或简体中文。切换语言不会修改已有题名、分类目录或存储字段。

在「笔记模板」中选择要编辑的语言。两种语言的模板独立保存，可以用第 283 题预览替换结果，也可以单独恢复默认模板。只需编辑 Markdown 正文，应用会自动添加 YAML，并补上缺少的评分和总览链接。模板只用于新笔记。默认 Python 代码区为 22 道常用题提供方法签名，其他题保留代码填写区。

| 模板变量 | 生成的内容 |
| --- | --- |
| `{{id}}`、`{{title}}`、`{{slug}}` | 题号、题名、题目短名 |
| `{{difficulty}}`、`{{topic}}`、`{{tags}}` | 难度、主要知识点、标签 |
| `{{date}}` | 本地创建日期 |
| `{{url}}`、`{{review_url}}`、`{{hub_url}}` | 原题、评分窗口和总览的链接地址 |
| `{{statement}}` | 含标题的可选题面。启用题面时，缺少该变量会把题面追加到末尾 |
| `{{python}}` | Python 起始代码，建议放入 Python 代码块 |

例如，可以把笔记正文精简成以下模板。

```markdown
# {{id}}. {{title}}

[原题]({{url}}) · [记录练习]({{review_url}}) · [返回总览]({{hub_url}})

{{statement}}
## 需要保持的不变量

## 容易出错的地方
```

## 联网与本地数据

- 应用先查已有笔记，再查内置的 174 道题目索引。未收录的题目默认联网查询元数据。关闭联网后，TypeTrack 会跳过所有网络请求。
- **自动获取完整题面**默认关闭。启用后，新建笔记时会请求公开题面，离线索引中的题目也适用。中文笔记优先从 leetcode.cn 获取中文题面，缺失时尝试从 leetcode.com 获取英文题面。元数据统一使用国际站。若题面不可用，笔记会保留原题链接。应用不登录账号、不获取受限题面，也不提交代码。
- 题面以过滤后的 HTML 嵌入 Markdown，尽量保留示例、列表和公式。图片保留远程地址，编辑器显示笔记时可能加载图片。排版可能与网页略有差异。查询只会发送题号或短名，不会上传题解或评分。
- 请在单题笔记的 YAML 下方编辑，保留文件名和头部字段。`00 - LeetCode Hub.md` 会在刷新时重新生成，`01 - Review Log.md` 保存练习历史。请备份整个笔记目录。个人设置与自定义模板保存在 macOS 用户偏好设置中。
- 从 0.1 升级时选择原目录即可，题解、评分记录和已排好的日期都会保留。重复导入只会打开已有笔记，不会自动补题面或覆盖模板。

## 从源码构建与测试

安装 Xcode 或 Apple 命令行工具后，在仓库根目录执行以下命令。

```sh
zsh Test.command
zsh Build.command
open TypeTrack.app
```

构建双架构版本可使用 `zsh Build.command --universal`。项目使用 Swift 和系统框架，无第三方包依赖。测试使用临时目录和模拟网络响应。如果目录中已存在同名应用，构建脚本会给新版本文件名加上时间戳。

## 致谢与授权

本项目受到 [Obsidian LeetTrack](https://github.com/Chillaxhson/obsidian-leet-track) 启发，部分题目分类依据该项目 MIT 授权的映射表调整。详见[第三方声明](Resources/NOTICE.txt)。本项目独立开发，与 LeetCode、Typora 和 Obsidian 均无官方关联。

TypeTrack 源码采用 [MIT 协议](LICENSE)。LeetCode 题面及图片的权利归相应权利人所有。发行包不包含题面与题解。
