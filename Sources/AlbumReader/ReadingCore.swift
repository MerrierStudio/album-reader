import CoreGraphics
import Foundation
import NaturalLanguage

enum SourceLanguage: String, CaseIterable, Identifiable {
    case auto = "自动", ja = "日语", en = "英语", fr = "法语", de = "德语"
    case it = "意大利语", es = "西班牙语", ko = "韩语", zh = "中文"
    var id: String { rawValue }
    var code: String { String(describing: self) }
}

struct Line {
    var text: String
    var box: CGRect // Normalized, top left of the selected book area.
    var confidence: Float = 1
}

struct Block: Equatable, Identifiable {
    enum Kind: String { case title, caption, body }
    let id: String
    let side: Int
    let text: String
    let lang: String
    let kind: Kind
    let box: CGRect
    var key: String { lang + "|" + kind.rawValue + "|" + text }
    var direct: String? {
        switch lang {
        case "zh", "zxx": return text
        case "zh-Hant": return text.applyingTransform(StringTransform("Traditional-Simplified"), reverse: false) ?? text
        case "und": return "语言待确认"
        case "other": return "暂不支持该语言"
        case "blur": return "[看不清]"
        default: return nil
        }
    }
}

enum Layout {
    static func matches(_ s: String, _ pattern: String) -> Bool {
        s.range(of: pattern, options: .regularExpression) != nil
    }

