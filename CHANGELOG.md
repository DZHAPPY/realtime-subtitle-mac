# Changelog

## v0.1.0

首个公开版本。

### 核心功能

- 原生 macOS 应用（Swift + SwiftUI + AppKit），要求 macOS 26+ / Apple Silicon
- ScreenCaptureKit 捕获系统音频，AVAudioEngine 捕获麦克风
- macOS SpeechAnalyzer / SpeechTranscriber 本机流式语音识别
- Hy-MT3-1.8B-StreamRevise 本机流式翻译（llama.cpp Metal，Q4_K_M）
- 可选 Hy-MT3-7B final 精翻：1.8B 先出草稿，7B 整句重译并替换
- Google 免费接口 / OpenAI 兼容 API 可选
- 悬浮字幕：置顶、顶部拖动条、内容高度自适应、圆角、鼠标穿透
- 菜单栏、全局快捷键、权限提示、模型下载进度与状态
- 本地模型完全离线；API Key 存 macOS 钥匙串

### 已修复/优化

- 修复悬浮字幕无法拖动的问题
- 修复调整字号/宽度时字幕框抽搐移动
- 修复长译文时圆角背景被裁成矩形
- 修复 7B 输出末尾特殊 token 残留
- 1.8B 优先加载，减少第一句字幕等待
- 7B 完成后在字幕行显示 `7B` 标记

### 已知限制

- 没有窗口/应用级音频采集；系统音频是整机混音
- 系统音频和麦克风二选一，不能混合
- 没有自动语种检测、说话人分离、双向翻译
- 没有 VRChat OSC / SteamVR / OBS / 转录导出
- 7B 是官方 base 模型，不是 7B StreamRevise；只做 final 精翻
- 7B 需要额外 5.2 GB 下载和约 5–6 GB 内存，16 GB 机器同时开两个模型较紧
- ad-hoc 签名、未公证；首次打开可能需要右键 →「打开」
- 仅提供 Apple Silicon 构建
