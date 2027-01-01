# 第三方与外部服务说明

### 系统框架与本地依赖

WingType 使用 Swift 和 macOS 系统框架（AppKit、SwiftUI、AVFoundation、Speech、Security 等）。应用不含第三方字体、录音样本或离线语音模型权重。

带自动更新的构建使用 [Sparkle 2.11.2](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.2)。框架及其组件的完整许可和署名随应用放在 `Contents/Resources/Sparkle-LICENSE.txt`。普通离线测试和本地开发构建不依赖该框架。

若自行构建并引入额外第三方组件，请随分发产物保留相应的许可协议与版权声明。

### 外部模型服务

阿里云百炼、火山引擎与 DeepSeek 均由用户按需自行接入。相关账号、可用模型、计费标准、数据政策与服务条款由各服务商独立提供与管理；本项目的开源许可不包含这些服务的使用额度或商标授权。

### 品牌视觉资产

WingType 图标与菜单栏素材的权利边界见 [BRANDING.md](BRANDING.md)。
