import AVFoundation
import Vision
import CoreImage
import UIKit
import QuartzCore

enum BackgroundMode: String, CaseIterable, Identifiable {
    case green = "绿幕"
    case blur = "虚化"
    case mono = "黑白"
    case raw = "原画"
    var id: String { rawValue }
}

final class CameraEngine: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {

    @Published var frame: UIImage?
    @Published var fps: Double = 0
    @Published var procMs: Double = 0
    @Published var resolution: String = "—"
    @Published var authorized: Bool?
    @Published var status: String = "启动中"

    @Published var mode: BackgroundMode = .green

    private let session = AVCaptureSession()
    private let processQueue = DispatchQueue(label: "ane.process", qos: .userInitiated)
    private let ciContext = CIContext(options: [CIContextOption.useSoftwareRenderer: false,
                                              CIContextOption.cacheIntermediates: false])

    private var frameCount = 0
    private var lastFpsStamp = CACurrentMediaTime()
    private var lastProc: Double = 0
    private var isRunning = false
    private var orientation: CGImagePropertyOrientation = .up

    // 关键：Vision 的人体分割请求，accurate 模式会调度到 ANE
    private lazy var segmentRequest: VNGeneratePersonSegmentationRequest = {
        let r = VNGeneratePersonSegmentationRequest()
        r.qualityLevel = .accurate
        r.outputPixelFormat = kCVPixelFormatType_OneComponent8
        return r
    }()

    func start() {
        guard !isRunning else { return }
        AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
            DispatchQueue.main.async {
                self?.authorized = granted
                guard granted else {
                    self?.status = "没有相机权限"
                    return
                }
                self?.configure()
            }
        }
    }

    private func configure() {
        session.beginConfiguration()
        session.sessionPreset = .vga640x480

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            status = "找不到前置摄像头"
            session.commitConfiguration()
            return
        }
        session.addInput(input)

        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: processQueue)
        if session.canAddOutput(output) { session.addOutput(output) }

        // 竖屏 + 前置镜像
        if let conn = output.connection(with: .video) {
            if conn.isVideoMirroringSupported { conn.isVideoMirrored = true }
            if conn.isVideoOrientationSupported { conn.videoOrientation = .portrait }
        }

        session.commitConfiguration()

        isRunning = true
        DispatchQueue.main.async { self.status = "运行中" }
        DispatchQueue.global(qos: .userInitiated).async {
            self.session.startRunning()
        }
    }

    func stop() {
        guard isRunning else { return }
        session.stopRunning()
        isRunning = false
    }

    // MARK: - 逐帧处理
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let t0 = CACurrentMediaTime()

        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: orientation, options: [:])
        var maskBuffer: CVPixelBuffer?
        do {
            try handler.perform([segmentRequest])
            maskBuffer = (segmentRequest.results?.first as? VNPixelBufferObservation)?.pixelBuffer
        } catch {
            // 分割失败就用原画
        }

        let source = CIImage(cvPixelBuffer: pixelBuffer)
        let out: CIImage
        if let mask = maskBuffer, mode != .raw {
            out = composite(source: source, mask: mask)
        } else {
            out = source
        }

        guard let cg = ciContext.createCGImage(out, from: out.extent, format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB()) else { return }
        let image = UIImage(cgImage: cg)

        let elapsed = (CACurrentMediaTime() - t0) * 1000
        lastProc = lastProc == 0 ? elapsed : lastProc * 0.8 + elapsed * 0.2

        frameCount += 1
        let now = CACurrentMediaTime()
        var newFps: Double?
        if now - lastFpsStamp >= 1.0 {
            newFps = Double(frameCount) / (now - lastFpsStamp)
            frameCount = 0
            lastFpsStamp = now
        }

        let w = CVPixelBufferGetWidth(pixelBuffer)
        let h = CVPixelBufferGetHeight(pixelBuffer)

        DispatchQueue.main.async {
            self.frame = image
            self.procMs = self.lastProc
            if let f = newFps { self.fps = f }
            self.resolution = "\(w)×\(h)"
        }
    }

    // MARK: - 合成
    private func composite(source: CIImage, mask: CVPixelBuffer) -> CIImage {
        let ext = source.extent
        let maskCI = CIImage(cvPixelBuffer: mask)
        // 把人像 mask 缩放到画面尺寸
        let sx = ext.width / maskCI.extent.width
        let sy = ext.height / maskCI.extent.height
        let scaledMask = maskCI.transformed(by: CGAffineTransform(scaleX: sx, y: sy)).cropped(to: ext)

        let backdrop: CIImage
        switch mode {
        case .green:
            backdrop = CIImage(color: CIColor(red: 0.0, green: 0.9, blue: 0.25)).cropped(to: ext)
        case .blur:
            let blurred = source
                .clampedToExtent()
                .applyingGaussianBlur(sigma: 28)
                .cropped(to: ext)
            backdrop = blurred
        case .mono:
            let bw = source.applyingFilter("CIColorControls", parameters: [
                kCIInputSaturationKey: 0.0,
                kCIInputContrastKey: 1.15
            ])
            backdrop = bw
        case .raw:
            backdrop = source
        }

        let blend = CIFilter(name: "CIBlendWithMask", parameters: [
            kCIInputImageKey: source,
            kCIInputBackgroundImageKey: backdrop,
            kCIInputMaskImageKey: scaledMask
        ])
        return (blend?.outputImage ?? source).cropped(to: ext)
    }
}
