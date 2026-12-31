# Contributing to Album Reader

[Field notes](docs/field-notes.md) · [中文说明](README.zh-CN.md)

The most helpful first contribution is a repeatable observation. Start with the [printable sheets](docs/print-test.pdf) and local preview. You do not need an online account.

- Give the Mac model family, OS version, camera mode, frame dimensions, page size, and the smallest reliably readable line.
- Explain what you expected and what happened. Include the number on both pages if you saw an incorrect cache hit.
- Use original, synthetic, or public-domain examples. Never attach personal photos, private pages, access tokens, account details or complete diagnostic logs.
- For a code change, keep camera capture, local OCR and optional online requests separate. Add a focused test for behavior changes. Run `swift test` and `./build.sh` on a Mac. State which behavior you verified with paper and which you simulated.
- Leave `ALBUM_TEST_ONLINE` unset for ordinary work. The optional test sends synthetic text using the signed-in account and consumes usage. Do not run it on a contributor's behalf or in shared CI.

## 中文

欢迎提交可重复的测试结果。用[自拟测试页](docs/print-test.pdf)和本机预览就能参加。请说明机型、系统、相机模式、画面尺寸、最小可读字号，以及纸面与结果的差异。不要上传私人照片、书页、登录凭据或完整日志。

提交代码前请运行 `swift test` 和 `./build.sh`。说明哪些验证来自实拍、哪些来自模拟。默认不启用联网测试。
