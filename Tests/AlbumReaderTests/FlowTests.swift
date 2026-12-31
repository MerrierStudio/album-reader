import XCTest
@testable import AlbumReader

private final class MockJob: TranslationJob, @unchecked Sendable {
    let invalid: Bool
    let delay: Double
    let quotaDelay: Double
    init(_ delay: Double = 0, invalid: Bool = false, quotaDelay: Double = 0) {
        self.delay = delay
        self.invalid = invalid
        self.quotaDelay = quotaDelay
    }
    func cancel() {} // Deliberately return even after cancellation.
    func translate(_ batch: Batch, authorize: @escaping () -> Bool) throws -> Checked {
        Thread.sleep(forTimeInterval:quotaDelay)
        guard authorize() else { throw ReaderError.moved }
        Thread.sleep(forTimeInterval:delay)
        if invalid { return Checked(invalid:batch.blocks) }
        var result = Checked()
        for b in batch.blocks { result.good[b.key] = "译文-" + b.text }
        return result
    }
}

@MainActor final class FlowTests: XCTestCase {
    func sample(_ title: String, shade: UInt8) -> PageRecord {
        let b = Block(id:"b1",side:0,text:title,lang:"en",kind:.caption,box:.zero)
        return PageRecord(blocks:[b],signature:Signature(pixels:[shade,shade]))
    }
    func start(_ r: Reader,_ p: PageRecord) {
        r.mode = .online
        r.monitor(p.signature,now:0)
        r.monitor(p.signature,now:1)
        r.accept(p,started:1)
    }
    func testLateBDoesNotReplaceRestoredA() async throws {
        let a = sample("A",shade:100), b = sample("B",shade:200)
        var jobs = [MockJob(),MockJob(0.20)]
        let r = Reader(discover:false) { jobs.isEmpty ? MockJob() : jobs.removeFirst() }
        start(r,a)
        try await Task.sleep(for:.milliseconds(80))
        XCTAssertEqual(r.page?.translations[a.blocks[0].key],"译文-A")
        r.accept(b,started:2)
        try await Task.sleep(for:.milliseconds(60))
        r.accept(a,started:3)
        try await Task.sleep(for:.milliseconds(280))
        XCTAssertEqual(r.page?.translations[a.blocks[0].key],"译文-A")
        XCTAssertNil(r.page?.translations[b.blocks[0].key])
        XCTAssertEqual(r.hits,1)
        XCTAssertEqual(r.count,2)
        XCTAssertNil(r.error)
        r.end()
    }
    func testCloseIgnoresLateResponse() async throws {
        let r = Reader(discover:false) { MockJob(0.10) }
        start(r,sample("A",shade:100))
        try await Task.sleep(for:.milliseconds(30))
        r.end()
        try await Task.sleep(for:.milliseconds(150))
        XCTAssertNil(r.page); XCTAssertNil(r.error); XCTAssertEqual(r.count,0)
    }
    func testInvalidReplyRetriesOnlyOnce() async throws {
        let r = Reader(discover:false) { MockJob(invalid:true) }
        let p = sample("A",shade:100)
        start(r,p)
        try await Task.sleep(for:.milliseconds(140))
        XCTAssertEqual(r.count,2)
        XCTAssertEqual(r.page?.translations[p.blocks[0].key],"这段暂时无法翻译")
        r.accept(p,started:4)
        XCTAssertEqual(r.count,2)
        r.end()
    }
    func testMovementDuringQuotaCheckPreventsSend() async throws {
        let r = Reader(discover:false) { MockJob(quotaDelay:0.08) }
        start(r,sample("A",shade:100))
        r.monitor(Signature(pixels:[120,120]),now:1.15)
        try await Task.sleep(for:.milliseconds(140))
        XCTAssertEqual(r.count,0)
        r.end()
    }
}
