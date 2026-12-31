# Album Reader · 图册译读

[简体中文](README.zh-CN.md) · [Field notes](docs/field-notes.md) · [Printable test sheets](docs/print-test.pdf)

**Can you turn the pages of a paper art book and glance up at a Chinese translation on your Mac?** Album Reader is a small macOS experiment in reading without touching the keyboard. It watches for a still page, reads text locally with Apple Vision, and can send text to Codex for translation into Simplified Chinese.

![Album Reader setup with the camera off and local preview selected](docs/setup.png)

**Status · 0.1.1, experimental.** In our test with a dense Japanese art catalogue, the MacBook Pro’s built-in Desk View lost too much detail for reliable reading. The app can spot uncertain text and pause translation. Some errors still look convincing. Start with large print and check the transcription against the paper.

## Try it on a Mac

You need macOS 14 or later and Xcode with Swift 5.10 or later. The Swift package has no third-party dependencies. The interface is in Simplified Chinese. You can try the layout without a camera, account, or network connection after building.

```sh
git clone https://github.com/MerrierStudio/album-reader.git
cd album-reader
swift test
./build.sh
open "dist/0.1.1/图册译读.app"
```

The build script assembles and ad hoc signs a local app with the camera usage description, icon, and translation resources. Launch the bundle to test camera access. The online test is opt-in and skipped by default.

1. **See the layout.** Choose **先看离线示例** at the bottom right. Switch between captions, long text, and an illustration-only page.
2. **Check real text locally.** Choose **本机预览** and **打开相机**. When available, the app selects the built-in Desk View camera. Choose a different camera manually if needed. Frame the book using the white handles. Align the dashed line with the binding, or select **单页** for one page.
3. **Check the smallest caption.** Click **检查小字** and drag the green box over the text. Magnification shows the available pixels. Use **检查文字识别** to compare the transcription with a name, date and decimal measurement on paper.
4. **Translate only if the text looks right.** Return to setup, choose **Codex 翻译**, click **开始阅读**, and approve text sharing for this session. Turn the page and let it settle. Move the pointer to show the controls. **停止联网** ends online reading and returns to local camera setup. **结束阅读** stops the camera.

![Two columns of Chinese text with artwork numbers and measurements in the built-in offline demo](docs/reading.png)

*The demo uses original sample captions and prose. Both screenshots were rendered from the app with camera discovery disabled.*

## What we learned

An apparently legible heading can sit above a paragraph that OCR barely recognizes. In one Desk View screenshot, only **1 of 12** candidate lines in the selected spread cleared our confidence filter after enhancement. A closer crop of the upper-right text gave **4 of 15**. The crops overlap, and a line can pass the filter even when Vision gets a character wrong.

In a separate 0.1.0 test on three short synthetic text blocks, one translation job took about **20 seconds**, including the account check. A cached revisit can avoid that wait. See the [measurements and test procedure](docs/field-notes.md) for the limits of these observations.

## Optional online translation

The reading layout and local OCR work independently of Codex. The experimental translation path expects a signed Codex CLI inside `/Applications/ChatGPT.app`, an existing ChatGPT login, internet access and available plan usage. The [adapter](Sources/AlbumReader/Codex.swift) checks a specific executable path, signature, features and account response. A different installation or CLI version can make translation unavailable. The repository distributes neither the CLI nor model weights.

- **Before consent** the reader processes camera frames and OCR locally. It does not maintain a book archive.
- **After consent** the app checks plan availability and submits recognized text, temporary IDs, content types, language hints and translation instructions to OpenAI via [Codex](https://learn.chatgpt.com/docs/non-interactive-mode). The app does not attach photos or video. Only point it at material you have permission to share.
- **Usage** counts against the account. The app caps a reading session at 30 batches including content retries, and pauses on ambiguous quota data or a reported window at 95% or more. These safeguards cannot guarantee the final cost. Check [plan settings and usage](https://learn.chatgpt.com/docs/pricing) before enabling the feature.
- **Stopping** cancels outstanding work and clears the reading session. A submitted request may still count. CLI and service data handling are separate from the app’s in-memory cache.

## Explore the code

| Question | Implementation |
|---|---|
| When is the paper still? | [Frame sampling](Sources/AlbumReader/Capture.swift) and [stability and page identity](Sources/AlbumReader/ReadingCore.swift) |
| Is the print legible enough? | [On-device confidence checks and optional contrast adjustment](Sources/AlbumReader/TextCheck.swift) |
| What happens when you turn from A to B and back to A? | [Reader lifecycle](Sources/AlbumReader/Reader.swift) and [delayed-response tests](Tests/AlbumReaderTests/FlowTests.swift) |
| Can the translation change an artwork number? | [Response schema](Resources/Translation.json) and [field validation](Sources/AlbumReader/ReadingCore.swift) |

[Contributions](CONTRIBUTING.md) are welcome, especially repeatable tests of small print and mixed-language captions.

## Acknowledgements

Thank you to [7hdmm9pp2w-code](https://github.com/7hdmm9pp2w-code) for [Desk View Book Scanner v0.1.2](https://github.com/7hdmm9pp2w-code/desk-view-book-scanner/tree/v0.1.2). Its hands-free capture workflow inspired this experiment. Its [notes on small print](https://github.com/7hdmm9pp2w-code/desk-view-book-scanner/tree/v0.1.2#tips-for-better-scans) helped us interpret our camera results.

We wrote Album Reader independently to display translations while a reader turns pages, including revisits to an earlier spread. This repository contains no scanner source, media or bundled Pandoc. Desk View Book Scanner has its own [EUPL-1.2 license](https://github.com/7hdmm9pp2w-code/desk-view-book-scanner/blob/v0.1.2/LICENSE).
