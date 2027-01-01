<div align="center">

<img src="Resources/Brand/WingType/WingType-AppIcon.svg" alt="WingType" width="88" height="88" />

# WingType

**轻量、极速的 macOS 语音输入工具**

按下快捷键开口说话，文字即刻落在当前光标处。<br />
直连云端流式模型与本机听写，专注中英混说与技术名词。

<p>
  <a href="https://wingtype.com/"><strong>从官网下载测试版</strong></a>
  &nbsp;·&nbsp;
  <a href="#快速开始">快速开始</a>
  &nbsp;·&nbsp;
  <a href="#隐私与数据流向">隐私边界</a>
  &nbsp;·&nbsp;
  <a href="#从源码构建">从源码构建</a>
</p>

<p><sub>macOS 13+ &nbsp;·&nbsp; Apple Silicon &nbsp;·&nbsp; 无需账号 &nbsp;·&nbsp; MIT License</sub></p>

<br />

<img src="docs/preview.png" alt="WingType 主界面预览：快速与 AI 润色双模式切换，实测总耗时 510 ms（其中 AI 润色 235 ms）" width="780" />

</div>

---

## 两种输出模式

WingType 默认以**快速模式**直出，也可一键切换 **AI 轻润色**。模型的任务是清理口头词、机械重复和断句，尽量保留原意。收到完整的非空回复后，WingType 直接采用润色稿，不做本地内容审核。模型可能改错数字、否定或直接回答问题。

<p align="center">
  <img src="docs/flow.svg" alt="WingType 双模式处理链路与典型响应耗时：快速模式约 0.2–0.3 秒，AI 轻润色模式约 0.5–0.7 秒" width="840" />
</p>

拿下面这句话举例，整理后仍完整保留「先不要合并」和端口号「8001」：

| 阶段 | 输出内容 | 典型响应（说完到落字） |
| --- | --- | --- |
| **口述原话** | 嗯，我们先，呃，先用 Claude Code 看一下这个 PR，先不要合并，端口是 8001。 | — |
| **快速模式**（默认） | 直接输出转写结果并应用个人词库，不调用额外文本模型。 | **~0.2–0.3 s**（约 150–300 ms） |
| **AI 轻润色**（可选） | 我们先用 Claude Code 看一下这个 PR，先不要合并，端口是 8001。 | **~0.5–0.7 s**（润色约 0.25–0.35 s） |

- **实测响应参考**：在推荐组合（千问 3.1 Streaming + Qwen Flash）下，日常短句快速模式说完到落字约 **150–300 ms**；开启 AI 轻润色后，端到端通常约 **0.5–0.7 秒**（上方界面实测总耗时 **510 ms**，其中 AI 润色仅 **235 ms**；实际耗时随句长与网络环境波动）。自动上屏最多等润色 3 秒。超时、请求失败或未收到完整正文时使用快速稿。
- **逐句可对照**：开启润色后，可在「最近听写」中点击**对比**查看快速稿与润色稿，并展开查看单次总耗时与润色耗时；重要数字、否定与专有名词仍建议自行核对。

### 核心特点

- **原生轻量、极速落字** — 纯 Swift 与 macOS 系统框架构建，常驻轻量、按键即响应；云端语音经 WebSocket 直连模型服务商、边说边传，无中间服务器转发；默认快速模式约 0.2–0.3 秒落字，开启 AI 润色采用关闭思考模式的 Flash 级模型（约 0.5–0.7 秒落字，异常自动回退）。支持中英文界面，官网版集成 Sparkle 自动更新。
- **全局快捷键，落字可控** — 按一下开始、再按一下结束（可在「听写设置」自定义按键与按压方式），仅写入当前光标处，绝不自动回车发送；随时按 `Esc` 取消。
- **个人词库与换机备份** — 内置常见开发词汇，支持 `误写 => 标准词` 纠错；支持明文 JSON 导出、跨设备合并或完整恢复。
- **直连服务商，无需账号** — 无开发者中转服务器，不强制注册；API Key 仅保存在本机 macOS 钥匙串。

