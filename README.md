# PinShot

**轻量、原生、离线的 macOS 截图工具：截图 → 标注 → 钉在桌面 → 接着截 → 提取文字。**

[⬇️ 下载最新版](https://github.com/HRuiCcc/RuiC-PinShot/releases/latest) · [功能](#功能) · [快捷键](#快捷键) · [自行构建](#自行构建) · [工作原理](#️-工作原理)

用 Swift + AppKit 写，抓屏走 ScreenCaptureKit，取字走系统 Vision，不打包任何第三方库、不下载模型、不联网。可执行文件约 650 KB，整个 `.app` 约 1.6 MB。

> 一句话区别：多数截图工具的钉图是"贴纸"，PinShot 的钉图是**真实窗口**——所以下一次截图可以把钉住的图一起截进去。

## 功能

### 截图
- 整屏冻结后拖拽框选，选区显示像素尺寸
- 单击直接选中鼠标下的窗口，**滚轮切换同位置的窗口**
- 十字准线、方向键 / WASD 微调（Shift 一次 10 px）、八向手柄调整选区
- 拖选时按 Esc 取消，Delete 清空标注

### 标注
- 矩形、椭圆、箭头、文字、马赛克
- 五种颜色循环切换、⌘Z 撤销
- 预览与导出共用同一套渲染代码，Retina 下 1:1 精确

### 钉图
- 任意截图 / 剪贴板图片 / 剪贴板文字变成置顶窗口
- 拖动移动、滚轮缩放（15%–800%）、双击关闭
- 右键菜单：复制、保存 PNG、提取文字、缩放重置、透明度、关闭
- ⌘⇧H 一键显示 / 隐藏全部钉图

### 截图接截图
钉图窗口是普通屏幕内容，下一次抓屏会把它一起包含进来——可以一边钉着参考图，一边把它截进新图里。

### 提取文字
- 系统 Vision OCR，中英文混排，无需下载语言包
- 识别结果按视觉行重组（中文不加空格、英文补空格），可编辑后再复制
- ⌘⇧O 截图并取字，⌘⌥O 截图并直接复制文字
- 表格类内容按行保留，可粘贴到表格软件里逐行拆分

### 长截图
- 框选后滚动页面，程序按灰度缩略图做垂直位移匹配，自动把新增部分接到长图上
- 可选「自动滚动」用 CGEvent 代劳（需要辅助功能权限）
- 结果窗口可复制、保存、取字

### 录屏
- 选区录制成 H.264 MP4，含鼠标指针，30 fps
- 控制条显示时长，可暂停 / 继续，暂停时间不计入视频
- 控制条放在选区外，不会被录进画面

### 取色 / 测量
- 取色器：放大镜跟随、像素网格、HEX / RGB（按住 Shift 切换）、点击复制
- 截图界面里按 `C` 复制光标处的颜色
- 屏幕标尺：拖拽量宽高 / 距离 / 角度，Shift 吸附 0° / 45° / 90°，Enter 复制读数
- 边缘标尺 + 十字准星：不抢焦点、不进入截图

### 其它
- 菜单栏常驻，不占 Dock
- 快速保存：⌘⌥1 直接把鼠标下的窗口存成 PNG
- 保存目录、F1/F3/F4 热键开关、钉图默认不透明度可配置

## 快捷键

全局：

| 快捷键 | 功能 |
| --- | --- |
| `⌘⇧1` | 截图 |
| `⌘⇧O` | 截图并提取文字 |
| `⌘⌥O` | 截图并复制文字 |
| `⌘⇧2` | 钉住剪贴板内容 |
| `⌘⇧H` | 显示 / 隐藏所有钉图 |
| `⌘⌥1` | 快速保存鼠标下的窗口 |
| `⌘⌥C` | 取色器 |
| `⌘⌥R` | 屏幕标尺 |
| `F1` / `F3` / `F4` | 可选，设置里开启 |

截图界面内：

| 按键 | 功能 |
| --- | --- |
| `⏎` | 复制 |
| `⌘S` | 保存 |
| `⌘T` | 钉在桌面 |
| `⌘O` | 提取文字 |
| `⌘L` | 滚动长截图 |
| `⌘R` | 录制选区 |
| `⌘Z` | 撤销标注 |
| `C` | 复制光标处颜色 |
| 方向键 / `WASD` | 微调选区 |
| `Esc` | 取消 |
| 滚轮 | 切换鼠标下的窗口 |

## 安装

### 直接使用

1. 下载发布包，或自行构建（见下）
2. 把 `PinShot.app` 拖进「应用程序」
3. 第一次截图时系统会要求**屏幕录制**权限；被拒绝过的话去
   「系统设置 → 隐私与安全性 → 屏幕录制」勾选 PinShot，然后重新打开应用
4. 可选：长截图的「自动滚动」需要「辅助功能」权限

> PinShot 没有 Dock 图标，运行后在菜单栏右侧找一个取景框图标。

### 自行构建

要求 macOS 14+ 和 Command Line Tools（`swiftc`），不需要 Xcode 工程：

```bash
./build.sh
open "build/PinShot.app"
```

构建脚本会编译、组装 `.app`、生成 PNG 图标并用本机证书签名（没有证书时退回 ad-hoc 签名）。

## 权限

| 权限 | 用途 | 是否必需 |
| --- | --- | --- |
| 屏幕录制 | 截图、取色、长截图、录屏 | 必需 |
| 辅助功能 | 长截图的「自动滚动」 | 可选 |

PinShot 不发起任何网络请求，不上传截图，不写日志。

## ⚙️ 工作原理

```mermaid
flowchart LR
    HK["全局热键 / 菜单栏"] --> CAP["ScreenCaptureKit<br/>冻结整屏画面"]
    CAP --> MASK["每块屏幕一个遮罩窗口<br/>冻结图 + 十字线 + 选区"]
    MASK --> SEL["框选 / 单击选窗口 / 滚轮切换"]
    SEL --> ANN["标注层<br/>矩形 · 椭圆 · 箭头 · 文字 · 马赛克"]
    ANN --> COMPOSE["合成 CGImage<br/>按 backingScale 精确裁剪"]
    COMPOSE --> ACT{"下一步"}
    ACT -->|"⏎ / ⌘S"| CLIP["复制 / 保存 PNG"]
    ACT -->|"⌘T"| PIN["PinWindow<br/>无边框 · 置顶 · 可拖动缩放"]
    ACT -->|"⌘O"| OCR["Vision 文本识别<br/>中英文 · 本机运行"]
    PIN -. "下一次截图被一起捕获" .-> CAP
    ACT -->|"⌘L"| SCROLL["滚动截图<br/>定时抓帧 + 位移匹配 + 拼接"]
    ACT -->|"⌘R"| REC["录屏<br/>SCStream → AVAssetWriter → MP4"]
    OCR --> PANEL["文字面板<br/>可编辑 · 可复制"]
```

核心链路要点：

1. **冻结画面只抓一次**：遮罩上的所有交互都基于同一张 `CGImage`，所以"看到的"和"截到的"像素完全一致；多屏时每块屏各抓一张、各铺一个遮罩。
2. **钉图是真实窗口**：`PinWindow` 是 `.floating` 层的 `NSWindow`，不是贴图层。下一次 `SCScreenshotManager` 抓屏会把它当作屏幕内容一起捕获，「截图接截图」就是这么来的。
3. **预览与导出同源**：实时预览和最终导出共用 `AnnotationRenderer`，导出时按 `image.width / bounds.width` 换算坐标，Retina 屏不会糊、不偏移。
4. **取字零依赖**：`VNRecognizeTextRequest` 的语言数据随 macOS 提供，识别在本机完成；结果按 bounding box 的纵向重叠合并成行。
5. **长截图做位移匹配**：把相邻帧缩成灰度缩略图，用 SAD 找当前帧顶部在上一帧中的最佳纵向偏移，只追加新露出的底部像素，避免整图重复。

## 项目结构

```
RuiC-PinShot/
├── Sources/
│   ├── main.swift                 入口
│   ├── AppDelegate.swift          菜单栏、全局热键、动作分发
│   ├── CaptureSession.swift       一次截图会话：抓屏 → 遮罩 → 完成动作
│   ├── CaptureOverlayView.swift   选区、十字线、窗口拾取、标注交互
│   ├── CaptureToolbar.swift       选区浮动工具条
│   ├── ScreenCapturer.swift       ScreenCaptureKit 封装
│   ├── PinWindow.swift            钉图窗口与钉图管理
│   ├── OCRService.swift           Vision 识别 + 行重组
│   ├── OCRPanel.swift             取字结果面板
│   ├── ColorPicker.swift          取色器与放大镜
│   ├── Ruler.swift                屏幕标尺 / 边缘标尺 / 十字准星
│   ├── ScrollCapture.swift        长截图：抓帧、匹配、拼接、结果窗口
│   ├── ScreenRecorder.swift       录屏：SCStream + AVAssetWriter
│   ├── SettingsWindow.swift       设置
│   ├── HotKeys.swift              Carbon 全局热键
│   ├── WindowFinder.swift         鼠标下的窗口
│   ├── Annotation.swift           标注模型与渲染
│   ├── Utils.swift                取色、PNG、剪贴板、Toast
│   └── SelfTest.swift             无界面自检
├── Resources/
│   ├── Info.plist
│   └── AppIcon.icns
├── tools/make_icon.swift          生成图标
├── build.sh                       一键构建
└── README.md
```

## 与 sniplite 的对照

| | sniplite（Windows） | PinShot（macOS） |
| --- | --- | --- |
| 抓屏 | DXGI Desktop Duplication + 汇编 | ScreenCaptureKit |
| 取字 | PaddleOCR PP-OCRv6（12 MB ONNX） | Vision（系统内置） |
| 钉图 | Win32 置顶窗口 | `NSWindow` `.floating` |
| 长截图 | 自动滚动 + 拼接 | 位移匹配拼接，可选自动滚动 |
| 录屏 | Media Foundation | SCStream + AVAssetWriter |
| 体积 | 约 0.4 MB | 可执行文件约 650 KB / `.app` 1.6 MB |
| 平台 | Windows 10 / 11 | macOS 14+ |

PinShot 不是移植，是按同样的产品思路用 macOS 原生框架重写的版本。

## 已知限制

- 选区限制在单块屏幕内，暂不支持跨屏框选
- 长截图依赖画面纹理；大面积纯色或重复内容可能匹配失败（会提示"未识别到滚动"）
- 录屏一次只录一块显示器，不含系统声音
- 界面目前只有中文
- 全局热键固定，只有 F1/F3/F4 可在设置里开关

## License

MIT

## 赞赏支持

<p align="center">
  <img src="assets/wechat-donate.png" width="300" alt="微信赞赏码" />
</p>

如果 PinShot 帮到了你，欢迎微信扫码赞赏支持。
