# 图册译读 · Album Reader

[English](README.md) · [相机实测与复现方法](docs/field-notes.md#中文记录) · [可打印的测试页](docs/print-test.pdf)

**能不能低头看纸质图册，抬头就读到这一页的中文？** 我们想试试只用 MacBook，读者的手只负责翻书。应用会等待书页停稳，在本机识别文字。经读者同意后，可通过 Codex 将识别出的文字译成简体中文。

![相机关闭时的准备页，默认选择本机预览](docs/setup.png)

**0.1.1 是实验版本。** 用 MacBook Pro 内置桌上视角读一本日文美术图册时，大标题能看清，密集小字却丢失了很多笔画。应用会在识别结果太零碎时暂停翻译。即使通过筛选，仍可能读错，请先核对原文。

## 在 Mac 上试用

需要 macOS 14 或更高版本，以及带 Swift 5.10 或更高版本的 Xcode。没有第三方 Swift 包依赖。编译后可以离线看示例，无需相机或账号。

```sh
git clone https://github.com/MerrierStudio/album-reader.git
cd album-reader
swift test
./build.sh
open "dist/0.1.1/图册译读.app"
```

构建脚本会把相机用途说明、图标和翻译资源装入应用，并在本机临时签名。请打开生成的应用包测试相机。默认测试跳过联网试译。

1. 点右下角 **先看离线示例**，切换图注、长文和纯画页，看看左右两页如何对应。
2. 选择 **本机预览**，点 **打开相机**。有配对的内置桌上视角时会优先选择它。用白框圈住书页，让虚线对准书脊。只读一页可选择 **单页**。
3. 点 **检查小字**，拖动绿框看最小的笔画。放大只方便检查已有细节。再点 **检查文字识别**，对照纸书核实人名、年代、作品编号和尺寸。
4. 原文能读准时，返回准备页，选 **Codex 翻译** → **开始阅读** → **本次允许文字翻译**。翻页后等纸张停稳。移入鼠标可调字号、暂停长文换屏。**停止联网** 会返回本机取景，**结束阅读** 会关闭相机。

![离线示例，左右分栏保留了原作品编号和尺寸](docs/reading.png)

*图中均为应用自身的界面，使用自拟示例，渲染时关闭了相机发现。*

## 实验发现

一张桌上视角截图里，应用增强后从白框内检出的 12 个候选行中筛出了 1 行。单独检查右上方正文时，15 个候选行中筛出了 4 行。这两个区域有重叠，不能相加。初筛结果也不能当作文字准确率。

在 0.1.0 版的一次独立测试中，三条自拟文字的联网试译包含额度检查，耗时约 20 秒。翻回读过的页面时，命中本次会话缓存可以省去重新翻译的等待。实拍与合成测试的区别、如何复测，见[实验记录](docs/field-notes.md#中文记录)。

## 联网、额度和隐私

- 本机预览使用 Apple Vision，无需登录。应用不建立照片库或阅读历史。
- 联网翻译依赖本机 `/Applications/ChatGPT.app` 内特定路径和签名的 Codex CLI，以及已有的 ChatGPT 登录和可用额度。[接入代码](Sources/AlbumReader/Codex.swift)依赖具体的命令行选项和返回格式，其他安装方式或版本可能不兼容。项目不附带客户端或模型。
- 仅在本次阅读获得授权后，应用才会检查额度并通过 [Codex](https://learn.chatgpt.com/docs/non-interactive-mode) 将识别文字、临时编号、文字类型、语言提示和翻译要求提交给 OpenAI。应用不附加图片或视频。请只框选有权分享的内容。
- 每次阅读最多 30 批，含内容校验重试。已知用量窗口达到 95% 或额度信息不明确时暂停。检查结果有时效性，费用以实际账号设置为准。启用前请核对[套餐用量](https://learn.chatgpt.com/docs/pricing)。
- 结束后清除应用内的本次阅读缓存。已经发出的请求仍可能消耗额度。命令行客户端和服务端有各自的数据处理规则。

## 从源码看它如何工作

| 读者遇到的情况 | 相关实现 |
|---|---|
| 第一次放书、压住书角、翻页 | [采集](Sources/AlbumReader/Capture.swift)和[停稳判断](Sources/AlbumReader/ReadingCore.swift) |
| 标题可读，正文模糊 | [清晰度筛选和增强](Sources/AlbumReader/TextCheck.swift) |
| 从 A 翻到 B，又翻回 A | [阅读流程](Sources/AlbumReader/Reader.swift)和[迟到响应测试](Tests/AlbumReaderTests/FlowTests.swift) |
| 译文改错了编号或尺寸 | [返回格式](Resources/Translation.json)和[字段校验](Sources/AlbumReader/ReadingCore.swift) |

欢迎按[参与说明](CONTRIBUTING.md)提交可复现的小字、混排和图注识别结果。

## 致谢

感谢 [7hdmm9pp2w-code](https://github.com/7hdmm9pp2w-code) 开源的 [Desk View Book Scanner v0.1.2](https://github.com/7hdmm9pp2w-code/desk-view-book-scanner/tree/v0.1.2)。它的免手动拍摄和翻页触发流程启发了这个实验。原作者关于[小字号与相机分辨率的说明](https://github.com/7hdmm9pp2w-code/desk-view-book-scanner/tree/v0.1.2#tips-for-better-scans)也帮助我们理解了实拍结果。

图册译读独立实现了边翻书边读中文、翻回已读页等流程。仓库未收录原项目的源码、演示素材或其附带的 Pandoc。原项目采用 [EUPL-1.2](https://github.com/7hdmm9pp2w-code/desk-view-book-scanner/blob/v0.1.2/LICENSE)。
