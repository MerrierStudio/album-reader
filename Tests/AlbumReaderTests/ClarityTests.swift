import XCTest
import ImageIO
@testable import AlbumReader

final class ClarityTests: XCTestCase {
    let poor = Line(text:"abc",box:.zero,confidence:0.50)
    let sharp = Line(text:"雨の庭 037",box:.zero,confidence:0.96)

    func testEmptyAndSmallCaptions() {
        XCTAssertFalse(TextCheck([]).tooWeak)
        XCTAssertFalse(TextCheck([sharp]).tooWeak)
        XCTAssertTrue(TextCheck([poor]).tooWeak)
        XCTAssertEqual(TextCheck([poor]).lines.first?.text,"[看不清]")
        XCTAssertTrue(TextCheck([Line(text:"...",box:.zero,confidence:1)]).tooWeak)
        XCTAssertFalse(TextCheck([Line(text:"春",box:.zero,confidence:0.92)]).tooWeak)
    }
    func testSparseRecoveryDoesNotMakeFullPageReadable() {
        let first = TextCheck(Array(repeating:poor,count:12))
        let patch = TextCheck([sharp],enhanced:true,reference:12)
        XCTAssertTrue(patch.better(than:first))
        XCTAssertTrue(patch.tooWeak)
        XCTAssertFalse(TextCheck([sharp,sharp,poor]).tooWeak)
    }
    func testLensAtEdgesAndRetina() {
        let image = CGSize(width:1920,height:1440)
        let window = CGSize(width:290,height:100)
        for z: CGFloat in [1,2,4] {
            for p in [CGPoint.zero,CGPoint(x:0.5,y:0.5),CGPoint(x:1,y:1)] {
                let rect = DetailArea.crop(point:p,image:image,window:window,scale:2,zoom:z)
                XCTAssertTrue(CGRect(origin:.zero,size:image).contains(rect))
                XCTAssertEqual(rect.width*z,580)
                XCTAssertEqual(rect.height*z,200)
            }
        }
    }
    @MainActor func testWeakPagePausesAndResumesLocally() async {
        var launches = 0
        let reader = Reader(discover:false) { launches += 1; return NeverSend() }
        let sig = Signature(pixels:[90,90])
        reader.mode = .online
        reader.monitor(sig,now:0); reader.monitor(sig,now:1)
        let bad = TextCheck([poor,poor,poor,poor,sharp])
        let blocks = Layout.organize(bad.lines,hint:.ja,split:false)
        for time in 1...4 { reader.acceptScan(bad,blocks:blocks,signature:sig,started:Double(time)) }
        XCTAssertEqual(launches,0)
        XCTAssertEqual(reader.count,0)
        XCTAssertNil(reader.page)
        XCTAssertEqual(reader.prompt,TextCheck.guidance)
        let good = TextCheck([sharp])
        reader.acceptScan(good,blocks:Layout.organize(good.lines,hint:.ja,split:false),signature:sig,started:5)
        XCTAssertEqual(launches,1)
        reader.end()
        XCTAssertNil(reader.quality)
    }
    func testDetailProcessingKeepsDimensions() throws {
        let ctx = try XCTUnwrap(CGContext(data:nil,width:360,height:210,bitsPerComponent:8,bytesPerRow:0,
            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try XCTUnwrap(ctx.makeImage())
        let result = try XCTUnwrap(OCR.detailImage(image))
        XCTAssertEqual(result.width,image.width)
        XCTAssertEqual(result.height,image.height)
    }
}

private final class NeverSend: TranslationJob {
    func cancel() {}
    func translate(_ batch: Batch,authorize: @escaping () -> Bool) throws -> Checked { throw ReaderError.cancelled }
}
