import SwiftUI
import UIKit
import AVFoundation
import AVKit

// Chế độ cửa sổ nổi (PiP) cho máy không có TrollStore: vẽ từng khung hình rồi đẩy vào AVSampleBufferDisplayLayer
final class PipIsland: NSObject, AVPictureInPictureSampleBufferPlaybackDelegate {
    static let shared = PipIsland()
    let layer = AVSampleBufferDisplayLayer()
    var cfg = Cfg()
    private var pip: AVPictureInPictureController?
    private var link: CADisplayLink?
    private let size = CGSize(width: 640, height: 214)
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var picture: UIImage?
    private var mascot: UIImage?
    private var frames = 0

    func start(_ c: Cfg) {
        cfg = c
        guard AVPictureInPictureController.isPictureInPictureSupported() else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        startSilence()
        var timebase: CMTimebase?
        CMTimebaseCreateWithSourceClock(allocator: kCFAllocatorDefault, sourceClock: CMClockGetHostTimeClock(), timebaseOut: &timebase)
        if let tb = timebase {
            CMTimebaseSetTime(tb, time: CMClockGetTime(CMClockGetHostTimeClock()))
            CMTimebaseSetRate(tb, rate: 1)
            layer.controlTimebase = tb
        }
        layer.videoGravity = .resizeAspect
        if pip == nil {
            let source = AVPictureInPictureController.ContentSource(sampleBufferDisplayLayer: layer, playbackDelegate: self)
            pip = AVPictureInPictureController(contentSource: source)
            pip?.canStartPictureInPictureAutomaticallyFromInline = true
            pip?.requiresLinearPlayback = true
        }
        link?.invalidate()
        link = CADisplayLink(target: self, selector: #selector(tick))
        link?.preferredFramesPerSecond = 30
        link?.add(to: .main, forMode: .common)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [self] in
            if pip?.isPictureInPicturePossible == true { pip?.startPictureInPicture() }
        }
    }

    func stop() {
        pip?.stopPictureInPicture()
        link?.invalidate()
        link = nil
        player.stop()
        engine.stop()
    }

