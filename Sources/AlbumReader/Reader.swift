import SwiftUI
import AVFoundation

enum ReaderMode { case setup, preview, online, demo }

@MainActor
final class Reader: ObservableObject {
    @Published var mode = ReaderMode.setup
    @Published var choices = [DeviceChoice]()
    @Published var deviceID = ""
    @Published var frame: CGImage?
    @Published var area = BookArea()
    @Published var page: PageRecord?
    @Published var detail = ""
    @Published var prompt = ""
    @Published var quality: TextCheck?
    @Published var cameraStarting = false
    @Published var error: ReaderError?
    @Published var busy = false
    @Published var count = 0
    @Published var hits = 0
    @Published var demoIndex = 0
    @Published var autoAdvance = true
    @Published var diagnostics = ""
    @Published var fontSize = max(18,UserDefaults.standard.double(forKey:"readingSize").nonzero ?? 24) {
        didSet { UserDefaults.standard.set(fontSize,forKey:"readingSize") }
    }
    let camera = Camera()
    private let translationQueue = DispatchQueue(label:"album.translation",qos:.userInitiated)
    private let visionQueue = DispatchQueue(label:"album.vision",qos:.userInitiated)
    private var captureID: UUID?
    private var generation = UUID()
    private var sessionID = UUID()
    private var ocrID: UUID?
    private var cache = SessionCache()
    private var stability = Stability()
    private var job: (any TranslationJob)?
    private let jobFactory: () -> any TranslationJob
    private var queue = [Batch]()
    private var misses = 0
    private var lastPageRevision = -1
    private var candidate: PageRecord?
    private var stableAt = 0.0
    private var lastFrameTime = 0.0
    private var checks = 0
    private var retries = 0
    private var cancelled = 0
    private var sentKeys = Set<String>()
    private var held: (Batch,Result<Checked,ReaderError>)?
    private var observers = [NSObjectProtocol]()
    private var checkTimer: Timer?
    var selected: DeviceChoice? { choices.first { $0.id == deviceID } }
    var reading: Bool { mode == .online || mode == .demo }

    init(discover: Bool = true, jobFactory: @escaping () -> any TranslationJob = { CodexJob() }) {
        self.jobFactory = jobFactory
        camera.onFrame = { [weak self] id, image in self?.receive(id,image) }
        camera.onFailure = { [weak self] id, reason in
            guard self?.captureID == id else { return }
            self?.end(reason)
        }
        if discover {
            refresh()
            observe()
        }
    }

