# Can Desk View read a paper art catalogue?

[中文记录](#中文记录) · [Home](../README.md) · [Printable sheets](print-test.pdf)

We wanted the text on the Mac to follow a paper book, even when the reader flips backwards. Three questions turned out to need separate tests.

1. **Capture.** Does the sensor image preserve the strokes in the smallest characters?
2. **Recognition.** Does the transcription agree with the paper, including punctuation and decimals?
3. **Reading.** Does the correct translation arrive in time and stay attached to its page?

## Measurements from one Mac

We tried a MacBook Pro with an M5 Pro chip and a dense Japanese art catalogue. [Apple describes Desk View](https://developer.apple.com/documentation/avfoundation/avcapturedevice/devicetype-swift.struct/deskviewcamera) as a distortion-corrected crop from an ultra-wide camera. The paired device on this Mac exposed 1920 × 1440 through AVFoundation. Focus point selection and auto-focus controls were unavailable on that device interface.

| Input to Apple Vision | Candidate lines kept / detected | Reading decision |
|---|---:|---|
| Desk View screenshot, whole selected area | 1 / 12 | Pause |
| Same screenshot, right page | 2 / 20 | Pause |
| Same screenshot, upper right paragraph | 4 / 15 | Pause |
| Direct Photo Booth JPEG, 1440 × 960, two-page view | 7 / 52 | Pause |
| Second Photo Booth JPEG, same size, closer framing | 7 / 74 | Pause |

The first three rows are **overlapping crops of one scaled screenshot**. Results include local enhancement when selected by the app. The last two are original JPEG files from a different capture path. Neither JPEG shows a single column filling the frame. Framing, page curvature, shadows and camera processing all changed. These observations document one failed reading attempt. We have omitted the source photographs and book text.

### How to interpret the fraction

[TextCheck](../Sources/AlbumReader/TextCheck.swift) counts nonblank Vision candidates. It keeps candidates containing letters or numbers and meeting a confidence threshold of 0.6. It masks the rest. When at least four candidate lines are available, it pauses if fewer than a third pass or if the retained text totals fewer than six characters. The fallback uses local brightness normalization and mild sharpening, with the first pass also considered in the reference line count. A completely empty detection is handled separately.

A line can pass and still be wrong. Characters that never became candidates are absent from the denominator. Increasing contrast can also change how many fragments Vision sees. **Do not report these fractions as OCR accuracy.**

The [scanner’s measurement script](https://github.com/7hdmm9pp2w-code/desk-view-book-scanner/blob/v0.1.2/scripts/ocr_stats.py) offers another useful check. Multiply the height of a normalized Vision bounding box by the pixel height of the image supplied to Vision. A size in points describes the physical print. A height in pixels describes the captured line. We have yet to establish what line height works reliably for this catalogue.

### Timing and page turns

- A synthetic 1920 × 1440 image with large, clean labels took about 0.09 seconds on a warm Vision pass in one run. It tests the OCR path without optics or a moving hand.
- A separate online run in version 0.1.0 on three short synthetic text blocks took about 20 seconds from scheduling through response validation, including account checks. It did not include the camera, settling or OCR. This misses our initial three-second reading goal.
- [Simulated callbacks](../Tests/AlbumReaderTests/FlowTests.swift) cover returning to page A while page B is still in flight. A ten-spread, hands-free reading session on a real book has yet to pass.

## Repeat with your own Mac

1. Print the [two original test sheets](print-test.pdf) on A4 at 100%. Use the 50 mm rule to check the scale. Only the artwork number changes, from 037 to 038. The [HTML source](print-test.html) also works offline.
2. Select **本机预览** and **单页**. Start with the sheet already still. Check the four text sizes, then compare the decimal dimensions and the exact Japanese characters against the sheet.
3. Leave the page still for a minute. Point at the illustration area. Swap sheet 037 for 038, then return to 037. Check that the number changes and returns.
4. Record the camera type, frame dimensions, page coverage, text size, missing characters, incorrect digits, and whether a hand triggered a new read. Only compare timing runs measured from the same starting event.
5. Share a short [issue](https://github.com/MerrierStudio/album-reader/issues) with observations. Keep private pages, logs, account information and credentials out of reports.

## 中文记录

起点很简单。读纸质图册的人应该能随时停下来看画，再抬头读中文，即使刚刚翻回了前一页。我们把取景、文字识别、译文显示分开测试。

这台 M5 Pro MacBook Pro 的桌上视角接口提供 1920 × 1440 的画面，未开放对焦点和自动对焦控制。上表前三行来自同一张缩放过的桌上视角截图，分别检查白框、右页和右上正文。后二行来自 Photo Booth 正对图册拍摄的两张 1440 × 960 原始 JPEG。靠近后候选行增加，但仍不足以稳定翻译。这组实验无法单独区分角度、光学细节、页面弯曲和 OCR 的影响。

表中的分数表示通过初筛的行数与检出候选行数。没有检出的字不会进入分母，通过初筛的字也可能读错。弱识别时应用会做一次亮度均衡和轻度锐化，并在内容仍过于零散时暂缓翻译。项目没有公开实拍书页或原文。

纸上字号和画面里的像素高度要分开看。参考[原项目的统计脚本](https://github.com/7hdmm9pp2w-code/desk-view-book-scanner/blob/v0.1.2/scripts/ocr_stats.py)，用 Vision 返回的归一化行框高度乘以送入识别的图像像素高度，便能比较不同取景下每行实际占用的像素。密集日文需要多少像素才能读准，还有待实测。

一次大字合成图的预热识别约需 0.09 秒，0.1.0 版的另一次三条自拟文字的联网测试约需 20 秒，含额度检查和译文校验。两次计时起点不同。模拟翻页测试通过，真实图册连续十个跨页的免操作体验仍待验证。

用 A4 纸按原尺寸打印[两页测试纸](print-test.pdf)，用页底 50 mm 标尺核对比例。也可在本地打开 [HTML 源文件](print-test.html)，关闭页眉页脚后打印。选择「本机预览」和「单页」，先逐行核对四种字号，再检查小数和单位。停留一分钟，试着指画，再从 037 翻到 038、翻回 037。两页只把作品编号从 037 改成了 038。欢迎报告取景方式、输出尺寸、纸张占画面比例、最小可读字号和具体错字，无需上传私人图册或日志。