    // Âm thanh im lặng để iOS không treo app khi nằm nền
    private func startSilence() {
        guard !engine.isRunning, let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100) else { return }
        if player.engine == nil {
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
        }
        buffer.frameLength = 44100
        buffer.floatChannelData?[0].initialize(repeating: 0, count: 44100)
        try? engine.start()
        player.scheduleBuffer(buffer, at: nil, options: .loops)
        player.play()
    }

    @objc private func tick() {
        frames += 1
        if frames % 60 == 1 {
            picture = UIImage(contentsOfFile: Store.imagePath)
            mascot = UIImage(contentsOfFile: Store.mascotPath)
        }
        var pixels: CVPixelBuffer?
        let attrs: [CFString: Any] = [kCVPixelBufferCGBitmapContextCompatibilityKey: true, kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any]]
        CVPixelBufferCreate(nil, Int(size.width), Int(size.height), kCVPixelFormatType_32BGRA, attrs as CFDictionary, &pixels)
        guard let buffer = pixels else { return }
        CVPixelBufferLockBaseAddress(buffer, [])
        if let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: Int(size.width), height: Int(size.height),
                               bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                               space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
            ctx.translateBy(x: 0, y: size.height)
            ctx.scaleBy(x: 1, y: -1)
            UIGraphicsPushContext(ctx)
            draw()
            UIGraphicsPopContext()
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])

        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: buffer, formatDescriptionOut: &format)
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        guard let fmt = format,
              CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: buffer, formatDescription: fmt,
                                                       sampleTiming: &timing, sampleBufferOut: &sample) == noErr,
              let s = sample else { return }
        if let list = CMSampleBufferGetSampleAttachmentsArray(s, createIfNecessary: true), CFArrayGetCount(list) > 0 {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(list, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(dict, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        if layer.status == .failed { layer.flush() }
        if layer.isReadyForMoreMediaData { layer.enqueue(s) }
    }

    private func draw() {
        let w = size.width, h = size.height
        let (r, g, b, a) = (CGFloat(cfg.bgR), CGFloat(cfg.bgG), CGFloat(cfg.bgB), CGFloat(cfg.bgA))
        // PiP là video nên không trong suốt được: độ đậm 0% nghĩa là hòa vào nền đen
        UIColor(red: r * a, green: g * a, blue: b * a, alpha: 1).setFill()
        UIRectFill(CGRect(origin: .zero, size: size))
        let t = Date().timeIntervalSince1970
        if cfg.face == 1 {
            let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: h * 0.5, weight: .semibold), .foregroundColor: UIColor.white]
            let text = Self.clock.string(from: Date()) as NSString
            let sz = text.size(withAttributes: attrs)
            text.draw(at: CGPoint(x: (w - sz.width) / 2, y: (h - sz.height) / 2), withAttributes: attrs)
        } else if cfg.face == 3, let img = picture {
            fill(img, in: CGRect(origin: .zero, size: size))
        } else if cfg.face == 2 {
            let f = EyeBrain.shared.frame(t, sleepAfter: cfg.sleepMin * 60)
            let d = h * CGFloat(cfg.eyeSize / max(cfg.h, 20)) * (1 + 0.25 * CGFloat(f.widen))
            for side in [-0.75, 0.75] { eye(f, center: CGPoint(x: w / 2 + CGFloat(side) * d, y: h / 2), d: d, lid: UIColor(red: r * a, green: g * a, blue: b * a, alpha: 1)) }
            if f.zzz {
                let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: h * 0.22), .foregroundColor: UIColor.white.withAlphaComponent(CGFloat(1 - f.rise))]
                ("Zzz" as NSString).draw(at: CGPoint(x: w * 0.68, y: h * 0.3 - CGFloat(f.rise) * h * 0.2), withAttributes: attrs)
            }
        }
        if cfg.mascot, let m = mascot {
            let rect = CGRect(x: h * 0.12, y: h * 0.15, width: h * 0.7, height: h * 0.7)
            UIGraphicsGetCurrentContext()?.saveGState()
            UIBezierPath(ovalIn: rect).addClip()
            fill(m, in: rect)
            UIGraphicsGetCurrentContext()?.restoreGState()
        }
    }

    private static let clock: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    private func fill(_ img: UIImage, in rect: CGRect) {
        let s = max(rect.width / img.size.width, rect.height / img.size.height)
        let w = img.size.width * s, h = img.size.height * s
        UIGraphicsGetCurrentContext()?.saveGState()
        UIRectClip(rect)
        img.draw(in: CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h))
        UIGraphicsGetCurrentContext()?.restoreGState()
    }

    private func eye(_ f: EyeBrain.Frame, center c: CGPoint, d: CGFloat, lid: UIColor) {
        let rect = CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d)
        UIGraphicsGetCurrentContext()?.saveGState()
        UIBezierPath(ovalIn: rect).addClip()
        UIColor(eyeColors[cfg.eyeColor].1).setFill()
        UIRectFill(rect)
        UIColor.black.setFill()
        let pd = d * 0.42
        UIBezierPath(ovalIn: CGRect(x: c.x - pd / 2 + CGFloat(f.px) * d * 0.24, y: c.y - pd / 2 + CGFloat(f.py) * d * 0.24,
                                    width: pd, height: pd)).fill()
        lid.setFill()
        UIRectFill(CGRect(x: rect.minX, y: rect.minY, width: d, height: d * CGFloat(max(f.lid, f.blink))))
        UIGraphicsGetCurrentContext()?.restoreGState()
    }

    // Chạm vào nút của cửa sổ PiP cũng đánh thức đôi mắt
    func pictureInPictureController(_ c: AVPictureInPictureController, setPlaying playing: Bool) { EyeBrain.shared.touch() }
    func pictureInPictureControllerTimeRangeForPlayback(_ c: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }
    func pictureInPictureControllerIsPlaybackPaused(_ c: AVPictureInPictureController) -> Bool { false }
    func pictureInPictureController(_ c: AVPictureInPictureController, didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}
    func pictureInPictureController(_ c: AVPictureInPictureController, skipByInterval skipInterval: CMTime, completion completionHandler: @escaping () -> Void) {
        EyeBrain.shared.touch()
        completionHandler()
    }
}

// Khung hiển thị lớp video ngay trong app (PiP cần lớp này nằm trên màn hình)
final class LayerHost: UIView {
    override func layoutSubviews() {
        super.layoutSubviews()
        PipIsland.shared.layer.frame = bounds
    }
}

struct PipHost: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let v = LayerHost()
        v.layer.addSublayer(PipIsland.shared.layer)
        return v
    }
    func updateUIView(_ v: UIView, context: Context) {}
}