    private func observe() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification,NSWorkspace.sessionDidResignActiveNotification,NSWorkspace.screensDidSleepNotification] {
            observers.append(center.addObserver(forName:name,object:nil,queue:.main) { [weak self] _ in
                Task { @MainActor in self?.end("已停止采集，请重新打开相机。") }
            })
        }
        observers.append(DistributedNotificationCenter.default().addObserver(forName:NSNotification.Name("com.apple.screenIsLocked"),object:nil,queue:.main) { [weak self] _ in
            Task { @MainActor in self?.end("已锁屏，本次阅读已结束。") }
        })
        observers.append(NotificationCenter.default.addObserver(forName:AVCaptureDevice.wasDisconnectedNotification,object:nil,queue:.main) { [weak self] note in
            let id = (note.object as? AVCaptureDevice)?.uniqueID
            Task { @MainActor in
                if self?.deviceID == id { self?.end("相机已断开，请重新检测。") }
            }
        })
        checkTimer = Timer.scheduledTimer(withTimeInterval:1,repeats:true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.captureID != nil, self.lastFrameTime > 0 else { return }
                if ProcessInfo.processInfo.systemUptime-self.lastFrameTime > 6 { self.end("未收到相机画面，请重新连接。") }
            }
        }
    }

    func refresh() {
        end()
        choices = DeviceChoice.discover()
        deviceID = choices.first(where:\.isDesk)?.id ?? ""
        if deviceID.isEmpty { detail = "未发现配对的桌上视角，请手动选择可用相机。" }
    }
    func open() {
        guard let choice = selected else { return }
        end()
        let id = UUID()
        captureID = id
        cameraStarting = true
        AVCaptureDevice.requestAccess(for:.video) { [weak self] granted in
            DispatchQueue.main.async {
                guard let self, self.captureID == id else { return }
                if granted {
                    self.lastFrameTime = ProcessInfo.processInfo.systemUptime
                    self.camera.open(choice,id:id,rotated:self.area.rotated)
                } else { self.end("请在「系统设置 → 隐私与安全性 → 相机」允许图册译读。") }
            }
        }
    }
    func rotate() {
        area.rotated.toggle()
        camera.rotate(area.rotated)
    }

    func begin(online: Bool) {
        guard frame != nil, mode == .setup else { return }
        resetReading()
        mode = online ? .online : .preview
        prompt = "等待书页停稳"
    }
    func adjust() {
        mode = .setup
        resetReading()
    }
    func end(_ message: String = "", wait: Bool = false) {
        captureID = nil
        lastFrameTime = 0
        cameraStarting = false
        mode = .setup
        resetReading()
        camera.stop(wait:wait)
        frame = nil
        detail = message
    }

    private func resetReading() {
        invalidate()
        sessionID = UUID()
        cache = SessionCache()
        stability = Stability()
        lastPageRevision = -1
        sentKeys.removeAll()
        error = nil
        page = nil
        prompt = ""
        diagnostics = ""
        quality = nil
        count = 0; hits = 0; checks = 0; retries = 0; cancelled = 0
        misses = 0
        ocrID = nil
        autoAdvance = true
    }
    private func invalidate() {
        generation = UUID()
        if let job { cancelled += 1; job.cancel() }
        job = nil
        held = nil
        queue.removeAll()
        candidate = nil
        busy = false
    }
    private func receive(_ token: UUID,_ image: CGImage) {
        guard token == captureID else { return }
        let now = ProcessInfo.processInfo.systemUptime
        lastFrameTime = now
        cameraStarting = false
        if mode != .online { frame = image }
        guard mode == .preview || mode == .online, let crop = area.crop(image), let sig = OCR.signature(crop) else { return }
        guard monitor(sig,now:now) == .recognize else { return }
        let revision = stability.revision
        guard ocrID == nil else { return }
        let stamp = UUID(), version = generation, selection = area
        let started = ProcessInfo.processInfo.systemUptime
        ocrID = stamp
        if page == nil && quality?.tooWeak != true { prompt = "正在本机识别文字" }
        visionQueue.async { [weak self] in
            let check = try? OCR.inspect(crop,hint:selection.language,split:selection.split)
            let blocks = check.map { Layout.organize($0.lines,hint:selection.language,split:selection.split) }
            DispatchQueue.main.async {
                guard let self, self.ocrID == stamp else { return }
                self.ocrID = nil
                guard self.generation == version, self.stability.settled, self.stability.revision == revision, self.captureID == token else { return }
                guard let check, let blocks else { self.lastPageRevision = -1; self.quality = nil; self.prompt = "识别失败，请调整取景或原文语言"; return }
                self.acceptScan(check,blocks:blocks,signature:sig,started:started)
            }
        }
    }

    func acceptScan(_ check: TextCheck, blocks: [Block], signature: Signature, started: Double) {
        guard mode == .preview || mode == .online else { return }
        quality = check
        if check.tooWeak && mode == .online {
            // Block new sends and late replies immediately. A second weak observation
            // clears the previous sheet just like a second empty observation.
            accept(PageRecord(blocks:[],signature:signature),started:started)
            prompt = TextCheck.guidance
            return
        }
        accept(PageRecord(blocks:blocks,signature:signature),started:started)
    }

    @discardableResult func monitor(_ sig: Signature, now: Double) -> Stability.Action {
        let action = stability.feed(sig,now:now)
        switch action {
        case .wait:
            if !stability.settled {
                if page == nil { prompt = "等待书页停稳" }
            } else if candidate == nil && ocrID == nil && lastPageRevision == stability.revision && misses == 0 {
                if let (batch,result) = held {
                    held = nil
                    finish(batch,result)
                } else if !queue.isEmpty && job == nil { sendNext() }
            }
        case .departure:
            quality = nil
            cache.save(page)
            invalidate()
            page = nil
            misses = 0
            prompt = "等待书页停稳"
        case .recognize:
            break
        }
        return action
    }

    func accept(_ incoming: PageRecord, started: Double) {
        guard mode == .preview || mode == .online else { return }
        checks += 1
        lastPageRevision = stability.revision
        if incoming.blocks.isEmpty {
            misses += 1
            if misses >= 2 {
                cache.save(page)
                invalidate()
                page = nil
                let washed = incoming.signature.pixels.filter { $0 > 246 || $0 < 9 }.count > incoming.signature.pixels.count/2
                prompt = washed ? "文字暂时看不清，请调整光线或书的位置" : "未发现可读文字"
            } else { prompt = "正在确认书页" }
            return
        }
        misses = 0
        if let current = page, current.matches(incoming) {
            candidate = nil
            if !busy { prompt = "" } else if prompt == "正在核对变化" || prompt == TextCheck.guidance { prompt = "正在翻译" }
            return
        }
        // A second observation confirms small changes such as newly visible text.
        if let current = page, current.signature.difference(incoming.signature) < 0.085,
           candidate?.matches(incoming) != true {
            candidate = incoming
            prompt = "正在核对变化"
            return
        }
        cache.save(page)
        invalidate()
        stableAt = started
        var next = incoming
        if let previous = cache.restore(incoming) {
            next.translations = previous.translations
            next.sheet = previous.sheet
            hits += 1
        }
        for block in next.blocks {
            if let local = block.direct { next.translations[block.key] = local }
            else if let saved = cache.completed(block) { next.translations[block.key] = saved }
        }
        page = next
        prompt = ""
        if mode == .online {
            queue = Batch.make(next)
            sendNext()
        }
    }

    private func sendNext() {
        guard mode == .online, error == nil, job == nil, held == nil,
              quality?.tooWeak != true, misses == 0,
              stability.settled, candidate == nil, !queue.isEmpty else { return }
        guard count < 30 else { error = .limit; return }
        let batch = queue.removeFirst()
        // Do not automatically resubmit an interrupted or unaccounted request.
        if !batch.retry && batch.blocks.contains(where:{sentKeys.contains($0.key)}) {
            queue.insert(batch,at:0)
            error = .interrupted
            return
        }
        let run = jobFactory(), version = generation, session = sessionID
        job = run
        busy = true
        prompt = "正在核对套餐余量"
        translationQueue.async { [weak self] in
            let result: Result<Checked,ReaderError>
            do {
                let checked = try run.translate(batch) { [weak self] in
                    DispatchQueue.main.sync {
                        guard let self, self.sessionID == session, self.generation == version,
                              self.mode == .online, self.stability.settled, self.candidate == nil,
                              self.lastPageRevision == self.stability.revision, self.misses == 0,
                              self.job === run, self.error == nil else { return false }
                        self.count += 1
                        if batch.retry { self.retries += 1 }
                        self.sentKeys.formUnion(batch.blocks.map(\.key))
                        self.prompt = "正在翻译"
                        return true
                    }
                }
                result = .success(checked)
            } catch { result = .failure(error as? ReaderError ?? .connection) }
            DispatchQueue.main.async {
                guard let self, self.mode == .online, self.generation == version, self.job === run else { return }
                self.job = nil
                if !self.stability.settled || self.candidate != nil || self.ocrID != nil || self.lastPageRevision != self.stability.revision || self.misses > 0 {
                    self.held = (batch,result)
                } else { self.finish(batch,result) }
            }
        }
    }

    private func finish(_ batch: Batch,_ result: Result<Checked,ReaderError>) {
        busy = false
        prompt = ""
        switch result {
        case .failure(.moved):
            queue.insert(batch,at:0)
            prompt = "等待书页停稳"
        case .failure(let issue):
            error = issue
        case .success(let checked):
            for (key,value) in checked.good { page?.translations[key] = value }
            if !checked.invalid.isEmpty {
                if batch.retry {
                    for block in checked.invalid { page?.translations[block.key] = "这段暂时无法翻译" }
                } else {
                    queue.insert(Batch(checked.invalid,retry:true),at:0)
                }
            }
            let dt = ProcessInfo.processInfo.systemUptime - stableAt
            diagnostics = String(format:"本页 %.1f 秒 · 已发 %d 批 · 重试 %d · 取消 %d · 回看 %d",dt,count,retries,cancelled,hits)
            sendNext()
        }
    }
    func retry() {
        guard mode == .online, error != .limit, error != .unsafe, let page else { return }
        error = nil
        queue = Batch.make(page)
        for block in page.blocks { sentKeys.remove(block.key) }
        sendNext()
    }

    func demo(_ index: Int = 0) {
        end()
        mode = .demo
        demoIndex = index
        let demo = Examples.pages[index]
        var result = PageRecord(blocks:[],signature:Signature(pixels:[0]))
        for (n,entry) in demo.enumerated() {
            let b = Block(id:"b\(n)",side:entry.0,text:entry.2,lang:"zh",kind:entry.1,box:.zero)
            result.blocks.append(b)
            result.translations[b.key] = b.text
        }
        page = result
        if result.blocks.isEmpty { prompt = "本页无文字" }
    }
}

private extension Double {
    var nonzero: Double? { self == 0 ? nil : min(self,42) }
}

enum Examples {
    static let pages: [[(Int,Block.Kind,String)]] = [
        [(0,.title,"海边的清晨"),(0,.caption,"作品 037　木版画\n纸、墨　24.8 × 36.2 cm"),
         (0,.body,"远处的船帆只有米粒大小。海面留出一条狭长的白，沿着防波堤折向岸边。"),
         (1,.title,"松林小径"),(1,.caption,"作品 038　纸本水墨\n创作年代不详　私人收藏"),
         (1,.body,"画面右侧的松树略向海面倾斜。林间露出一段弯曲的小径，尽头隐在雾里。")],
        [(0,.title,"雨后的庭院"),(0,.caption,"作品 039　布面油画\n19[看不清]5 年　53 × 65 cm"),
         (1,.title,"纸上的光"),(1,.body,String(repeating:"画家沿窗棂细细勾出木纹，又在门槛内侧留了一线亮色。沿着这一线亮色，可以看到湿润的石阶和窗外的树影。",count:9))],
        []
    ]
}