---

## 下载与安装

- **系统要求**：Apple Silicon Mac（M 系列芯片），macOS 13 或更高版本。
- **安装步骤**：前往 [wingtype.com](https://wingtype.com/) 下载已签名并通过 Apple 公证的测试版 `.dmg`，打开后将 **WingType** 拖入「应用程序」文件夹启动。

> [!NOTE]
> 官网提供已签名公证的测试安装包；本仓库源码可能包含尚未进入官网安装包的新改动。从 0.7.26 或更早版本升级，请先手动安装一次新版。退出前请复制要保留的「最近听写」内容。

### 软件更新

从 0.7.28 起，首次打开官网版时可以选择「允许」或「仅手动」。允许后，WingType 会在后台检查并下载新版本，正常退出应用时安装。只关闭窗口不会安装。

随时可以点击左下角版本号检查更新。在「通用设置 → 软件更新」里，还可以切换到「仅提醒」或「仅手动」。

---

## 快速开始

### 1. 授予系统权限

打开应用后，按设置引导依次允许：

- **麦克风** — 仅在主动听写或试录时采集声音。
- **辅助功能** — 用于全局快捷键监听与自动上屏。

也可以先跳过，稍后在「权限与隐私」中补充授权。

### 2. 选择识别方式

| 使用方式 | 适用场景 | 准备条件 | 配置方式 |
| --- | --- | --- | --- |
| **阿里云百炼**<br><sub>推荐</sub> | 中英混说；一把 Key 同时配置听写与润色 | [百炼控制台（北京地域）](https://bailian.console.aliyun.com/cn-beijing/model/settings/api-key) API Key | 引导页粘贴 Key 并点「保存并使用推荐模型」，自动补齐千问 3.1 Streaming 与 Qwen Flash |
| **火山引擎 / DeepSeek** | 偏好豆包流式识别或 DeepSeek 润色 | 对应平台 API Key | 在「模型配置」中保存对应平台的 Key 并选用 |
| **系统中文听写**<br><sub>本机离线</sub> | 零配置、本机离线普通话 | 无需 API Key；需在「系统设置 → 键盘」开启听写 | 引导页点「跳过，进入应用」，选择系统中文听写并允许语音识别 |

### 3. 完成第一次听写

1. 先在「听写」页点击**试录一段**，确认收音与转写效果（试录结果不会自动上屏）。
2. 在备忘录或常用输入框中放好光标，按下「听写设置」里显示的快捷键开口说话，再按一次结束。

**关于费用与连通检查**：WingType 本身免费使用。使用本机「系统中文听写」配合快速模式不产生云端费用；云端语音识别、云端试录与 AI 润色由你选择的服务商按用量计费。切换至已配置但近期未验证的云端模型时，应用会执行一次不发送音频与热词的连通测试，并将**连接成功**与**识别成功**分开显示。

### 支持的模型

- **语音识别**：阿里云百炼（千问 3.1 · Streaming、千问 3.1 · Message、Fun-ASR Realtime）、火山引擎（豆包流式识别 2.0）、系统中文听写（本机，单次最长 55 秒）。
- **AI 轻润色**（可选，默认关闭）：阿里云百炼（Qwen Flash）、DeepSeek（DeepSeek Flash）。

---

## 隐私与数据流向

WingType 不向开发者发送录音、听写正文、API Key 或使用统计；云端模型由本机直连，按对应服务商的条款与隐私政策处理数据。在应用内「权限与隐私」可随时查看完整声明。

| 场景 | 数据去向与留存方式 |
| --- | --- |
| **云端语音识别** | 音频直接发送给所选的阿里云百炼或火山引擎。开启云端热词后会附带筛选后的标准词，误写映射保留在本机。 |
| **开启 AI 轻润色** | 经本机词库纠错后的单句文本发送给百炼或 DeepSeek。**即使语音在本机识别，开启云端润色也会发出该句文本**（试录同理）。 |
| **系统中文听写 + 快速模式** | 音频全程在本机识别；设备不支持或本机识别不可用时停止提示，不会自动改用云服务。 |
| **软件更新** | 检查更新时会连接 wingtype.com 获取版本清单，下载时从同一站点获取安装包。更新请求不包含听写内容、个人词库或模型密钥。 |
| **偏好、词库与密钥** | 偏好与个人词库存放在本机，API Key 存放在 macOS 钥匙串（首次编辑词库前可能保留一份本机快照）。 |
| **历史记录与剪贴板** | 应用不落盘保存录音文件；最近 50 条听写仅存内存，退出即清空。部分应用通过临时剪贴板接收文字，目标应用或剪贴板管理工具可能会留存副本。 |

### 词库备份与换机

在「个人词库」底部打开「备份与恢复」即可导出或导入词库：

- 备份文件为未加密的 JSON，仅包含格式版本与词条，不包含密钥、其他设置或听写历史；请勿将敏感信息写入词库。
- 在新设备导入时，默认**合并模式**会保留现有拼写与顺序、补全误写并将新词追加到末尾；同一误写指向不同标准词时会暂停合并并保持原词库不变。需要完整保留原顺序时，可选择**从备份恢复**。
- 导入或重置词库后，在下次编辑或退出应用前可通过同一菜单撤销一次。导入不改变云端热词开关状态。

---

## 已知限制与排查

- **未能自动上屏** — 录音期间切换窗口、点击或键入都可能改变目标焦点。确认未写入时，应用会在原位置显示 3 秒复制卡片，点击即可复制全文，也可回到「听写」页找回。应用发出粘贴指令后不会读取输入框正文确认结果，也不会重复粘贴。
- **密码与敏感输入框** — 快捷键听写会在录音前拦截系统可识别的受保护输入框；部分应用未声明保护标志，请勿口述密码等敏感信息。
- **系统听写提示 `LSR 201`** — 请前往「系统设置 → 键盘」打开听写，确认普通话资源就绪后返回重试。
- **模型状态灯** — 灰色表示近期无验证记录，黄色表示配置或权限待处理，绿色仅表示近期连通测试成功。

---

## 从源码构建

构建环境需要 Apple Silicon Mac、macOS 13 或更高版本，以及包含 Swift 与 macOS SDK 的开发工具（Xcode 或 Command Line Tools）。

在仓库根目录运行以下命令，即可执行离线回归测试并构建隔离测试包：

```bash
bash scripts/test-offline.sh
```

脚本会检查快捷键、词库、焦点保护、剪贴板、历史记录与润色结果处理，构建独立测试包并验证 ZIP 解包结果，随后在已登录的 macOS 图形会话中通过内存模拟请求与虚构凭据验证跨进程读写与模拟听写（含 [Tests/SpeechReplay.swift](Tests/SpeechReplay.swift) 的四模型断网、取消、权限与额度回放）。整个过程无需麦克风、真实云服务或开发者证书，成功时末行以 `PASS: offline tests` 开头。

- **仅构建测试包**：`bash scripts/build.sh test`（输出位于 `.build/wingtype-fixture/WingType.app`）
- **构建本机开发包**：`QV_OUTPUT="$(mktemp -d)" bash scripts/build.sh`（显示为 `WingType Dev`，使用独立的偏好域与钥匙串服务）
- 测试包与开发包均采用临时签名，请勿覆盖已安装的日用版。真实麦克风录音、外部应用粘贴及云端计费行为需单独验证。

<details>
<summary>维护者发布流程：Developer ID 签名、打包与 Apple 公证</summary>

### 本地签名与打包

正式构建还需要 Python 3 和 [Sparkle 2.11.2](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.2) 的 Sparkle-2.11.2.tar.xz。将原始压缩包放在 `.build/Sparkle-2.11.2.tar.xz`，或用环境变量 `WT_SPARKLE_ARCHIVE` 指定绝对路径。构建脚本会核对文件摘要。普通离线测试不需要下载该框架。

独立发行时请使用自己的应用标识、签名身份、更新源和密钥。仓库中的 `scripts/update-public-key.txt` 是官网版公钥，不能用于签发更新。

需要可用的 Developer ID Application 证书、对应私钥，以及可访问 Apple 时间戳服务的网络。通过 `QV_TEAM_ID` 指定团队；同一团队存在多张有效证书时，使用 `QV_SIGN_IDENTITY` 指定 SHA-1 指纹，并输出至全新目录：

```bash
export QV_PREVIOUS_APP="/absolute/path/to/previous/WingType.app"
export QV_OUTPUT="$PWD/dist/$(plutil -extract CFBundleVersion raw Info.plist)"
bash scripts/build.sh release
bash scripts/package.sh "$QV_OUTPUT/WingType.app" "$QV_OUTPUT/packages"
```

仅在首次建立签名基线时使用 `QV_FIRST_RELEASE=1`（同时保持 `QV_PREVIOUS_APP` 未设置）。后续发版须递增构建号，并通过升级校验确认前后版本身份一致。正式构建启用 Hardened Runtime、音频输入权限与安全时间戳，产物包含签名 DMG、ZIP 与 SHA-256 清单。

### Apple 公证与附票

需完整的 Xcode、`jq` 以及已验证的 `notarytool` 钥匙串配置（`QV_NOTARY_PROFILE`）。沿用签名阶段的 `QV_TEAM_ID` 与绝对路径 `QV_OUTPUT`：

```bash
export QV_NOTARY_PROFILE="your-keychain-profile"
image="$QV_OUTPUT/packages/WingType-$(plutil -extract CFBundleShortVersionString raw Info.plist).dmg"
receipts="$QV_OUTPUT/notary"
bash scripts/notarize.sh submit "$image" "$receipts"
bash scripts/notarize.sh finish "$image" "$receipts"
```

`submit` 上传签名 DMG 并保存回执；等待超时后重跑 `finish` 即可。脚本会校验审核结果、原始 DMG 摘要与签名，分别为 DMG 副本及 ZIP 内应用附票并复核，最终成品输出到 `packages/notarized/`。公开分发前仍需在真实下载环境下验证首次打开体验。参考 [Apple 公证文档](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow)。

### 生成更新清单

以下命令仅供持有对应签名密钥的维护者使用。沿用签名和公证步骤中的环境变量，对附票后的最终 ZIP 签名，输出到新目录。不要再次压缩 ZIP。

```bash
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
python3 scripts/make-update.py release "$QV_OUTPUT/packages/notarized/WingType-$version.zip" "$QV_OUTPUT/updates"
```

脚本会核对上一版的升级身份、构建号和公钥。清单与 ZIP 仅在本地生成。发布时先确保清单引用的 ZIP 可下载，再更新 `appcast.xml`，也可一次部署两者。

</details>

---

## 反馈与许可

- **问题反馈**：测试期暂不开放 GitHub Issues，受邀测试用户请沿用原有私下渠道联系。反馈前可在「权限与隐私」中点击**预览诊断信息**，核对后再摘录必要字段，切勿公开 API Key、音频、听写原文或个人词库。详见 [SUPPORT.md](SUPPORT.md)。
- **开源许可**：本项目源码、构建脚本、测试代码与文档采用 [MIT License](LICENSE)（`Copyright (c) 2026 Xianyue`）。
- **品牌资产**：WingType 名称、字标及品牌图标另行保留权利，使用边界见 [BRANDING.md](BRANDING.md)。
- **第三方说明**：系统框架与外部模型服务说明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
