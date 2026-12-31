import Foundation
import Vision
import CoreImage

struct TextCheck {
    let lines: [Line]
    let enhanced: Bool
    let count: Int
    let usable: Int
    let usefulCharacters: Int
    // A rough triage signal, not a probability of a correct transcription. Count
    // the first pass as well so a lone label cannot rescue an unreadable spread.
    let referenceCount: Int
    init(_ observations: [Line], enhanced: Bool = false, reference: Int = 0) {
        self.enhanced = enhanced
        let visible = observations.filter { !$0.text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty }
        count = visible.count
        referenceCount = max(reference,visible.count)
        func readable(_ line: Line) -> Bool {
            line.confidence >= 0.6 && line.text.rangeOfCharacter(from:.alphanumerics) != nil
        }
        let strong = visible.filter(readable)
        usable = strong.count
        usefulCharacters = strong.reduce(0) { $0 + $1.text.count }
        lines = visible.map { line in
            guard !readable(line) else { return line }
            return Line(text:"[看不清]",box:line.box,confidence:0)
        }
    }

    var tooWeak: Bool {
        guard referenceCount > 0 else { return false }
        return usable == 0 || (referenceCount >= 4 && (usable * 3 < referenceCount || usefulCharacters < 6))
    }
    var message: String {
        if referenceCount == 0 { return "未检出文字" }
        return "较清楚 \(usable) / \(count) 行" + (enhanced ? " · 已增强" : "")
    }
    static let guidance = "小字仍看不清，翻译已暂停。请将单页放平、移到画面中央并增加侧光。"

    func better(than other: TextCheck) -> Bool {
        if tooWeak != other.tooWeak { return !tooWeak }
        return usable > other.usable || (usable == other.usable && usefulCharacters > other.usefulCharacters)
    }
}

extension OCR {
    private static let detailContext = CIContext(options:[.cacheIntermediates:false])

    static func detailImage(_ image: CGImage) -> CGImage? {
        let source = CIImage(cgImage:image)
        let gray = source.applyingFilter("CIColorControls",parameters:[kCIInputSaturationKey:0])
        let paper = gray.clampedToExtent().applyingFilter("CIGaussianBlur",parameters:[kCIInputRadiusKey:8]).cropped(to:source.extent)
        // Divide the gray image by an estimate of local paper luminance.
        let flat = paper.applyingFilter("CIDivideBlendMode",parameters:[kCIInputBackgroundImageKey:gray])
        let contrast = flat.applyingFilter("CIColorMatrix",parameters:[
            "inputRVector":CIVector(x:1.7,y:0,z:0,w:0),
            "inputGVector":CIVector(x:0,y:1.7,z:0,w:0),
            "inputBVector":CIVector(x:0,y:0,z:1.7,w:0),
            "inputBiasVector":CIVector(x:-0.75,y:-0.75,z:-0.75,w:0)
        ])
        let detail = contrast.clampedToExtent().applyingFilter("CIUnsharpMask",parameters:[
            kCIInputRadiusKey:1.35,kCIInputIntensityKey:0.85
        ]).cropped(to:source.extent)
        return detailContext.createCGImage(detail,from:source.extent)
    }

    static func inspect(_ image: CGImage, hint: SourceLanguage, split: Bool) throws -> TextCheck {
        let first = TextCheck(try read(image,hint:hint,split:split))
        guard first.tooWeak, let detail = detailImage(image),
              let recovered = try? read(detail,hint:hint,split:split) else { return first }
        let second = TextCheck(recovered,enhanced:true,reference:first.count)
        return second.better(than:first) ? second : first
    }
}
