import AVFoundation
import Vision
import AppKit
import CoreImage

struct DeviceChoice: Identifiable {
    let id: String
    let label: String
    let isDesk: Bool
    let device: AVCaptureDevice

    static func discover() -> [DeviceChoice] {
        let builtIns = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera], mediaType:.video, position:.unspecified).devices
        let desk = builtIns.compactMap(\.companionDeskViewCamera).first
        let others = AVCaptureDevice.DiscoverySession(deviceTypes: [.deskViewCamera,.builtInWideAngleCamera,.external,.continuityCamera],
                                                     mediaType:.video,position:.unspecified).devices
        var seen = Set<String>()
        return ([desk].compactMap { $0 } + others).filter { seen.insert($0.uniqueID).inserted }.map { device in
            let paired = device.uniqueID == desk?.uniqueID
            return DeviceChoice(id:device.uniqueID, label: paired ? "内置桌上视角" : device.localizedName,
                                isDesk:paired,device:device)
        }
    }
}

struct BookArea {
    var frame = CGRect(x:0.045,y:0.07,width:0.91,height:0.86)
    var rotated = false
    var split = true
    var language: SourceLanguage = .auto
    func crop(_ image: CGImage) -> CGImage? {
        let area = frame.applying(CGAffineTransform(scaleX: CGFloat(image.width), y: CGFloat(image.height)))
        return image.cropping(to: area.integral)
    }
}

enum OCR {
    static func read(_ image: CGImage, hint: SourceLanguage, split: Bool) throws -> [Line] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        request.minimumTextHeight = 0.007
        let supported = try request.supportedRecognitionLanguages()
        let order = (hint == .auto ? [] : [hint.code]) + ["ja","en","zh-Hans","fr","de","it","es","ko","zh-Hant"]
        var langs = [String]()
        for code in order {
            if let match = supported.first(where: { $0 == code || $0.hasPrefix(code+"-") }), !langs.contains(match) {
                langs.append(match)
            }
        }
        if !langs.isEmpty { request.recognitionLanguages = langs }
        let handler = VNImageRequestHandler(cgImage:image,options:[:])
        try handler.perform([request])
        return (request.results ?? []).compactMap { observation -> Line? in
            guard let top = observation.topCandidates(1).first else { return nil }
            let b = observation.boundingBox
            return Line(text: top.string, box: CGRect(x:b.minX,y:1-b.maxY,width:b.width,height:b.height), confidence:top.confidence)
        }
    }

    static func signature(_ image: CGImage) -> Signature? {
        let w = 64, h = 48
        var pixels = [UInt8](repeating:0,count:w*h)
        let drawn = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data:raw.baseAddress, width:w,height:h,bitsPerComponent:8,bytesPerRow:w,
                                      space:CGColorSpaceCreateDeviceGray(), bitmapInfo:CGImageAlphaInfo.none.rawValue)
            else { return false }
            ctx.interpolationQuality = .low
            ctx.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
            return true
        }
        return drawn ? Signature(pixels:pixels) : nil
    }
}

final class Camera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let queue = DispatchQueue(label:"album.camera",qos:.userInitiated)
    private let session = AVCaptureSession()
    private let context = CIContext(options:[.cacheIntermediates:false])
    private var lastFrame = -1.0
    private var token: UUID?
    private var activeID: String?
    private var rotated = false
    var onFrame: ((UUID,CGImage) -> Void)?
    var onFailure: ((UUID,String) -> Void)?

    private func teardown() {
        token = nil
        activeID = nil
        if session.isRunning { session.stopRunning() }
        session.inputs.forEach { session.removeInput($0) }
        session.outputs.forEach { session.removeOutput($0) }
    }
    func stop(wait: Bool = false) {
        if wait { queue.sync { teardown() } } else { queue.async { self.teardown() } }
    }
    func rotate(_ value: Bool) { queue.async { self.rotated = value } }
    func open(_ choice: DeviceChoice, id: UUID, rotated: Bool) {
        queue.async { [self] in
            teardown()
            self.rotated = rotated
            let device = choice.device
            do {
                let input = try AVCaptureDeviceInput(device:device)
                let output = AVCaptureVideoDataOutput()
                output.alwaysDiscardsLateVideoFrames = true
                output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA]
                guard session.canAddInput(input) else { throw ReaderError.missing }
                session.addInput(input)
                guard session.canAddOutput(output) else { throw ReaderError.missing }
                session.addOutput(output)
                if session.canSetSessionPreset(.high) { session.sessionPreset = .high }
                do {
                    let candidates = device.formats.filter {
                        let d = CMVideoFormatDescriptionGetDimensions($0.formatDescription)
                        return d.width <= 3840 && d.height <= 2880
                    }
                    if let best = candidates.max(by:{ a,b in
                        let x = CMVideoFormatDescriptionGetDimensions(a.formatDescription)
                        let y = CMVideoFormatDescriptionGetDimensions(b.formatDescription)
                        return x.width*x.height < y.width*y.height
                    }) {
                        try device.lockForConfiguration()
                        device.activeFormat = best
                        device.unlockForConfiguration()
                    }
                }
                if let connection = output.connection(with:.video), connection.isVideoMirroringSupported {
                    connection.automaticallyAdjustsVideoMirroring = false
                    connection.isVideoMirrored = false
                }
                output.setSampleBufferDelegate(self,queue:queue)
                activeID = choice.id
                token = id
                session.startRunning()
                if !session.isRunning { throw ReaderError.missing }
            } catch {
                teardown()
                DispatchQueue.main.async { self.onFailure?(id,"相机暂不可用，请关闭占用相机的应用后重试。") }
            }
        }
    }
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = ProcessInfo.processInfo.systemUptime
        guard let id = token, now-lastFrame > 0.13,
              let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastFrame = now
        let raw = CIImage(cvPixelBuffer:buffer)
        let ci = rotated ? raw.oriented(.down) : raw
        if let image = context.createCGImage(ci,from:ci.extent) {
            DispatchQueue.main.async { [weak self] in self?.onFrame?(id,image) }
        }
    }
}