    static func language(_ s: String, hint: SourceLanguage, context: String?) -> String {
        let clean = s.replacingOccurrences(of: "[看不清]", with: "")
        if clean.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "blur" }
        if matches(clean, #"(?i)^[\d\s.,:;()×x/–—\-°%#№'“”]*(?:(?:mm|cm|m|kg|g|in|年|月|日|頁|页)[\d\s.,:;()×x/–—\-°%#№'“”]*)*$"#) { return "zxx" }
        if matches(clean, #"[ぁ-ヿ]"#) { return "ja" }
        if matches(clean, #"[가-힣]"#) { return "ko" }
        let detected = NLLanguageRecognizer.dominantLanguage(for: clean)?.rawValue ?? "und"
        if matches(clean, #"\p{Han}"#) {
            if matches(clean, "个人收藏|私人收藏|作品名称|纸本|年代不详|布面油画|简体中文|[这为纸个创简艺术馆册录号对说仅译时与观们图读门丝绢页龙实张细]") { return "zh" }
            if matches(clean, "館藏|藝術家|紙本水墨|創作年代|私人收藏品") { return "zh-Hant" }
            if hint == .ja || (hint == .auto && context == "ja" && clean.count <= 18) ||
                matches(clean,"個人蔵|制作年不詳|所蔵|美術館|作品名不詳|版画家|紙、墨|木版画|[図絵収蔵]") { return "ja" }
            if detected == "zh-Hant" { return "zh-Hant" }
            if detected == "zh-Hans" || hint == .zh { return "zh" }
            return detected == "ja" ? "ja" : "und"
        }
        let supported = ["ja","ko","fr","en","de","it","es"]
        if supported.contains(detected) { return detected }
        if matches(clean, #"[a-zA-Z]"#) {
            if supported.contains(hint.code) && hint != .ja && hint != .ko { return hint.code }
            return "auto"
        }
        return detected == "und" ? "und" : "other"
    }

    static func organize(_ lines: [Line], hint: SourceLanguage, split: Bool) -> [Block] {
        let lines = lines.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !lines.isEmpty else { return [] }
        let median = lines.map(\.box.height).sorted()[lines.count / 2]
        let ctx = lines.contains { matches($0.text, #"[ぁ-ヿ]"#) } ? "ja" : nil
        let sides = Dictionary(grouping: lines) { split && $0.box.midX >= 0.5 ? 1 : 0 }
        var result = [Block]()
        for side in [0,1] {
            let sorted = (sides[side] ?? []).sorted { $0.box.minY < $1.box.minY }
            var rows = [[Line]]()
            for line in sorted {
                if let prev = rows.last?.first, abs(line.box.midY - prev.box.midY) < 0.45 * max(prev.box.height,line.box.height) {
                    rows[rows.count-1].append(line)
                } else { rows.append([line]) }
            }
            var groups = [(Line, String, Block.Kind)]()
            for var item in rows.flatMap({ $0.sorted { $0.box.minX < $1.box.minX } }) {
                item.text = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    .replacingOccurrences(of: "□", with: "[看不清]")
                    .replacingOccurrences(of: "\u{fffd}", with: "[看不清]")
                if item.confidence < 0.32 { item.text = "[看不清]" }
                let lang = language(item.text, hint: hint, context: ctx)
                let numbered = matches(item.text, #"(?i)^(?:作品|図|图|fig\.?|no\.?|plate)?\s*\d{1,5}\b"#)
                let kind: Block.Kind = item.box.height > median * 1.45 && !numbered ? .title :
                    (numbered || item.box.height < median * 0.88 || item.text.count < 26 ? .caption : .body)
                if let (previous, prevLang, prevKind) = groups.last,
                   lang == prevLang, kind != .title, prevKind != .title, !numbered,
                   lang != "blur", lang != "zxx", lang != "und",
                   abs(previous.box.minX-item.box.minX) < 0.032,
                   item.box.minY >= previous.box.maxY - item.box.height * 0.2,
                   item.box.minY - previous.box.maxY < item.box.height * 0.65,
                   previous.text.count + item.text.count < 450,
                   !matches(previous.text, #"[。.!?！？]$"#),
                   (prevKind == .body || previous.box.width > (split ? 0.30 : 0.63)) {
                    let separator = ["ja","zh","zh-Hant"].contains(lang) ? "" : " "
                    groups[groups.count-1].0 = Line(text: previous.text + separator + item.text,
                                                  box: previous.box.union(item.box))
                } else {
                    groups.append((item,lang,kind))
                }
            }
            for (line,lang,kind) in groups {
                result.append(Block(id: "b\(result.count+1)",side: side,text: line.text,lang: lang,kind: kind,box: line.box))
            }
        }
        return result
    }
}

struct Signature {
    let pixels: [UInt8]
    func difference(_ other: Signature) -> Double {
        guard pixels.count == other.pixels.count, !pixels.isEmpty else { return 1 }
        var total = 0
        for i in pixels.indices { total += abs(Int(pixels[i])-Int(other.pixels[i])) }
        return Double(total) / (255 * Double(pixels.count))
    }
}

struct Stability {
    enum Action { case wait, departure, recognize }
    private var anchor: Signature?
    private var accepted: Signature?
    private var since = 0.0
    private var lastOCR = -100.0
    private var movement = 0
    private(set) var settled = false
    private(set) var revision = 0

    mutating func feed(_ frame: Signature, now: Double) -> Action {
        // Compare with the start of the stable interval so a slow page turn also registers.
        let changed = anchor.map { frame.difference($0) > 0.022 } ?? true
        if changed { anchor = frame; since = now; settled = false; revision &+= 1 }
        if let prior = accepted, prior.difference(frame) > 0.115 {
            movement += 1
            if movement >= 2 {
                movement = 0
                accepted = nil
                since = now
                settled = false
                return .departure
            }
        } else { movement = 0 }
        guard now - since >= 0.92 else { return .wait }
        settled = true
        // Occasional local OCR catches a changed caption in an otherwise identical spread.
        let different = accepted.map { frame.difference($0) > 0.007 } ?? true
        if now - lastOCR >= (different ? 0.95 : 2.8) {
            accepted = frame
            lastOCR = now
            return .recognize
        }
        return .wait
    }
}

struct PageRecord {
    var blocks: [Block]
    var signature: Signature
    var translations = [String:String]()
    var sheet = 0
    var keys: [String] { blocks.map { String($0.side) + "|" + $0.key } }
    func matches(_ next: PageRecord) -> Bool {
        keys == next.keys && signature.difference(next.signature) < 0.095 &&
            zip(blocks,next.blocks).allSatisfy { abs($0.box.midY-$1.box.midY) < 0.09 }
    }
}

struct SessionCache {
    private var pages = [PageRecord]()
    mutating func save(_ page: PageRecord?) {
        guard let page, !page.blocks.isEmpty else { return }
        pages.removeAll { $0.matches(page) }
        pages.append(page)
        if pages.count > 40 { pages.removeFirst() }
    }
    func restore(_ page: PageRecord) -> PageRecord? { pages.last { $0.matches(page) } }
    func completed(_ block: Block) -> String? {
        pages.reversed().lazy.compactMap { $0.translations[block.key] }.first
    }
}

struct Batch {
    let blocks: [Block]
    let retry: Bool
    init(_ blocks: [Block], retry: Bool = false) { self.blocks = blocks; self.retry = retry }
    static func make(_ page: PageRecord) -> [Batch] {
        var seen = Set<String>()
        let candidates = page.blocks.filter { $0.direct == nil && page.translations[$0.key] == nil && seen.insert($0.key).inserted }
        let ordered = candidates.filter { $0.kind != .body } + candidates.filter { $0.kind == .body }
        var size = 0, group = [Block](), batches = [Batch]()
        for block in ordered {
            if !group.isEmpty && (size + block.text.count > 1300 || group.count == 16 ||
                (block.kind == .body && group.first?.kind != .body && ordered.count > 8)) {
                batches.append(Batch(group)); group = []; size = 0
            }
            size += block.text.count
            group.append(block)
        }
        if !group.isEmpty { batches.append(Batch(group)) }
        return batches
    }

    func encoded() throws -> Data {
        let items = blocks.map { ["id": $0.id, "lang": $0.lang, "kind": $0.kind.rawValue, "text": $0.text] }
        return try JSONSerialization.data(withJSONObject: ["target":"zh-Hans", "blocks":items],options: [.sortedKeys])
    }
}

enum ReaderError: String, Error {
    case missing = "未找到已验证的 Codex，请检查 ChatGPT 安装。"
    case account = "无法确认 ChatGPT 登录，请先在 Codex 中登录。"
    case quota = "套餐余量或费用无法确认，已暂停发送。请检查用量后重试。"
    case connection = "翻译连接中断，请检查网络及登录后再试。"
    case timeout = "翻译超时，已暂停。重试可能再次消耗额度。"
    case unsafe = "翻译任务未通过隔离检查，已停止发送。"
    case output = "译文格式不完整，已暂停。"
    case moved = "书页已移动，等待重新确认"
    case interrupted = "此前的翻译已中止，请确认是否重新提交。"
    case cancelled = "已取消"
    case limit = "本次已发送 30 批，已停止联网。请核对套餐用量。"
}

struct Checked {
    var good: [String:String] = [:]
    var invalid: [Block] = []
    static func protected(_ text: String) -> [String] {
        let s = text.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? text
        let regex = try! NSRegularExpression(pattern: #"\[看不清\]|[A-Za-z]{1,4}-?\d+(?:\.\d+)?|\d+(?:\.\d+)?|(?<![A-Za-z])(?:mm|cm|kg|m|g|㎝|㎜|µm)(?![A-Za-z])|×|%|°"#)
        return regex.matches(in: s,range: NSRange(s.startIndex...,in:s)).map { (s as NSString).substring(with:$0.range) }
    }
    static func validate(_ data: Data, batch: Batch) throws -> Checked {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String:Any],
              json.count == 1, let rows = json["blocks"] as? [[String:String]],
              rows.allSatisfy({ row in
                  Set(row.keys) == ["status","id","translation"] && batch.blocks.contains { $0.id == row["id"] }
              }) else { throw ReaderError.output }
        var checked = Checked()
        for block in batch.blocks {
            let matching = rows.filter { $0["id"] == block.id }
            let expected = block.text.contains("[看不清]") ? "partial" : "ok"
            guard matching.count == 1, let row = matching.first, row["status"] == expected,
                  let output = row["translation"]?.trimmingCharacters(in:.whitespacesAndNewlines),
                  !output.isEmpty, output.count <= max(100,block.text.count * 4),
                  protected(block.text) == protected(output),
                  !Layout.matches(output, #"[\x{202A}-\x{202E}\x{2066}-\x{2069}]"#)
            else { checked.invalid.append(block); continue }
            checked.good[block.key] = output
        }
        return checked
    }
}
