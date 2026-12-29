# Reset Watch

[English](README.md) · **简体中文**

在 Mac 桌面查看 Codex 全站重置预告和个人额度。菜单栏应用负责同步和提醒，原生 WidgetKit 小组件显示最近的时间。

<p>
  <img src="Docs/medium.png" width="344" alt="深色中号组件，突出最近一次预告和周额度剩余百分比" />
  <img src="Docs/large.png" width="344" alt="深色大号组件，按时间列出三场预告和每周额度重置时间" />
</p>

图片由 SwiftUI 使用模拟数据渲染。小组件、菜单栏和新提醒跟随 Mac 的首选语言。中文环境显示简体中文，其他语言显示英文。日期和星期跟随界面语言，时间按本地时区采用 24 小时制，通知按事件发生时的 UTC 偏移显示。中号突出最近一次预告，大号按时间列出最近三场。进度条表示剩余额度，剩余 15% 及以下时使用警示色。桌面单色模式仍可通过数字和进度条读取余量。

## 数据来源与致谢

**全站重置**　感谢社区站点 [Codex Reset](https://codex-reset.com/) 的维护者整理重置公告并开放数据。Reset Watch 直接读取[重置预告](https://codex-reset.com/api/forecast)和[事件时间线](https://codex-reset.com/api/timeline)，无需保持网页打开。点击桌面卡片左下角的 **codex-reset.com**，或在菜单栏选择「打开 Codex Reset」，即可查看来源。

**个人额度**　剩余额度和个人重置时间由 Mac 上的官方 Codex CLI 提供。Reset Watch 不会向 codex-reset.com 发送账号信息、个人额度、聊天内容或令牌。详见[安全与隐私](SECURITY.zh-CN.md)。

**数据再利用**　个人自用无需在界面上署名。对外发布数据时，请在展示数据的同一界面注明来源并链接到 [codex-reset.com](https://codex-reset.com/)。详见站方的[接口与署名规则](https://codex-reset.com/developers)。

Reset Watch 是独立项目，与 OpenAI 无隶属关系。OpenAI 标识仅用于识别服务来源。

## 开始使用

面向 Apple 芯片 Mac，最低系统版本设为 macOS 14。构建需要 Swift 6 工具链和包含 LightweightCodeRequirements 的 macOS SDK，无需第三方库。先检查脚本，再在项目根目录运行以下命令。

```sh
./Scripts/test.sh
./Scripts/build.sh
open ".build/Reset Watch.app"
```

构建脚本只生成本地签名的应用。长期使用时，先退出测试副本，将应用移至「应用程序」后再打开，避免同时保留多个已注册的副本。

1. 在桌面空白处右键，点「编辑小组件」，搜索 Reset Watch 或 Codex Reset，选择中号或大号。
2. 点击菜单栏的圆形箭头，可查看「全部预告」、复制带时区的完整时间表，或调整全站和个人提醒。
3. 选择「测试通知」检查横幅。系统通知和登录时启动均可单独开启。提醒需要菜单栏应用保持运行。

如需个人额度，请安装官方 ChatGPT 或 Codex 到「应用程序」并登录 Codex。找不到可信的内置 CLI 时仍可使用公开预告。要隐藏桌面上的百分比和个人重置时间，取消勾选「在小组件显示个人额度」。该开关保留菜单栏查询和个人提醒。系统刷新可能延后，共享屏幕前请检查桌面。

## 如何读时间

| 显示内容 | 含义 |
| --- | --- |
| 预计最晚重置 | 公告给出的时间上限，实际重置可能提前或延后。到点会移除这场预告。 |
| 预告时间 | 公告列出的具体时间。多场预告显示总数，大号展示最近三场。 |
| 上次全站重置 | 社区数据源记录的最近一次全站重置。个人额度以 Codex 实际返回为准。 |
| 周额度剩余 | 优先展示周额度。只使用账号实际返回的窗口，不预设 5 小时限额。 |
| 时间待定 | 已收到预告，但还没有可用的具体时刻。最长显示 48 小时，确认重置后清除。 |
| 缓存 | 数据过旧或小组件刷新失败。打开菜单栏查看同步状态。 |

- 首次同步记录当前状态。之后新增预告、预告改期、全站重置确认和个人额度到期都会按设置提醒。个人提醒默认在到期时发送，可另选提前 30 分钟。
- 同一分钟的预告合并。无法判断日期或时区时，保留公告提示并提供可用的原文链接。复杂的自然语言、撤回或跨公告改期可能无法自动识别。
- 主程序正常约每 75 秒检查全站数据，期间轮换查询公开时间线。个人额度通常每 10 分钟更新，到期或发现全站重置后会重查。故障时延后重试，睡眠期间暂停，唤醒时重新检查。
- WidgetKit 决定桌面刷新时间。主程序退出后，小组件只能尝试更新最近一场公开预告。重新启动主程序可恢复完整时间表和个人提醒。

## 维护

| 目录 | 内容 |
| --- | --- |
| [Sources/App](Sources/App) | 菜单栏、通知、桌面卡片、摘要发布 |
| [Sources/Core](Sources/Core) | 预告合并、时间解析、去重、额度读取 |
| [Sources/Shared](Sources/Shared) | 网络策略、摘要格式、时间和[配色](Sources/Shared/WatchColor.swift) |
| [Sources/Widget](Sources/Widget) | WidgetKit 时间线、SwiftUI 视图、单色适配 |
| [Tests](Tests) | 模拟 CLI、离线公开数据、时区、权限、网络与 UI 测试 |

测试不需要登录或网络，中英文各渲染 8 张预览。中文预览在 `.build/preview0.png` 至 `.build/preview7.png`，英文预览在 `.build/preview-en0.png` 至 `.build/preview-en7.png`。README 使用 `.build/preview2.png` 和 `.build/preview3.png`。更多数据流、签名和发布注意事项见[安全与隐私](SECURITY.zh-CN.md)。
