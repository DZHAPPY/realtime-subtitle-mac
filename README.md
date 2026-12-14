# Realtime Subtitle Mac

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![macOS 26+](https://img.shields.io/badge/macOS-26%2B-blue.svg)](https://github.com/DZHAPPY/realtime-subtitle-mac)
[![GitHub](https://img.shields.io/badge/GitHub-DZHAPPY%2Frealtime--subtitle--mac-181717?logo=github)](https://github.com/DZHAPPY/realtime-subtitle-mac)

macOS 原生的实时字幕 + 翻译工具：捕获整台 Mac 正在播放的声音，用**本机语音模型**流式识别，用**本机 Hy-MT3**边听边译，并把双语字幕放在一个可拖动的悬浮窗里。

默认完全离线：语音识别走 macOS 自带的 `SpeechAnalyzer`，翻译走应用内置的 llama.cpp + Hy-MT3-1.8B-StreamRevise。只有你主动切换到 Google / OpenAI 兼容接口时，文本才会离开本机。

灵感来自 [febilly/realtime-subtitle](https://github.com/febilly/realtime-subtitle)，但这是一次独立的 macOS 原生实现，没有复制上游代码。

![主窗口](docs/screenshot-main.png)

![悬浮字幕](docs/screenshot-overlay.png)

## 下载

- 最新源码：<https://github.com/DZHAPPY/realtime-subtitle-mac>
- 预编译应用：[Releases](https://github.com/DZHAPPY/realtime-subtitle-mac/releases)
- 当前版本：`v0.1.0`

Release 里的 `RealtimeSubtitleMac-0.1.0.zip` 解压后可直接双击运行。模型权重不在安装包内，首次使用时按需下载。

## 它解决什么问题

普通字幕工具通常要等一句话说完、识别出完整句子，再送去翻译。这个应用把链路拆成：

1. **系统音频**持续流入；
2. **本机语音模型**持续输出 volatile（临时）结果；
3. 临时结果每 200–300 ms 更新当前字幕行；
4. **本机 Hy-MT3**拿到当前行 + 上一版译文，边增长边修订；
5. 语音模型给出 final 时，当前行定稿，下一行开始。

所以说话人还没说完，字幕和译文就已经出现了；语音模型改口时，字幕会原地修正，而不是整句消失再重来。

## 功能

- **音源**
  - 系统音频（ScreenCaptureKit，捕获整台 Mac 的输出）
  - 麦克风（AVAudioEngine）
- **本机语音识别**
  - macOS 26+ 的 `SpeechAnalyzer` / `SpeechTranscriber`
  - 完全在本机运行，首次选择语言时自动下载对应模型
  - 支持系统提供的 45 种语言/地区（界面优先列出英、日、中、韩等）
  - 输出 volatile partial 与 final，直接驱动字幕行
- **本机翻译（默认）**
  - Hy-MT3-1.8B-StreamRevise（Q4_K_M GGUF，约 1.1 GB）
  - 应用内置 llama.cpp Metal 运行时，不需要 Python / CUDA / Vulkan
  - 使用与上游一致的 StreamRevise prompt：进行中输出半句、不猜后文；本句结束补全；保留仍然正确的前任译文前缀
  - 首次使用下载模型；之后完全离线，单次部分翻译在本机约 0.3 秒量级（M4）
  - 模型放在 `~/Library/Application Support/RealtimeSubtitleMac/models/`
- **可选 7B final 精翻**
  - 1.8B 先出实时草稿；整句结束后用 Hy-MT3-7B（Q4_K_M，约 5.2 GB）重新精翻并替换
  - 只对 final 行执行，不影响 partial 的低延迟
  - 默认关闭；在「翻译 → 本地模型 → 7B final 润色」中打开
  - 与 1.8B 同时运行约需 8 GB 模型内存；16 GB Mac 建议关闭其他大型应用
- **可选云端翻译**
  - **Google 免费接口**：无需 API Key；非官方接口，可能限流或被网络拦截
  - **OpenAI 兼容 API**：DeepSeek、OpenRouter、Cerebras、本地 llama.cpp 等；支持上一版译文和上下文
  - 翻译失败时如果已保存 API Key，会自动回退到 OpenAI 兼容接口
  - API Key 保存在 macOS 钥匙串
- **悬浮字幕**
  - 始终置顶、可拖动、位置自动保存
  - 顶部中间有拖动条，按住即可移动；鼠标穿透开启后从菜单栏「关闭鼠标穿透（恢复拖动）」恢复
  - 窗口高度按实际译文内容自适应，圆角背景不会被裁成矩形
  - 字号、背景不透明度、显示行数、宽度可调
  - 鼠标穿透模式（适合全屏观看）
  - 日文/中文/韩文标点与 CJK 空格自动整理
- **主窗口 / 菜单栏**
  - 开始/停止、音源、识别语言、目标语言、翻译服务
  - 本地模型下载进度、准备/停止/打开模型目录
  - 权限状态与一键打开系统设置
  - 菜单栏常驻；`⌘⇧L` 开始/停止
- **工程细节**
  - 设置持久化（UserDefaults）
  - 翻译请求防抖、过期结果丢弃、同一行独立修订
  - 权限缺失时显示顶部提示条，而不是静默失败

## 系统要求

| 项目 | 要求 |
|---|---|
| 系统 | macOS 26.0 或更高（`SpeechAnalyzer` 和本地运行时需要 26+） |
| 芯片 | Apple Silicon（arm64；本项目在 M4 上构建/验证） |
| 内存 | 16 GB 推荐；1.8B 约 1.3 GB，可选 7B 约 5–6 GB，语音模型另占内存 |
| 磁盘 | 应用约 34 MB（zip 约 13 MB）；1.8B 模型约 1.1 GB；可选 7B 模型约 5.2 GB |
| 权限 | 系统音频需要「屏幕录制」；麦克风需要「麦克风」 |
| 网络 | 首次下载语音模型和 Hy-MT3 模型；之后本地模式可离线 |

已在 **Mac mini M4 / 16 GB / macOS 27.3** 上完成真实系统音频的英、日字幕识别，以及本机 Hy-MT3 中译验证。

## 构建与运行

```bash
git clone https://github.com/DZHAPPY/realtime-subtitle-mac.git
cd realtime-subtitle-mac
./build.sh
open "dist/Realtime Subtitle Mac.app"
```

`build.sh` 会：

1. 用 `swiftc` 编译所有 Swift 源文件；
2. 生成 `.app` 目录和 `Info.plist`；
3. 复制图标和 `Resources/llama` 运行时；
4. 对嵌套的 llama.cpp 动态库和 `llama-server` 做 ad-hoc 签名，再签整包。

安装到用户目录（不需要管理员权限）：

```bash
./install.sh
```

打包：

```bash
# 先构建，再生成 zip（环境允许时也会生成 dmg）
./package.sh

# 已经构建过，只打包，不重新签名
./package.sh --no-build
```

## 第一次启动

1. 点击右上角 **开始**。
2. 如果顶部出现「需要屏幕录制权限」，点击 **打开系统设置**，在「隐私与安全性 → 屏幕录制」中允许 **Realtime Subtitle Mac**。
3. **退出应用并重新打开**（macOS 的屏幕录制权限通常要重启进程才生效）。
4. 选择识别语言。第一次使用某种语言时，会下载对应的本机语音模型；状态栏会显示进度。
5. 翻译服务默认是 **本地模型**。第一次点击开始时会在后台下载 Hy-MT3 1.8B（约 1.1 GB）；音频可以先开始识别，等「本地翻译已就绪」后译文出现。
6. 想要更高质量的整句译文，打开 **7B final 润色**。首次会下载约 5.2 GB 的 7B 模型；它只处理 final 行，所以实时部分仍然由 1.8B 负责。
7. 播放任意视频/会议/游戏声音，悬浮字幕会自动出现。

> 如果应用被 Gatekeeper 拦住：在 Finder 中右键应用 →「打开」。应用是 ad-hoc 签名，没有做 Apple 公证。
>
> 重新运行 `build.sh` 会改变 ad-hoc 签名，macOS 可能要求重新授予屏幕录制权限。

## 本地翻译模型

本地模式使用：

- 运行时：应用内置的 `llama.cpp` macOS arm64 Metal 构建（`Resources/llama`，约 31 MB）
- 模型：[Hy-MT3-1.8B-StreamRevise-GGUF](https://huggingface.co/febilly/Hy-MT3-1.8B-StreamRevise-GGUF) 的 `Q4_K_M`（1,133,080,672 字节）
- 下载源：Hugging Face 官方，失败时自动尝试 `hf-mirror.com`
- 存放位置：`~/Library/Application Support/RealtimeSubtitleMac/models/`
- 日志：同目录下的 `llama-server.log`

主窗口「翻译」区域会显示：

- **本地翻译尚未准备**：点「准备模型」开始下载/加载
- **正在下载 / 正在加载**：显示进度，可取消
- **本地翻译已就绪**：可以开始字幕；点「停止服务」释放 llama-server
- **失败**：显示具体原因，可「重新准备」

本地翻译的 prompt 与上游 StreamRevise 模板一致：

- partial 状态：`进行中`，要求只输出半句、不猜后文；
- final 状态：`本句结束`，补全收尾；
- 传入上一版译文和最近 5 句源文上下文；
- `temperature=0`、`top_k=1`、`cache_prompt=true`，避免采样导致字幕抖动。

如果模型文件损坏，可以删除 `~/Library/Application Support/RealtimeSubtitleMac/models/Hy-MT3-1.8B-StreamRevise-Q4_K_M.gguf`，再点「重新准备」。

### 可选：7B final 精翻

在「翻译 → 本地模型」里打开 **7B final 润色**：

- 模型：[tencent/Hy-MT3-7B-GGUF](https://huggingface.co/tencent/Hy-MT3-7B-GGUF) 的 `Q4_K_M`
- 文件：`Hy-MT3-7B-Q4_K_M.gguf`
- 大小：5,145,531,232 字节（约 5.2 GB）
- SHA256：`e08a5098918c6615e1a84fbe714637237bfdc832e17761bdde4bb65878eb17c9`
- License：Apache-2.0
- 存放位置：`~/Library/Application Support/RealtimeSubtitleMac/models/`
- 日志：`llama-server-7b.log`

行为：

1. 1.8B 继续负责 partial 和 final 草稿，保证字幕立即出现；
2. final 行出现后，如果 7B 已就绪，用 7B 重新精翻一次；
3. 成功后在字幕行右侧显示一个小的 **7B** 标记；
4. 7B 失败或还在加载时，保留 1.8B 草稿，不会让字幕消失。

注意：

- 7B 是官方 **base** 模型，不是 StreamRevise 微调；它只做 final 整句精翻，不参与半句修订。
- 两个模型同时加载约占 8 GB 内存；16 GB 机器建议关闭浏览器/IDE。
- 第一次下载 5.2 GB，之后离线可用。
- 载入 7B 约需 9–13 秒；已经在后台预加载，之后的 final 精翻约 1–2 秒/句。

## 可选：Google / OpenAI 兼容翻译

在「翻译 → 翻译服务」中切换：

| 服务 | 是否需要 Key | 说明 |
|---|---|---|
| 本地模型 | 否 | 默认；完全离线，1.1 GB 模型 |
| Google | 否 | 公共接口，可能 429 或被网络拦截 |
| OpenAI 兼容 | 是 | 质量/上下文更好；支持 DeepSeek 等服务 |

OpenAI 兼容接口示例：

| 服务 | 接口地址 | 模型示例 |
|---|---|---|
| DeepSeek | `https://api.deepseek.com/v1` | `deepseek-chat` |
| OpenRouter | `https://openrouter.ai/api/v1` | `openai/gpt-4o-mini` |
| 本地 llama.cpp | `http://127.0.0.1:8080/v1` | 你启动的模型名 |

保存 Key 后可以点「测试翻译」。Key 只写入 macOS 钥匙串，不写配置文件。

## 工作原理

```
ScreenCaptureKit（系统音频） / AVAudioEngine（麦克风）
        │ 16 kHz mono PCM
        ▼
SpeechAnalyzer + SpeechTranscriber（本机，模型按语言下载）
        │ volatile partial / final
        ▼
AppState：字幕行（稳定 ID、sourceRevision、翻译防抖、过期结果丢弃）
        │
        ├─ 本地 llama-server + Hy-MT3-1.8B-StreamRevise（默认，离线）
        ├─ [可选] 7B final 精翻（llama-server，整句后替换草稿）
        ├─ Google 免费翻译（可选）
        └─ OpenAI 兼容 API（可选）
        │
        ▼
SwiftUI 悬浮窗（NSPanel，置顶/可拖动/鼠标穿透）
```

### 字幕行为

- **partial**：更新当前行；本地/云端翻译请求延迟 260 ms 合并，避免每个字都发一次。
- **final**：当前行定稿并立即重新翻译一次；下一段 partial 创建新行。
- **过期保护**：翻译返回时检查 `sourceRevision` 和源文本；行已经变化就丢弃旧结果。
- **同语言**：源语言与目标语言相同则跳过翻译，直接显示原文。
- **中日韩文本整理**：去掉 CJK 字符之间、标点之前的异常空格。
- **本地服务生命周期**：启动字幕时按需启动；切换 provider 不会静默杀掉模型；退出应用会终止 `llama-server`。

## 与上游项目的差异

| 维度 | Realtime Subtitle（上游） | 本项目 |
|---|---|---|
| 平台 | Windows/Linux | macOS 26+，Apple Silicon |
| 形态 | Python + pywebview + Qt | Swift + SwiftUI |
| ASR | Qwen3-ASR / Soniox / Gemini | 本机 SpeechAnalyzer |
| 翻译 | Hy-MT3 StreamRevise / Soniox / Gemini / LLM | 本机 Hy-MT3 1.8B / 可选 7B final 精翻 / Google / OpenAI 兼容 |
| 本地 MT | 有（1.8B / 7B） | 有（1.8B StreamRevise + 可选 7B base 精翻） |
| 音源 | 桌面、窗口、麦克风、Twitch | 系统音频、麦克风 |
| 输出 | 主窗、桌面悬浮、SteamVR、OBS、VRChat OSC | 主窗、桌面悬浮 |
| 说话人分离 | Soniox | 暂无 |
| 双向翻译 | 有 | 暂无（手动选择源/目标） |
| 许可证 | AGPL-3.0 | MIT（本实现） |

上游的 VRChat / SteamVR / OBS / 说话人分离 / 双向翻译没有搬过来；7B 以「可选 final 精翻」的形式加入。这一版先把「系统音频 → 本机识别 → 本机翻译 → 悬浮字幕」的完整离线闭环跑通。

## 隐私

- **语音识别在本机完成**。音频不会上传到 Apple 或第三方 ASR 服务。
- **本地翻译默认不出本机**：文本只发给 `127.0.0.1` 上的 llama-server。
- 如果你主动切换：
  - Google 免费接口：文本发到 Google；
  - OpenAI 兼容接口：文本发到你填写的端点；
  - 本地 OpenAI 端点：不出本机。
- 没有账号、没有遥测、没有分析 SDK。
- API Key 存在 macOS 钥匙串；设置存在 UserDefaults。
- 屏幕录制权限只用于捕获系统音频，不保存屏幕画面。

## 已知限制

- **需要 macOS 26+**；`SpeechAnalyzer` 在更老的系统上不存在。
- **只支持 Apple Silicon**；构建目标为 arm64。
- **系统音频是整机混音**，不能只捕获某个应用/浏览器标签页；窗口级采集尚未实现。
- **不能同时采集系统音频和麦克风**；当前是二选一。
- 本机没有音频输入设备；麦克风功能需要外接麦克风。
- **没有自动语种检测**，需要手动选择识别语言。
- **1.8B 主要训练覆盖中、英、日**；其他目标语言是基座模型的 zero-shot，质量不如中英日。
- **7B 是官方 base 模型，不是 StreamRevise**；只做 final 整句精翻，不参与半句修订。7B 需要额外 5.2 GB 下载和约 5–6 GB 内存，16 GB 机器同时开两个模型会比较紧。
- **Google 免费接口**是非官方端点，可能 429、被网络拦截或质量不稳定。
- **ad-hoc 签名、未公证**；首次打开可能被 Gatekeeper 拦截。DMG 是否生成取决于本机是否允许 `hdiutil`；zip 始终可用。
- **没有 VRChat / SteamVR / OBS / 转录导出 / 说话人分离 / 双向翻译**。
- 首次下载语音模型和 1.1 GB 翻译模型需要网络，时间取决于语言和网速。

## 排错

**没有字幕**
- 确认「屏幕录制」已授权，并且授权后重启过应用；
- 确认音源选择的是「系统音频」，系统音量不是静音；
- 确认识别语言和实际语音一致；
- 看主窗口顶部是否有错误提示。

**本地翻译一直显示「…」**
- 看「翻译」区域的状态：是否还在下载/加载模型；
- 如果显示失败，点「重新准备」；仍失败时查看 `~/Library/Application Support/RealtimeSubtitleMac/models/llama-server.log`；
- 确认应用包内有 `Contents/Resources/llama/llama-server`；
- 模型文件损坏时，删除 1.1 GB 的 GGUF 后重新下载。

**翻译一直失败 / HTTP 429**
- Google 免费接口被限流；切到本地模型或 OpenAI 兼容 API；
- 中国大陆网络通常无法直连 Google，请用本地模型或 DeepSeek 等兼容端点。

**语音模型下载失败**
- 检查网络；`SpeechAnalyzer` 的模型由系统管理，下载失败后重新点开始即可重试。

**悬浮窗在全屏应用上不显示**
- 确认没有开启「鼠标穿透」以外的异常设置；
- 某些应用使用独占全屏；可尝试窗口化全屏；
- 悬浮窗层级为 `.floating` + `.fullScreenAuxiliary`，大多数视频/会议应用可用。

**应用被拦截**
- Finder 右键 →「打开」；
- 或 `xattr -dr com.apple.quarantine "/Applications/Realtime Subtitle Mac.app"`。

## 开发

### 目录

```
realtime-subtitle-mac/
├── Sources/
│   ├── Models.swift                 设置、字幕行、语言
│   ├── AppState.swift               状态机、行管理、翻译调度
│   ├── RealtimeSubtitleMacApp.swift  App/MenuBar 入口
│   ├── Audio/
│   │   ├── SystemAudioCapture.swift ScreenCaptureKit 系统音频
│   │   ├── MicrophoneCapture.swift  AVAudioEngine 麦克风
│   │   ├── AudioCaptureManager.swift
│   │   └── PCMConverter.swift       任意格式 → 16k mono Float32
│   ├── Speech/
│   │   ├── SpeechAnalyzerEngine.swift 本机流式识别 + 模型下载
│   │   ├── AudioFormatConverter.swift
│   │   ├── LanguageCatalog.swift
│   │   ├── TextNormalizer.swift
│   │   └── SentenceSplitter.swift   备用断句工具
│   ├── Translation/
│   │   ├── LocalTranslationService.swift  1.8B llama-server + StreamRevise
│   │   ├── FinalPolishService.swift       可选 7B final 精翻
│   │   ├── GoogleTranslateService.swift
│   │   ├── OpenAICompatService.swift
│   │   └── TranslationManager.swift
│   ├── UI/
│   │   ├── ContentView.swift
│   │   ├── OverlayView.swift
│   │   ├── OverlayWindowController.swift
│   │   ├── WindowDragHandle.swift
│   │   └── MenuBarView.swift
│   └── Utilities/
│       ├── Permissions.swift
│       ├── KeychainStore.swift
│       ├── SettingsStore.swift
│       └── DebugSnapshot.swift
├── Resources/
│   ├── llama/                       llama.cpp macOS 运行时 + 许可证
│   ├── Info.plist
│   ├── AppIcon.icns
│   └── AppIcon-1024.png
├── CHANGELOG.md
├── build.sh
├── install.sh
├── package.sh
└── README.md
```

### 调试模式

构建后可以直接带参数运行：

```bash
APP="dist/Realtime Subtitle Mac.app/Contents/MacOS/RealtimeSubtitleMac"

# 不申请权限，直接显示示例字幕 + 悬浮窗
"$APP" --demo

# 把模拟的 partial/final 文本喂进完整状态机（会真的调用翻译）
"$APP" --simulate

# 启动后自动开始
"$APP" --autostart

# 指定语言/服务（local | google | openai）
"$APP" --autostart --source-lang ja-JP --target-lang zh-CN --provider local

# 3 秒后把窗口截图到 /tmp/realtime-subtitle-window-*.png 并退出
"$APP" --snapshot-window
"$APP" --snapshot-after 15
```

`--snapshot-*` 用窗口自身的 `cacheDisplay`，不需要屏幕录制权限，适合做 UI 回归。

### 测试记录

本机实际验证过：

- `say -v Samantha` 播放英文，系统音频被捕获；识别出完整句子，**本机 Hy-MT3 译为中文**，悬浮窗显示双语。
- `say -v Kyoko` 播放日文，选择 `ja-JP`，识别并译为中文，悬浮窗显示双语。
- 本机 Hy-MT3 1.8B 的部分/最终两段式翻译：`Hello, this is a live subtitle` → `你好，这是字幕直播`，补全后 → `你好，这是字幕直播测试。`
- 7B final 精翻：`Last one, take your time.` → `最后一个，慢慢来。`；`Hello, this is a live subtitle test.` → `你好，这是一次实时字幕测试。`。7B 载入约 9.5 秒，单句精翻约 1–1.6 秒。
- 应用内 7B 链路：1.8B 先出草稿，7B 就绪后替换最后一行，悬浮字幕显示 `7B` 标记。
- 中文/日文/英文的 `SpeechAnalyzer` 模型均能下载/加载并输出 partial/final。
- 首次启动时通过 LaunchServices 真实下载了 1.1 GB 模型到 Application Support，`llama-server` 健康检查通过。
- OpenAI 兼容服务用本地 mock `/v1/chat/completions` 验证过请求体、鉴权和解析。
- 本机 Mac mini 没有音频输入设备，因此「麦克风」路径只做了编译/权限/启动逻辑检查，未做真实麦克风采集；接上 USB/蓝牙麦克风后可直接选择「麦克风」测试。
- 截图见 `docs/`。

没有自动化 UI 测试和 XCTest；当前用 `--simulate` / `--snapshot-*` 做手工回归。

## Roadmap

1. **窗口/应用级采集**：用 `SCContentFilter` 只捕获目标窗口，而不是整机混音。
2. **VRChat OSC / OBS / 转录导出**：对齐上游的周边能力。
3. **7B StreamRevise**：如果作者公开 7B StreamRevise，可让 7B 也参与 partial 修订。
4. **双向翻译与自动语种检测**。
5. **正式签名与公证**，提供 universal 构建。

## 许可证与致谢

本实现以 MIT 许可证发布，见 [LICENSE](LICENSE)。

灵感来自 [febilly/realtime-subtitle](https://github.com/febilly/realtime-subtitle)（AGPL-3.0）。本项目没有复制其代码；流式修订、稳定句界、过期结果丢弃、StreamRevise prompt 等设计受其公开文档和模型卡启发。

第三方组件：

- **llama.cpp**：MIT，运行时位于 `Resources/llama`，许可证见 `Resources/llama/LICENSE`
- **Hy-MT3-1.8B-StreamRevise**：Apache-2.0，模型卡见 [Hugging Face](https://huggingface.co/febilly/Hy-MT3-1.8B-StreamRevise-GGUF)，许可证见 `Resources/llama/Hy-MT3-LICENSE`
- **Hy-MT3-7B**：Apache-2.0，模型卡见 [Hugging Face](https://huggingface.co/tencent/Hy-MT3-7B-GGUF)，许可证见 `Resources/llama/Hy-MT3-7B-LICENSE`，仅在用户开启 7B final 精翻时下载
- **Speech / SpeechAnalyzer**：Apple 系统框架
- **ScreenCaptureKit**：Apple 系统框架
- **AVFoundation / AVAudioEngine**：Apple 系统框架
- **SwiftUI / AppKit**：Apple 系统框架

图标由本项目生成。
