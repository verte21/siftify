import AppKit
import AVFoundation
import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import zlib

struct WindowTrafficLightsView: View {
    var body: some View {
        HStack(spacing: 8) {
            trafficDot(Color(red: 1.00, green: 0.373, blue: 0.341))
            trafficDot(Color(red: 0.996, green: 0.737, blue: 0.180))
            trafficDot(Color(red: 0.157, green: 0.784, blue: 0.251))
        }
    }

    private func trafficDot(_ color: Color) -> some View {
        Circle()
            .fill(color)
            .frame(width: 12, height: 12)
            .overlay(
                Circle()
                    .strokeBorder(Color.black.opacity(0.24), lineWidth: 0.5)
            )
    }
}

struct StudioFramedWindow<Content: View>: View {
    let windowWidth: CGFloat
    let windowHeight: CGFloat
    let marginX: CGFloat
    let marginY: CGFloat
    let trafficLightsOffset: CGPoint
    let opaqueStudioBackdrop: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack {
            if opaqueStudioBackdrop {
                ZStack {
                    Color(red: 0.027, green: 0.043, blue: 0.078)

                    RadialGradient(
                        colors: [
                            Color(red: 0.14, green: 0.42, blue: 0.88).opacity(0.26),
                            Color.clear
                        ],
                        center: .topLeading,
                        startRadius: 20,
                        endRadius: max(windowWidth, windowHeight) * 0.78
                    )

                    RadialGradient(
                        colors: [
                            Color(red: 0.10, green: 0.72, blue: 0.62).opacity(0.20),
                            Color.clear
                        ],
                        center: .bottomTrailing,
                        startRadius: 20,
                        endRadius: max(windowWidth, windowHeight) * 0.75
                    )
                }
            } else {
                Color.clear
            }

            ZStack(alignment: .topLeading) {
                Color(red: 0.035, green: 0.048, blue: 0.095)

                content()
                    .frame(width: windowWidth, height: windowHeight)

                WindowTrafficLightsView()
                    .padding(.leading, trafficLightsOffset.x)
                    .padding(.top, trafficLightsOffset.y)
                    .allowsHitTesting(false)
            }
            .frame(width: windowWidth, height: windowHeight)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.24),
                                Color.white.opacity(0.09),
                                Color.white.opacity(0.05)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1.0
                    )
            )
            .shadow(
                color: Color.black.opacity(opaqueStudioBackdrop ? 0.62 : 0.46),
                radius: opaqueStudioBackdrop ? 14 : 13,
                x: 0,
                y: opaqueStudioBackdrop ? 7 : 6
            )
            .padding(.horizontal, marginX)
            .padding(.vertical, marginY)
        }
        .frame(width: windowWidth + marginX * 2, height: windowHeight + marginY * 2)
        .environment(\.colorScheme, .dark)
    }
}

struct ProWorkbenchSnapshotView: View {
    @Bindable var store: TidyStore

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Color.clear
                        .frame(width: 62, height: 16)
                    Image(systemName: "sparkles.rectangle.stack.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                    Text("Siftify Pro")
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary.opacity(0.88))
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.top, 13)
                .padding(.bottom, 4)

                SidebarView(store: store)
            }
            .frame(width: 294)
            .background(Color(red: 0.095, green: 0.11, blue: 0.145))

            Divider()
                .opacity(0.55)

            MainCanvasView(store: store)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .preferredColorScheme(.dark)
    }
}

@MainActor
final class OffscreenStageRenderer {
    private let window: NSWindow
    private let hostingView: NSHostingView<AnyView>

    init(size: CGSize) {
        let rect = NSRect(x: 80, y: 80, width: size.width, height: size.height)
        let win = NSWindow(
            contentRect: rect,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        win.isOpaque = false
        win.backgroundColor = .clear
        win.hasShadow = false
        win.alphaValue = 0.0
        win.ignoresMouseEvents = true
        win.appearance = NSAppearance(named: .darkAqua)

        let host = NSHostingView(rootView: AnyView(EmptyView()))
        host.frame = NSRect(origin: .zero, size: size)
        host.appearance = NSAppearance(named: .darkAqua)
        win.contentView = host
        win.orderBack(nil)

        self.window = win
        self.hostingView = host
    }

    func updateRoot<V: View>(_ view: V, size: CGSize, settleSeconds: TimeInterval) {
        window.setContentSize(size)
        hostingView.frame = NSRect(origin: .zero, size: size)
        hostingView.rootView = AnyView(view)
        hostingView.needsLayout = true
        hostingView.layoutSubtreeIfNeeded()
        if settleSeconds > 0 {
            RunLoop.main.run(until: Date().addingTimeInterval(settleSeconds))
        }
        hostingView.layoutSubtreeIfNeeded()
    }

    func stepObservation(seconds: TimeInterval = 0.003) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        hostingView.needsLayout = true
        hostingView.layoutSubtreeIfNeeded()
    }

    func captureCGImage(scale: CGFloat, opaque: Bool) -> CGImage {
        let logicalSize = hostingView.bounds.size
        let pixelWidth = Int((logicalSize.width * scale).rounded())
        let pixelHeight = Int((logicalSize.height * scale).rounded())

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelWidth,
            pixelsHigh: pixelHeight,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            fatalError("Failed to allocate NSBitmapImageRep")
        }
        rep.size = logicalSize

        hostingView.cacheDisplay(in: hostingView.bounds, to: rep)
        guard let cgImage = rep.cgImage else {
            fatalError("Failed to extract CGImage from NSBitmapImageRep")
        }

        if !opaque {
            return cgImage
        }

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: nil,
                  width: pixelWidth,
                  height: pixelHeight,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              ) else {
            return cgImage
        }
        ctx.setFillColor(CGColor(red: 0.027, green: 0.043, blue: 0.078, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
        return ctx.makeImage() ?? cgImage
    }

    func close() {
        window.orderOut(nil)
    }
}

enum ImageAssetWriter {
    static func writePNG(_ image: CGImage, to url: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw NSError(domain: "MakeScreenshots", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not create PNG destination"])
        }
        let props: [CFString: Any] = [
            kCGImagePropertyDPIWidth: 144.0,
            kCGImagePropertyDPIHeight: 144.0
        ]
        CGImageDestinationAddImage(destination, image, props as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw NSError(domain: "MakeScreenshots", code: 2, userInfo: [NSLocalizedDescriptionKey: "Could not finalize PNG"])
        }
    }

    static func writeJPEG(_ image: CGImage, quality: Double = 0.86, to url: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw NSError(domain: "MakeScreenshots", code: 3, userInfo: [NSLocalizedDescriptionKey: "Could not create JPEG destination"])
        }
        let props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality,
            kCGImagePropertyDPIWidth: 144.0,
            kCGImagePropertyDPIHeight: 144.0
        ]
        CGImageDestinationAddImage(destination, image, props as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw NSError(domain: "MakeScreenshots", code: 4, userInfo: [NSLocalizedDescriptionKey: "Could not finalize JPEG"])
        }
    }

    static func writeAnimatedPNG(frames: [(image: CGImage, delaySeconds: Double)], to url: URL) throws {
        guard let first = frames.first else { return }
        let fullW = first.image.width
        let fullH = first.image.height
        let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

        func renderRGBA(_ img: CGImage, crop: CGRect, forceRGBA: Bool) -> (bytes: [UInt8], cgImage: CGImage) {
            let cw = Int(crop.width)
            let ch = Int(crop.height)
            var buf = [UInt8](repeating: 0, count: cw * ch * 4)
            let ctx = CGContext(
                data: &buf,
                width: cw,
                height: ch,
                bitsPerComponent: 8,
                bytesPerRow: cw * 4,
                space: srgb,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            let cropped = (crop.origin == .zero && cw == img.width && ch == img.height)
                ? img
                : img.cropping(to: crop)!
            ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: cw, height: ch))
            if forceRGBA && !buf.isEmpty {
                buf[3] = 254
            }
            return (buf, ctx.makeImage()!)
        }

        func encodeSinglePNG(_ image: CGImage) throws -> Data {
            let data = NSMutableData()
            guard let dst = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
                throw NSError(domain: "MakeScreenshots", code: 5, userInfo: [NSLocalizedDescriptionKey: "Could not create PNG data destination"])
            }
            CGImageDestinationAddImage(dst, image, nil)
            guard CGImageDestinationFinalize(dst) else {
                throw NSError(domain: "MakeScreenshots", code: 6, userInfo: [NSLocalizedDescriptionKey: "Could not finalize PNG chunk data"])
            }
            return data as Data
        }

        func parseChunks(_ png: Data) -> [(type: String, payload: Data)] {
            var list: [(String, Data)] = []
            var offset = 8
            while offset + 12 <= png.count {
                let len = Int(png[offset]) << 24 | Int(png[offset + 1]) << 16 | Int(png[offset + 2]) << 8 | Int(png[offset + 3])
                let type = String(decoding: png.subdata(in: (offset + 4)..<(offset + 8)), as: UTF8.self)
                let payload = png.subdata(in: (offset + 8)..<(offset + 8 + len))
                list.append((type, payload))
                offset += 12 + len
            }
            return list
        }

        func buildChunk(type: String, payload: Data) -> Data {
            var chunk = Data()
            var lenBE = UInt32(payload.count).bigEndian
            chunk.append(Data(bytes: &lenBE, count: 4))
            let typeBytes = Array(type.utf8)
            chunk.append(contentsOf: typeBytes)
            chunk.append(payload)
            var crcInput = Data(typeBytes)
            crcInput.append(payload)
            let crc = crcInput.withUnsafeBytes { ptr -> UInt32 in
                UInt32(zlib.crc32(0, ptr.bindMemory(to: Bytef.self).baseAddress, uInt(crcInput.count)))
            }
            var crcBE = crc.bigEndian
            chunk.append(Data(bytes: &crcBE, count: 4))
            return chunk
        }

        func putU32(_ d: inout Data, _ v: UInt32) {
            var b = v.bigEndian
            d.append(Data(bytes: &b, count: 4))
        }

        func putU16(_ d: inout Data, _ v: UInt16) {
            var b = v.bigEndian
            d.append(Data(bytes: &b, count: 2))
        }

        let fullRect = CGRect(x: 0, y: 0, width: fullW, height: fullH)
        let (firstBytes, firstCG) = renderRGBA(first.image, crop: fullRect, forceRGBA: true)
        let firstChunks = parseChunks(try encodeSinglePNG(firstCG))
        guard let ihdrPayload = firstChunks.first(where: { $0.type == "IHDR" })?.payload else {
            throw NSError(domain: "MakeScreenshots", code: 7, userInfo: [NSLocalizedDescriptionKey: "Missing IHDR"])
        }
        let expectedFormatTail = ihdrPayload.subdata(in: 8..<13)

        var apng = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        let headerTypes: Set<String> = ["IHDR", "sRGB", "gAMA", "cHRM", "iCCP"]
        for ch in firstChunks where headerTypes.contains(ch.type) {
            apng.append(buildChunk(type: ch.type, payload: ch.payload))
        }

        var actl = Data()
        putU32(&actl, UInt32(frames.count))
        putU32(&actl, 0)
        apng.append(buildChunk(type: "acTL", payload: actl))

        var seq: UInt32 = 0
        let delayMs0 = UInt16(clamping: Int((first.delaySeconds * 1000.0).rounded()))
        var fctl0 = Data()
        putU32(&fctl0, seq); seq += 1
        putU32(&fctl0, UInt32(fullW))
        putU32(&fctl0, UInt32(fullH))
        putU32(&fctl0, 0)
        putU32(&fctl0, 0)
        putU16(&fctl0, max(1, delayMs0))
        putU16(&fctl0, 1000)
        fctl0.append(0) // APNG_DISPOSE_OP_NONE
        fctl0.append(0) // APNG_BLEND_OP_SOURCE
        apng.append(buildChunk(type: "fcTL", payload: fctl0))

        for ch in firstChunks where ch.type == "IDAT" {
            apng.append(buildChunk(type: "IDAT", payload: ch.payload))
        }

        var prevBuf = firstBytes
        for idx in 1..<frames.count {
            let entry = frames[idx]
            let (curBuf, _) = renderRGBA(entry.image, crop: fullRect, forceRGBA: false)

            var minX = fullW, minY = fullH, maxX = -1, maxY = -1
            for y in 0..<fullH {
                let row = y * fullW * 4
                for x in 0..<fullW {
                    let p = row + x * 4
                    if curBuf[p] != prevBuf[p] || curBuf[p + 1] != prevBuf[p + 1] || curBuf[p + 2] != prevBuf[p + 2] {
                        if x < minX { minX = x }
                        if x > maxX { maxX = x }
                        if y < minY { minY = y }
                        if y > maxY { maxY = y }
                    }
                }
            }

            let cropRect = maxX >= minX
                ? CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
                : CGRect(x: 0, y: 0, width: 1, height: 1)

            let (_, subCG) = renderRGBA(entry.image, crop: cropRect, forceRGBA: true)
            let subChunks = parseChunks(try encodeSinglePNG(subCG))
            if let subIHDR = subChunks.first(where: { $0.type == "IHDR" })?.payload,
               subIHDR.subdata(in: 8..<13) != expectedFormatTail {
                throw NSError(domain: "MakeScreenshots", code: 8, userInfo: [NSLocalizedDescriptionKey: "APNG sub-frame IHDR mismatch"])
            }

            let delayMs = UInt16(clamping: Int((entry.delaySeconds * 1000.0).rounded()))
            var fctl = Data()
            putU32(&fctl, seq); seq += 1
            putU32(&fctl, UInt32(subCG.width))
            putU32(&fctl, UInt32(subCG.height))
            putU32(&fctl, UInt32(cropRect.origin.x))
            putU32(&fctl, UInt32(cropRect.origin.y))
            putU16(&fctl, max(1, delayMs))
            putU16(&fctl, 1000)
            fctl.append(0) // APNG_DISPOSE_OP_NONE
            fctl.append(0) // APNG_BLEND_OP_SOURCE
            apng.append(buildChunk(type: "fcTL", payload: fctl))

            var idatData = Data()
            for ch in subChunks where ch.type == "IDAT" {
                idatData.append(ch.payload)
            }
            var fdat = Data()
            putU32(&fdat, seq); seq += 1
            fdat.append(idatData)
            apng.append(buildChunk(type: "fdAT", payload: fdat))

            prevBuf = curBuf
        }

        apng.append(buildChunk(type: "IEND", payload: Data()))
        try apng.write(to: url, options: .atomic)
    }
}

final class HardwareMP4VideoWriter {
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    let width: Int
    let height: Int
    let fps: Int32
    private var frameIndex: Int64 = 0

    init(outputURL: URL, width: Int, height: Int, fps: Int32 = 60) throws {
        if FileManager.default.fileExists(atPath: outputURL.path) {
            try FileManager.default.removeItem(at: outputURL)
        }
        self.width = width
        self.height = height
        self.fps = fps

        let assetWriter = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
        assetWriter.shouldOptimizeForNetworkUse = true

        let compressionProps: [String: Any] = [
            AVVideoAverageBitRateKey: 2_400_000,
            AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            AVVideoMaxKeyFrameIntervalKey: Int(fps) * 2
        ]
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: compressionProps
        ]

        let writerInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        writerInput.expectsMediaDataInRealTime = false

        let pixelAttributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ]
        let bufferAdaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: writerInput,
            sourcePixelBufferAttributes: pixelAttributes
        )

        guard assetWriter.canAdd(writerInput) else {
            throw NSError(domain: "MakeScreenshots", code: 10, userInfo: [NSLocalizedDescriptionKey: "Cannot add AVAssetWriterInput"])
        }
        assetWriter.add(writerInput)

        guard assetWriter.startWriting() else {
            throw assetWriter.error ?? NSError(domain: "MakeScreenshots", code: 11, userInfo: [NSLocalizedDescriptionKey: "AVAssetWriter failed to start"])
        }
        assetWriter.startSession(atSourceTime: .zero)

        self.writer = assetWriter
        self.input = writerInput
        self.adaptor = bufferAdaptor
    }

    func appendFrame(_ drawBlock: (CGContext, CGSize) -> Void) throws {
        while !input.isReadyForMoreMediaData {
            Thread.sleep(forTimeInterval: 0.002)
        }

        guard let pool = adaptor.pixelBufferPool else {
            throw NSError(domain: "MakeScreenshots", code: 12, userInfo: [NSLocalizedDescriptionKey: "Missing pixelBufferPool"])
        }

        var maybeBuffer: CVPixelBuffer?
        let status = CVPixelBufferPoolCreatePixelBuffer(nil, pool, &maybeBuffer)
        guard status == kCVReturnSuccess, let pixelBuffer = maybeBuffer else {
            throw NSError(domain: "MakeScreenshots", code: 13, userInfo: [NSLocalizedDescriptionKey: "CVPixelBuffer allocation failed (\(status))"])
        }

        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else {
            throw NSError(domain: "MakeScreenshots", code: 14, userInfo: [NSLocalizedDescriptionKey: "Missing CVPixelBuffer base address"])
        }

        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

        guard let ctx = CGContext(
            data: baseAddress,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            throw NSError(domain: "MakeScreenshots", code: 15, userInfo: [NSLocalizedDescriptionKey: "Could not create CGContext for CVPixelBuffer"])
        }

        ctx.interpolationQuality = .high
        drawBlock(ctx, CGSize(width: width, height: height))

        let presentationTime = CMTime(value: frameIndex, timescale: fps)
        guard adaptor.append(pixelBuffer, withPresentationTime: presentationTime) else {
            throw writer.error ?? NSError(domain: "MakeScreenshots", code: 16, userInfo: [NSLocalizedDescriptionKey: "Failed appending frame \(frameIndex)"])
        }
        frameIndex += 1
    }

    func finish() throws {
        input.markAsFinished()
        let semaphore = DispatchSemaphore(value: 0)
        writer.finishWriting {
            semaphore.signal()
        }
        semaphore.wait()
        if writer.status != .completed {
            throw writer.error ?? NSError(domain: "MakeScreenshots", code: 17, userInfo: [NSLocalizedDescriptionKey: "AVAssetWriter finished with status \(writer.status.rawValue)"])
        }
    }
}

enum CursorOverlayPainter {
    static func cubicEaseInOut(_ t: CGFloat) -> CGFloat {
        let clamped = min(1.0, max(0.0, t))
        return clamped < 0.5
            ? 4.0 * clamped * clamped * clamped
            : 1.0 - pow(-2.0 * clamped + 2.0, 3.0) / 2.0
    }

    static func interpolatePoint(from start: CGPoint, to end: CGPoint, progress: CGFloat) -> CGPoint {
        let eased = cubicEaseInOut(progress)
        return CGPoint(
            x: start.x + (end.x - start.x) * eased,
            y: start.y + (end.y - start.y) * eased
        )
    }

    static func drawClickRipple(
        in ctx: CGContext,
        canvasSize: CGSize,
        logicalScale: CGFloat,
        pointFromTop: CGPoint,
        progress: CGFloat,
        accentColor: CGColor
    ) {
        guard progress > 0.0 && progress < 1.0 else { return }
        let cx = pointFromTop.x * logicalScale
        let cy = canvasSize.height - pointFromTop.y * logicalScale
        let radius = (8.0 + 30.0 * cubicEaseInOut(progress)) * logicalScale
        let alpha = (1.0 - progress) * 0.72

        ctx.saveGState()
        ctx.setStrokeColor(accentColor.copy(alpha: alpha) ?? accentColor)
        ctx.setLineWidth(2.4 * logicalScale)
        ctx.strokeEllipse(in: CGRect(x: cx - radius, y: cy - radius, width: radius * 2, height: radius * 2))
        ctx.restoreGState()
    }

    static func drawMacPointer(
        in ctx: CGContext,
        canvasSize: CGSize,
        logicalScale: CGFloat,
        pointFromTop: CGPoint,
        pressScale: CGFloat = 1.0,
        opacity: CGFloat = 1.0
    ) {
        guard opacity > 0.01 else { return }
        let tipX = pointFromTop.x * logicalScale
        let tipY = canvasSize.height - pointFromTop.y * logicalScale
        let s = logicalScale * 1.18 * pressScale

        let arrowPoints: [CGPoint] = [
            CGPoint(x: 0, y: 0),
            CGPoint(x: 0, y: -18.5 * s),
            CGPoint(x: 4.3 * s, y: -14.3 * s),
            CGPoint(x: 7.4 * s, y: -21.2 * s),
            CGPoint(x: 10.1 * s, y: -19.9 * s),
            CGPoint(x: 7.0 * s, y: -13.1 * s),
            CGPoint(x: 12.8 * s, y: -13.1 * s)
        ]

        let path = CGMutablePath()
        path.move(to: CGPoint(x: tipX + arrowPoints[0].x, y: tipY + arrowPoints[0].y))
        for pt in arrowPoints.dropFirst() {
            path.addLine(to: CGPoint(x: tipX + pt.x, y: tipY + pt.y))
        }
        path.closeSubpath()

        ctx.saveGState()
        ctx.setAlpha(opacity)
        ctx.setShadow(
            offset: CGSize(width: 0, height: -2.2 * logicalScale),
            blur: 5.5 * logicalScale,
            color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.55)
        )
        ctx.addPath(path)
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fillPath()

        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        ctx.addPath(path)
        ctx.setStrokeColor(CGColor(red: 0.06, green: 0.08, blue: 0.12, alpha: 0.92))
        ctx.setLineWidth(1.25 * logicalScale)
        ctx.setLineJoin(.round)
        ctx.strokePath()
        ctx.restoreGState()
    }
}

enum SampleDatasetBuilder {
    static func createExtraSampleFiles(in downloadsDir: URL) throws {
        let receiptURL = downloadsDir.appendingPathComponent("Stripe_Receipt_2026_11.pdf")
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        if let consumer = CGDataConsumer(url: receiptURL as CFURL),
           let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) {
            ctx.beginPDFPage(nil)
            ctx.endPDFPage()
            ctx.closePDF()
        }

        let screenshotURL = downloadsDir.appendingPathComponent("Simulator_Screenshot_Error_502.png")
        if let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 800,
            pixelsHigh: 480,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .calibratedRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ), let png = rep.representation(using: .png, properties: [:]) {
            try png.write(to: screenshotURL)
        }
    }

    static func buildCuratedScanItems(in downloadsDir: URL) -> [ScanItem] {
        func fileSize(_ name: String, fallback: Int64) -> Int64 {
            let p = downloadsDir.appendingPathComponent(name).path
            if let attrs = try? FileManager.default.attributesOfItem(atPath: p),
               let sz = attrs[.size] as? Int64, sz > 2048 {
                return sz
            }
            return fallback
        }

        func path(_ name: String) -> String {
            downloadsDir.appendingPathComponent(name).path
        }

        return [
            ScanItem(
                xray: FileXRayData(
                    path: path("2610.04821v1.pdf"),
                    filename: "2610.04821v1.pdf",
                    ext: "pdf",
                    sizeBytes: fileSize("2610.04821v1.pdf", fallback: 1_482_910),
                    uti: "com.adobe.pdf",
                    downloadedFrom: ["https://arxiv.org/pdf/2610.04821v1.pdf"],
                    spotlightTitle: "Calibrated Single-Pass Decision Readouts Under Quantized KV Prefixes",
                    authors: ["M. Chen", "A. Rivera"],
                    subject: "Selective Classification & Calibration",
                    pageCount: 14,
                    durationSeconds: nil,
                    dimensions: nil,
                    captureDevice: nil,
                    isScreenCapture: nil,
                    ocrLineCount: nil,
                    textCoveragePercent: nil,
                    faceCount: nil,
                    hasBarcodeOrQR: false,
                    imageLayoutKind: nil,
                    visionTags: [],
                    archiveEntries: [],
                    extractionMethod: "pdfkit_text",
                    textPreview: "Calibrated Single-Pass Decision Readouts Under Quantized KV Prefixes\nAbstract — Autoregressive decoding incurs O(T) memory-bandwidth reads per decision. We evaluate temperature-calibrated log-probability readouts across 12 benchmarks and demonstrate selective risk-controlled deferral under distribution shift.\nKeywords: calibration, selective classification, transformer inference, arXiv preprint."
                ),
                topKey: "documents_notes",
                topConfidence: 0.94,
                topProbabilities: [
                    "documents_notes": 0.94,
                    "code_configs": 0.03,
                    "invoices_finance": 0.02,
                    "screenshots_ui": 0.01
                ],
                subKey: "papers_books",
                subConfidence: 0.91,
                subProbabilities: [
                    "papers_books": 0.91,
                    "manuals_guides": 0.05,
                    "notes": 0.03,
                    "decks_sheets": 0.01
                ],
                elapsedMs: 92
            ),
            ScanItem(
                xray: FileXRayData(
                    path: path("attachment_04.pdf"),
                    filename: "attachment_04.pdf",
                    ext: "pdf",
                    sizeBytes: fileSize("attachment_04.pdf", fallback: 318_440),
                    uti: "com.adobe.pdf",
                    downloadedFrom: ["https://mail.google.com/mail/u/0/"],
                    spotlightTitle: "Boarding Pass — UA 901 SFO to LHR",
                    authors: [],
                    subject: nil,
                    pageCount: 1,
                    durationSeconds: nil,
                    dimensions: nil,
                    captureDevice: nil,
                    isScreenCapture: nil,
                    ocrLineCount: nil,
                    textCoveragePercent: nil,
                    faceCount: nil,
                    hasBarcodeOrQR: true,
                    imageLayoutKind: nil,
                    visionTags: [],
                    archiveEntries: [],
                    extractionMethod: "pdfkit_text",
                    textPreview: "BOARDING PASS & E-TICKET ITINERARY — BOOKING REF: K9X4MP\nPassenger: RIVERA / ALEX\nFlight UA 901 SFO -> LHR · Departure 19:25 · Gate G9 · Seat 14A"
                ),
                topKey: "documents_notes",
                topConfidence: 0.92,
                topProbabilities: [
                    "documents_notes": 0.92,
                    "invoices_finance": 0.05,
                    "media_photos": 0.02,
                    "screenshots_ui": 0.01
                ],
                subKey: "tickets_travel",
                subConfidence: 0.95,
                subProbabilities: [
                    "tickets_travel": 0.95,
                    "contracts_official": 0.03,
                    "notes": 0.02
                ],
                elapsedMs: 86
            ),
            ScanItem(
                xray: FileXRayData(
                    path: path("document_final_v3.docx"),
                    filename: "document_final_v3.docx",
                    ext: "docx",
                    sizeBytes: fileSize("document_final_v3.docx", fallback: 84_210),
                    uti: "org.openxmlformats.wordprocessingml.document",
                    downloadedFrom: [],
                    spotlightTitle: "Alex Rivera — Staff Systems Engineer",
                    authors: ["Alex Rivera"],
                    subject: nil,
                    pageCount: 2,
                    durationSeconds: nil,
                    dimensions: nil,
                    captureDevice: nil,
                    isScreenCapture: nil,
                    ocrLineCount: nil,
                    textCoveragePercent: nil,
                    faceCount: nil,
                    hasBarcodeOrQR: nil,
                    imageLayoutKind: nil,
                    visionTags: [],
                    archiveEntries: [],
                    extractionMethod: "office_textutil",
                    textPreview: "ALEX RIVERA — Staff Systems Engineer\nSan Francisco, CA | github.com/arivera\nPrincipal Infrastructure Engineer, Horizon Cloud (2022–Present)"
                ),
                topKey: "documents_notes",
                topConfidence: 0.89,
                topProbabilities: [
                    "documents_notes": 0.89,
                    "code_configs": 0.06,
                    "invoices_finance": 0.03,
                    "media_photos": 0.02
                ],
                subKey: "career_resumes",
                subConfidence: 0.93,
                subProbabilities: [
                    "career_resumes": 0.93,
                    "contracts_official": 0.04,
                    "notes": 0.03
                ],
                elapsedMs: 98
            ),
            ScanItem(
                xray: FileXRayData(
                    path: path("scan_02.pdf"),
                    filename: "scan_02.pdf",
                    ext: "pdf",
                    sizeBytes: fileSize("scan_02.pdf", fallback: 642_800),
                    uti: "com.adobe.pdf",
                    downloadedFrom: [],
                    spotlightTitle: nil,
                    authors: [],
                    subject: nil,
                    pageCount: 3,
                    durationSeconds: nil,
                    dimensions: nil,
                    captureDevice: nil,
                    isScreenCapture: nil,
                    ocrLineCount: 24,
                    textCoveragePercent: 48,
                    faceCount: nil,
                    hasBarcodeOrQR: false,
                    imageLayoutKind: nil,
                    visionTags: [],
                    archiveEntries: [],
                    extractionMethod: "pdf_vision_ocr",
                    textPreview: "APARTMENT LEASE RENEWAL & TENANT HANDBOOK (2026-2027)\nSection 1: Quiet Hours, Building Access, and Maintenance Requests."
                ),
                topKey: "documents_notes",
                topConfidence: 0.86,
                topProbabilities: [
                    "documents_notes": 0.86,
                    "invoices_finance": 0.09,
                    "screenshots_ui": 0.03,
                    "media_photos": 0.02
                ],
                subKey: "contracts_official",
                subConfidence: 0.88,
                subProbabilities: [
                    "contracts_official": 0.88,
                    "manuals_guides": 0.07,
                    "notes": 0.05
                ],
                elapsedMs: 114
            ),
            ScanItem(
                xray: FileXRayData(
                    path: path("IMG_9042.png"),
                    filename: "IMG_9042.png",
                    ext: "png",
                    sizeBytes: fileSize("IMG_9042.png", fallback: 412_600),
                    uti: "public.png",
                    downloadedFrom: [],
                    spotlightTitle: nil,
                    authors: [],
                    subject: nil,
                    pageCount: nil,
                    durationSeconds: nil,
                    dimensions: "1170x2532",
                    captureDevice: nil,
                    isScreenCapture: false,
                    ocrLineCount: 14,
                    textCoveragePercent: 44,
                    faceCount: 0,
                    hasBarcodeOrQR: false,
                    imageLayoutKind: "dense_document_text",
                    visionTags: ["document (0.91)", "text (0.88)"],
                    archiveEntries: [],
                    extractionMethod: "apple_vision_ocr",
                    textPreview: "INVOICE & PAYMENT RECEIPT #INV-2026-8841\nBilled To: Acme Studio LLC · Cloudflare Pro Plan Subscription — $25.00 USD Paid via Visa *4242"
                ),
                topKey: "invoices_finance",
                topConfidence: 0.95,
                topProbabilities: [
                    "invoices_finance": 0.95,
                    "documents_notes": 0.03,
                    "screenshots_ui": 0.01,
                    "media_photos": 0.01
                ],
                subKey: nil,
                subConfidence: nil,
                subProbabilities: [:],
                elapsedMs: 96
            ),
            ScanItem(
                xray: FileXRayData(
                    path: path("Stripe_Receipt_2026_11.pdf"),
                    filename: "Stripe_Receipt_2026_11.pdf",
                    ext: "pdf",
                    sizeBytes: fileSize("Stripe_Receipt_2026_11.pdf", fallback: 194_300),
                    uti: "com.adobe.pdf",
                    downloadedFrom: ["https://dashboard.stripe.com/invoices"],
                    spotlightTitle: "Receipt #2948-0192 — Paid",
                    authors: ["Stripe"],
                    subject: nil,
                    pageCount: 1,
                    durationSeconds: nil,
                    dimensions: nil,
                    captureDevice: nil,
                    isScreenCapture: nil,
                    ocrLineCount: nil,
                    textCoveragePercent: nil,
                    faceCount: nil,
                    hasBarcodeOrQR: false,
                    imageLayoutKind: nil,
                    visionTags: [],
                    archiveEntries: [],
                    extractionMethod: "pdfkit_text",
                    textPreview: "Receipt from Linear Orbit Inc. — Receipt #2948-0192 · Amount Paid $48.00 USD · November 2026"
                ),
                topKey: "invoices_finance",
                topConfidence: 0.96,
                topProbabilities: [
                    "invoices_finance": 0.96,
                    "documents_notes": 0.03,
                    "code_configs": 0.01
                ],
                subKey: nil,
                subConfidence: nil,
                subProbabilities: [:],
                elapsedMs: 79
            ),
            ScanItem(
                xray: FileXRayData(
                    path: path("CleanShot 2026-11-03 at 22.14.08.png"),
                    filename: "CleanShot 2026-11-03 at 22.14.08.png",
                    ext: "png",
                    sizeBytes: fileSize("CleanShot 2026-11-03 at 22.14.08.png", fallback: 528_900),
                    uti: "public.png",
                    downloadedFrom: ["https://betafpv.com/products/matrix-1s-brushless-flight-controller"],
                    spotlightTitle: nil,
                    authors: [],
                    subject: nil,
                    pageCount: nil,
                    durationSeconds: nil,
                    dimensions: "1920x1080",
                    captureDevice: nil,
                    isScreenCapture: true,
                    ocrLineCount: 11,
                    textCoveragePercent: 36,
                    faceCount: 0,
                    hasBarcodeOrQR: false,
                    imageLayoutKind: "diagram_or_ui_text",
                    visionTags: ["diagram (0.86)", "circuit (0.79)"],
                    archiveEntries: [],
                    extractionMethod: "apple_vision_ocr",
                    textPreview: "BETAFPV Matrix 1S Brushless Flight Controller — 5IN1 AIO Wiring & Pinout Diagram · Bluejay 48kHz DShot300 · ELRS 2.4G"
                ),
                topKey: "fpv_hobby",
                topConfidence: 0.91,
                topProbabilities: [
                    "fpv_hobby": 0.91,
                    "screenshots_ui": 0.06,
                    "documents_notes": 0.02,
                    "3d_prints": 0.01
                ],
                subKey: nil,
                subConfidence: nil,
                subProbabilities: [:],
                elapsedMs: 102
            ),
            ScanItem(
                xray: FileXRayData(
                    path: path("BTFL_cli_20261103.txt"),
                    filename: "BTFL_cli_20261103.txt",
                    ext: "txt",
                    sizeBytes: fileSize("BTFL_cli_20261103.txt", fallback: 18_420),
                    uti: "public.plain-text",
                    downloadedFrom: [],
                    spotlightTitle: nil,
                    authors: [],
                    subject: nil,
                    pageCount: nil,
                    durationSeconds: nil,
                    dimensions: nil,
                    captureDevice: nil,
                    isScreenCapture: nil,
                    ocrLineCount: nil,
                    textCoveragePercent: nil,
                    faceCount: nil,
                    hasBarcodeOrQR: nil,
                    imageLayoutKind: nil,
                    visionTags: [],
                    archiveEntries: [],
                    extractionMethod: "utf8_text",
                    textPreview: "# Betaflight / STM32F411 (S411) 4.5.1 · board_name BETAFPVF411 · set craft_name = Air65_Freestyle · set dshot_bidir = ON"
                ),
                topKey: "fpv_hobby",
                topConfidence: 0.96,
                topProbabilities: [
                    "fpv_hobby": 0.96,
                    "code_configs": 0.03,
                    "documents_notes": 0.01
                ],
                subKey: nil,
                subConfidence: nil,
                subProbabilities: [:],
                elapsedMs: 74
            ),
            ScanItem(
                xray: FileXRayData(
                    path: path("download (4).stl"),
                    filename: "download (4).stl",
                    ext: "stl",
                    sizeBytes: fileSize("download (4).stl", fallback: 2_840_120),
                    uti: "public.standard-tesselated-geometry-format",
                    downloadedFrom: ["https://www.printables.com/model/991204-lightweight-tpu-canopy-mount-stl"],
                    spotlightTitle: nil,
                    authors: [],
                    subject: nil,
                    pageCount: nil,
                    durationSeconds: nil,
                    dimensions: nil,
                    captureDevice: nil,
                    isScreenCapture: nil,
                    ocrLineCount: nil,
                    textCoveragePercent: nil,
                    faceCount: nil,
                    hasBarcodeOrQR: nil,
                    imageLayoutKind: nil,
                    visionTags: [],
                    archiveEntries: [],
                    extractionMethod: "stage0_container",
                    textPreview: nil
                ),
                topKey: "3d_prints",
                topConfidence: 1.0,
                topProbabilities: ["3d_prints": 1.0],
                subKey: nil,
                subConfidence: nil,
                subProbabilities: [:],
                elapsedMs: 1
            ),
            ScanItem(
                xray: FileXRayData(
                    path: path("Raycast_v1.88.2_universal.dmg"),
                    filename: "Raycast_v1.88.2_universal.dmg",
                    ext: "dmg",
                    sizeBytes: fileSize("Raycast_v1.88.2_universal.dmg", fallback: 58_420_000),
                    uti: "com.apple.disk-image-udif",
                    downloadedFrom: ["https://releases.raycast.com/download"],
                    spotlightTitle: nil,
                    authors: [],
                    subject: nil,
                    pageCount: nil,
                    durationSeconds: nil,
                    dimensions: nil,
                    captureDevice: nil,
                    isScreenCapture: nil,
                    ocrLineCount: nil,
                    textCoveragePercent: nil,
                    faceCount: nil,
                    hasBarcodeOrQR: nil,
                    imageLayoutKind: nil,
                    visionTags: [],
                    archiveEntries: [],
                    extractionMethod: "stage0_container",
                    textPreview: nil
                ),
                topKey: "installers_archives",
                topConfidence: 1.0,
                topProbabilities: ["installers_archives": 1.0],
                subKey: nil,
                subConfidence: nil,
                subProbabilities: [:],
                elapsedMs: 1
            ),
            ScanItem(
                xray: FileXRayData(
                    path: path("Simulator_Screenshot_Error_502.png"),
                    filename: "Simulator_Screenshot_Error_502.png",
                    ext: "png",
                    sizeBytes: fileSize("Simulator_Screenshot_Error_502.png", fallback: 286_400),
                    uti: "public.png",
                    downloadedFrom: [],
                    spotlightTitle: nil,
                    authors: [],
                    subject: nil,
                    pageCount: nil,
                    durationSeconds: nil,
                    dimensions: "1512x982",
                    captureDevice: nil,
                    isScreenCapture: true,
                    ocrLineCount: 8,
                    textCoveragePercent: 28,
                    faceCount: 0,
                    hasBarcodeOrQR: false,
                    imageLayoutKind: "diagram_or_ui_text",
                    visionTags: ["screenshot (0.94)"],
                    archiveEntries: [],
                    extractionMethod: "apple_vision_ocr",
                    textPreview: "502 Bad Gateway · upstream connect error or disconnect/reset before headers · localhost:3000/api/trpc"
                ),
                topKey: "screenshots_ui",
                topConfidence: 0.88,
                topProbabilities: [
                    "screenshots_ui": 0.88,
                    "code_configs": 0.08,
                    "documents_notes": 0.03,
                    "media_photos": 0.01
                ],
                subKey: nil,
                subConfidence: nil,
                subProbabilities: [:],
                elapsedMs: 84
            ),
            ScanItem(
                xray: FileXRayData(
                    path: path("misc_untitled.txt"),
                    filename: "misc_untitled.txt",
                    ext: "txt",
                    sizeBytes: fileSize("misc_untitled.txt", fallback: 128),
                    uti: "public.plain-text",
                    downloadedFrom: [],
                    spotlightTitle: nil,
                    authors: [],
                    subject: nil,
                    pageCount: nil,
                    durationSeconds: nil,
                    dimensions: nil,
                    captureDevice: nil,
                    isScreenCapture: nil,
                    ocrLineCount: nil,
                    textCoveragePercent: nil,
                    faceCount: nil,
                    hasBarcodeOrQR: nil,
                    imageLayoutKind: nil,
                    visionTags: [],
                    archiveEntries: [],
                    extractionMethod: "utf8_text",
                    textPreview: "maybe check tuesday?? idk"
                ),
                topKey: "documents_notes",
                topConfidence: 0.34,
                topProbabilities: [
                    "documents_notes": 0.34,
                    "code_configs": 0.26,
                    "invoices_finance": 0.21,
                    "fpv_hobby": 0.19
                ],
                subKey: "notes",
                subConfidence: 0.41,
                subProbabilities: [
                    "notes": 0.41,
                    "manuals_guides": 0.32,
                    "contracts_official": 0.27
                ],
                elapsedMs: 68
            )
        ]
    }
}

@main
enum MakeScreenshotsApp {
    @MainActor
    static func main() throws {
        let homePath = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        guard homePath.contains("siftify-shot-home") else {
            fputs("Refusing to run outside isolated temporary HOME (got \(homePath)). Use scripts/make-screenshots.sh.\n", stderr)
            exit(1)
        }

        guard CommandLine.arguments.count >= 2 else {
            fputs("Usage: MakeScreenshots <output-dir>\n", stderr)
            exit(1)
        }

        let outputDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

        let staleGif = outputDir.appendingPathComponent("siftify-demo.gif")
        if FileManager.default.fileExists(atPath: staleGif.path) {
            try? FileManager.default.removeItem(at: staleGif)
        }

        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.appearance = NSAppearance(named: .darkAqua)

        let homeURL = URL(fileURLWithPath: homePath, isDirectory: true)
        let downloadsURL = homeURL.appendingPathComponent("Downloads", isDirectory: true)
        let taxesURL = homeURL.appendingPathComponent("Documents/Taxes", isDirectory: true)
        let printsURL = homeURL.appendingPathComponent("3D Printing", isDirectory: true)
        try FileManager.default.createDirectory(at: downloadsURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: taxesURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: printsURL, withIntermediateDirectories: true)

        try SampleDatasetBuilder.createExtraSampleFiles(in: downloadsURL)

        let repoRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        let cleanConfigData = try Data(contentsOf: repoRoot.appendingPathComponent("siftify.config.json"))
        var baseConfig = try JSONDecoder().decode(TidyConfig.self, from: cleanConfigData)
        baseConfig.folders["invoices_finance"]?.targetPath = "~/Documents/Taxes"
        baseConfig.folders["3d_prints"]?.targetPath = "~/3D Printing"

        let allItems = SampleDatasetBuilder.buildCuratedScanItems(in: downloadsURL)

        let store = FlowStore()
        store.shutdown()
        let fakeModelURL = homeURL.appendingPathComponent("Library/Application Support/Siftify/models/basal-2.0-mini-Q8_0.gguf")
        store.modelState = .installed(fileURL: fakeModelURL, sizeBytes: 1_825_361_100)
        store.engineOnline = true
        store.isStartingEngine = false
        store.config = baseConfig
        store.carefulness = .balanced
        store.performanceMode = .balanced
        store.scanScope = .all
        store.targetFolderURL = downloadsURL
        store.totalTopLevelFilesInFolder = allItems.count
        store.lastUndoBatch = nil
        store.toastMessage = nil

        // 1. Static Retina PNG Screenshots (1992 x 1824 @2x)
        let pngWindowWidth: CGFloat = 940
        let pngWindowHeight: CGFloat = 856
        let pngMargin: CGFloat = 28
        let pngCanvasSize = CGSize(width: pngWindowWidth + pngMargin * 2, height: pngWindowHeight + pngMargin * 2)
        let pngRenderer = OffscreenStageRenderer(size: pngCanvasSize)

        func makePNGFlowFrame() -> StudioFramedWindow<FlowMainView> {
            StudioFramedWindow(
                windowWidth: pngWindowWidth,
                windowHeight: pngWindowHeight,
                marginX: pngMargin,
                marginY: pngMargin,
                trafficLightsOffset: CGPoint(x: 20, y: 20),
                opaqueStudioBackdrop: false
            ) {
                FlowMainView(store: store)
            }
        }

        store.stage = .pickFolder
        store.items = []
        store.inspectorTarget = nil
        store.showCustomizeSheet = false
        store.totalTopLevelFilesInFolder = allItems.count
        pngRenderer.updateRoot(makePNGFlowFrame(), size: pngCanvasSize, settleSeconds: 0.45)
        try ImageAssetWriter.writePNG(
            pngRenderer.captureCGImage(scale: 2.0, opaque: false),
            to: outputDir.appendingPathComponent("siftify-home.png")
        )

        store.stage = .review
        store.items = allItems
        pngRenderer.updateRoot(makePNGFlowFrame(), size: pngCanvasSize, settleSeconds: 0.95)
        try ImageAssetWriter.writePNG(
            pngRenderer.captureCGImage(scale: 2.0, opaque: false),
            to: outputDir.appendingPathComponent("siftify-glass.png")
        )

        store.inspectorTarget = .group("documents_notes")
        pngRenderer.updateRoot(makePNGFlowFrame(), size: pngCanvasSize, settleSeconds: 0.45)
        try ImageAssetWriter.writePNG(
            pngRenderer.captureCGImage(scale: 2.0, opaque: false),
            to: outputDir.appendingPathComponent("siftify-inspector.png")
        )

        store.inspectorTarget = nil
        store.customizePane = .list
        store.showCustomizeSheet = true
        pngRenderer.updateRoot(makePNGFlowFrame(), size: pngCanvasSize, settleSeconds: 0.45)
        try ImageAssetWriter.writePNG(
            pngRenderer.captureCGImage(scale: 2.0, opaque: false),
            to: outputDir.appendingPathComponent("siftify-customize.png")
        )
        store.showCustomizeSheet = false
        pngRenderer.close()

        // 2. 60fps Hardware-Encoded H.264 MP4 Walkthrough (1536 x 1344 = 96x16 by 84x16 @ 1.5x)
        let videoWindowWidth: CGFloat = 960
        let videoWindowHeight: CGFloat = 856
        let videoMarginX: CGFloat = 32
        let videoMarginY: CGFloat = 20
        let videoLogicalSize = CGSize(
            width: videoWindowWidth + videoMarginX * 2,
            height: videoWindowHeight + videoMarginY * 2
        )
        let videoScale: CGFloat = 1.5
        let videoPixelWidth = Int((videoLogicalSize.width * videoScale).rounded())
        let videoPixelHeight = Int((videoLogicalSize.height * videoScale).rounded())

        let videoRenderer = OffscreenStageRenderer(size: videoLogicalSize)
        func makeVideoFlowFrame() -> StudioFramedWindow<FlowMainView> {
            StudioFramedWindow(
                windowWidth: videoWindowWidth,
                windowHeight: videoWindowHeight,
                marginX: videoMarginX,
                marginY: videoMarginY,
                trafficLightsOffset: CGPoint(x: 20, y: 20),
                opaqueStudioBackdrop: true
            ) {
                FlowMainView(store: store)
            }
        }

        // Capture crisp base snapshots for Home, Review, Inspector, and Completed
        store.lastUndoBatch = nil
        store.isScanning = false
        store.smoothScanProgressOverride = nil
        store.stage = .pickFolder
        store.items = []
        store.inspectorTarget = nil
        store.totalTopLevelFilesInFolder = allItems.count
        videoRenderer.updateRoot(makeVideoFlowFrame(), size: videoLogicalSize, settleSeconds: 0.35)
        let homeCG = videoRenderer.captureCGImage(scale: videoScale, opaque: true)

        store.stage = .review
        store.items = allItems
        videoRenderer.updateRoot(makeVideoFlowFrame(), size: videoLogicalSize, settleSeconds: 0.95)
        let reviewCG = videoRenderer.captureCGImage(scale: videoScale, opaque: true)

        store.inspectorTarget = .group("documents_notes")
        videoRenderer.stepObservation(seconds: 0.25)
        let inspectorCG = videoRenderer.captureCGImage(scale: videoScale, opaque: true)
        store.inspectorTarget = nil

        let completionFolders: [OrganizedFolderCount] = [
            OrganizedFolderCount(relPath: "~/Documents/Taxes", tagKey: "invoices_finance", count: 2, folderURL: taxesURL),
            OrganizedFolderCount(relPath: "Documents/Papers & Books", tagKey: "documents_notes", count: 1, folderURL: downloadsURL),
            OrganizedFolderCount(relPath: "Documents/Tickets & Travel", tagKey: "documents_notes", count: 1, folderURL: downloadsURL),
            OrganizedFolderCount(relPath: "Documents/Career & Resumes", tagKey: "documents_notes", count: 1, folderURL: downloadsURL),
            OrganizedFolderCount(relPath: "Documents/Contracts & Official", tagKey: "documents_notes", count: 1, folderURL: downloadsURL),
            OrganizedFolderCount(relPath: "FPV & Betaflight", tagKey: "fpv_hobby", count: 2, folderURL: downloadsURL),
            OrganizedFolderCount(relPath: "~/3D Printing", tagKey: "3d_prints", count: 1, folderURL: printsURL),
            OrganizedFolderCount(relPath: "Installers & Archives", tagKey: "installers_archives", count: 1, folderURL: downloadsURL),
            OrganizedFolderCount(relPath: "Screenshots & Snips", tagKey: "screenshots_ui", count: 1, folderURL: downloadsURL)
        ]
        let fakeMoves = (0..<11).map { idx in
            MoveRecord(
                from: downloadsURL.appendingPathComponent("file_\(idx)").path,
                to: downloadsURL.appendingPathComponent("sorted/file_\(idx)").path,
                folderKey: "documents_notes",
                folderPath: "Documents",
                confidence: 0.92
            )
        }
        store.lastUndoBatch = UndoBatch(
            timestamp: "2026-11-28T12:00:00Z",
            targetDir: downloadsURL.path,
            moves: fakeMoves
        )
        store.stage = .completed(
            CompletionSummary(
                movedCount: 11,
                untouchedCount: 1,
                rootFolderName: "Downloads",
                rootFolderURL: downloadsURL,
                folders: completionFolders,
                sampleMovedPaths: [
                    downloadsURL.appendingPathComponent("2610.04821v1.pdf").path,
                    downloadsURL.appendingPathComponent("IMG_9042.png").path,
                    downloadsURL.appendingPathComponent("document_final_v3.docx").path,
                    downloadsURL.appendingPathComponent("download (4).stl").path,
                    downloadsURL.appendingPathComponent("Raycast_v1.88.2_universal.dmg").path
                ]
            )
        )
        func scaleCGImage(_ source: CGImage, to size: CGSize) -> CGImage {
            let w = Int(size.width.rounded())
            let h = Int(size.height.rounded())
            let space = CGColorSpace(name: CGColorSpace.sRGB)!
            let ctx = CGContext(
                data: nil,
                width: w,
                height: h,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: space,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            )!
            ctx.interpolationQuality = .high
            ctx.draw(source, in: CGRect(x: 0, y: 0, width: w, height: h))
            return ctx.makeImage()!
        }

        let apngScale: CGFloat = 0.75 // 768 x 672 crisp delta-compressed 24-bit APNG (<10MB GitHub limit)
        let apngTargetSize = CGSize(width: videoLogicalSize.width * apngScale, height: videoLogicalSize.height * apngScale)
        let celebrationVideoFramesTotal = 120 // 2.00s @ 60fps of Chaos->Order file tuck + Liquid Glass ripple
        var celebrationVideoFrames: [CGImage] = []
        celebrationVideoFrames.reserveCapacity(celebrationVideoFramesTotal)
        var apngCelebrationFrames: [CGImage] = []
        apngCelebrationFrames.reserveCapacity(14)

        store.celebrationElapsedOverride = 0.02
        videoRenderer.stepObservation(seconds: 0.12)

        for i in 0..<celebrationVideoFramesTotal {
            let elapsed = 0.02 + (Double(i) / 60.0)
            store.celebrationElapsedOverride = elapsed
            videoRenderer.stepObservation(seconds: 0.001)
            let frameCG = videoRenderer.captureCGImage(scale: videoScale, opaque: true)
            celebrationVideoFrames.append(frameCG)
            if i == 62 {
                try ImageAssetWriter.writePNG(
                    frameCG,
                    to: outputDir.appendingPathComponent("siftify-sorted.png")
                )
            }
            if i < 66 && i % 6 == 0 {
                apngCelebrationFrames.append(scaleCGImage(frameCG, to: apngTargetSize))
            }
        }
        store.celebrationElapsedOverride = 2.60
        videoRenderer.stepObservation(seconds: 0.02)
        let completedSettledVideoCG = videoRenderer.captureCGImage(scale: videoScale, opaque: true)
        let apngCompletedSettledCG = scaleCGImage(completedSettledVideoCG, to: apngTargetSize)
        store.celebrationElapsedOverride = nil

        // Render true 60fps continuous orbital scanning frames
        store.lastUndoBatch = nil
        store.stage = .scanning
        store.isScanning = true
        store.scanProgressTotal = allItems.count
        store.scanProgressCurrent = 1
        store.smoothScanProgressOverride = 0.04
        store.items = Array(allItems.prefix(1))
        store.currentScanningFilename = allItems[0].xray.filename
        store.currentScanningClue = allItems[0].xray.friendlyClueDescription
        store.currentScanningPath = allItems[0].xray.path
        videoRenderer.stepObservation(seconds: 0.20)

        let scanFramesTotal = 126 // 2.10s @ 60fps
        var scanningCGFrames: [CGImage] = []
        scanningCGFrames.reserveCapacity(scanFramesTotal)
        var apngScanningFrames: [CGImage] = []
        apngScanningFrames.reserveCapacity(42)

        for i in 0..<scanFramesTotal {
            let linear = Double(i) / Double(max(1, scanFramesTotal - 1))
            let eased = Double(CursorOverlayPainter.cubicEaseInOut(CGFloat(linear)))
            let frac = 0.05 + 0.95 * eased
            let completedCount = min(allItems.count, max(1, Int((frac * Double(allItems.count)).rounded())))
            let activeIdx = min(allItems.count - 1, completedCount - 1)
            let activeItem = allItems[activeIdx]

            store.smoothScanProgressOverride = frac
            if store.scanProgressCurrent != completedCount {
                store.scanProgressCurrent = completedCount
                store.items = Array(allItems.prefix(completedCount))
                store.currentScanningFilename = activeItem.xray.filename
                store.currentScanningClue = activeItem.xray.friendlyClueDescription
                store.currentScanningPath = activeItem.xray.path
            }
            videoRenderer.stepObservation(seconds: 0.001)
            let scanCG = videoRenderer.captureCGImage(scale: videoScale, opaque: true)
            scanningCGFrames.append(scanCG)
            if i % 3 == 0 {
                apngScanningFrames.append(scaleCGImage(scanCG, to: apngTargetSize))
            }
        }
        store.smoothScanProgressOverride = nil

        let apngHomeCG = scaleCGImage(homeCG, to: apngTargetSize)
        let apngReviewCG = scaleCGImage(reviewCG, to: apngTargetSize)
        let apngInspectorCG = scaleCGImage(inspectorCG, to: apngTargetSize)
        videoRenderer.close()

        let tempMP4URL = homeURL.appendingPathComponent("siftify-demo.mp4")
        let mp4URL = outputDir.appendingPathComponent("siftify-demo.mp4")
        let mp4Writer = try HardwareMP4VideoWriter(
            outputURL: tempMP4URL,
            width: videoPixelWidth,
            height: videoPixelHeight,
            fps: 60
        )

        let fullRect = CGRect(x: 0, y: 0, width: videoPixelWidth, height: videoPixelHeight)
        let cyanRipple = CGColor(red: 0.24, green: 0.86, blue: 0.94, alpha: 1.0)
        let indigoRipple = CGColor(red: 0.44, green: 0.56, blue: 0.98, alpha: 1.0)
        let emeraldRipple = CGColor(red: 0.16, green: 0.88, blue: 0.62, alpha: 1.0)

        let cursorStart = CGPoint(x: 690, y: 560)
        let siftButtonPos = CGPoint(x: 512, y: 712)
        let documentsCardPos = CGPoint(x: 286, y: 232)
        let inspectorDonePos = CGPoint(x: 780, y: 680)
        let organizeButtonPos = CGPoint(x: 850, y: 826)

        if let posterSpace = CGColorSpace(name: CGColorSpace.sRGB),
           let posterCtx = CGContext(
               data: nil,
               width: videoPixelWidth,
               height: videoPixelHeight,
               bitsPerComponent: 8,
               bytesPerRow: 0,
               space: posterSpace,
               bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
           ) {
            let posterSize = CGSize(width: videoPixelWidth, height: videoPixelHeight)
            posterCtx.draw(homeCG, in: fullRect)
            CursorOverlayPainter.drawMacPointer(
                in: posterCtx,
                canvasSize: posterSize,
                logicalScale: videoScale,
                pointFromTop: cursorStart
            )
            if let posterCG = posterCtx.makeImage() {
                try ImageAssetWriter.writeJPEG(
                    posterCG,
                    quality: 0.86,
                    to: outputDir.appendingPathComponent("siftify-poster.jpg")
                )
            }
        }

        func drawBlended(_ a: CGImage, _ b: CGImage, progress: CGFloat, in ctx: CGContext) {
            let t = CursorOverlayPainter.cubicEaseInOut(progress)
            ctx.draw(a, in: fullRect)
            if t > 0.001 {
                ctx.saveGState()
                ctx.setAlpha(t)
                ctx.draw(b, in: fullRect)
                ctx.restoreGState()
            }
        }

        // Segment 1: Home + smooth cursor glide & click on "Sift & Preview" (96 frames = 1.60s)
        for f in 0..<96 {
            let moveProgress = CGFloat(f - 12) / 54.0
            let cursorPos = CursorOverlayPainter.interpolatePoint(from: cursorStart, to: siftButtonPos, progress: moveProgress)
            let clickDelta = f - 72
            let pressScale: CGFloat = (0..<8).contains(clickDelta) ? 0.88 : 1.0
            let rippleProgress = CGFloat(clickDelta) / 22.0

            try mp4Writer.appendFrame { ctx, size in
                ctx.draw(homeCG, in: fullRect)
                CursorOverlayPainter.drawClickRipple(
                    in: ctx,
                    canvasSize: size,
                    logicalScale: videoScale,
                    pointFromTop: siftButtonPos,
                    progress: rippleProgress,
                    accentColor: cyanRipple
                )
                CursorOverlayPainter.drawMacPointer(
                    in: ctx,
                    canvasSize: size,
                    logicalScale: videoScale,
                    pointFromTop: cursorPos,
                    pressScale: pressScale
                )
            }
        }

        // Transition 1 -> 2: Home -> Scanning (18 frames = 0.30s)
        for f in 0..<18 {
            let p = CGFloat(f + 1) / 18.0
            try mp4Writer.appendFrame { ctx, size in
                drawBlended(homeCG, scanningCGFrames[0], progress: p, in: ctx)
                CursorOverlayPainter.drawMacPointer(
                    in: ctx,
                    canvasSize: size,
                    logicalScale: videoScale,
                    pointFromTop: siftButtonPos,
                    opacity: 1.0 - p
                )
            }
        }

        // Segment 2: 60fps Live Orbital Scanning (126 frames = 2.10s)
        for scanFrame in scanningCGFrames {
            try mp4Writer.appendFrame { ctx, _ in
                ctx.draw(scanFrame, in: fullRect)
            }
        }

        // Transition 2 -> 3: Scanning -> Review (20 frames = 0.33s)
        let lastScanCG = scanningCGFrames.last!
        for f in 0..<20 {
            let p = CGFloat(f + 1) / 20.0
            try mp4Writer.appendFrame { ctx, _ in
                drawBlended(lastScanCG, reviewCG, progress: p, in: ctx)
            }
        }

        // Segment 3: Folder Stacks Review + glide to "Documents" stack & click (120 frames = 2.00s)
        for f in 0..<120 {
            let cursorOpacity = min(1.0, max(0.0, CGFloat(f - 18) / 14.0))
            let moveProgress = CGFloat(f - 24) / 62.0
            let cursorPos = CursorOverlayPainter.interpolatePoint(from: siftButtonPos, to: documentsCardPos, progress: moveProgress)
            let clickDelta = f - 96
            let pressScale: CGFloat = (0..<8).contains(clickDelta) ? 0.88 : 1.0
            let rippleProgress = CGFloat(clickDelta) / 22.0

            try mp4Writer.appendFrame { ctx, size in
                ctx.draw(reviewCG, in: fullRect)
                CursorOverlayPainter.drawClickRipple(
                    in: ctx,
                    canvasSize: size,
                    logicalScale: videoScale,
                    pointFromTop: documentsCardPos,
                    progress: rippleProgress,
                    accentColor: indigoRipple
                )
                CursorOverlayPainter.drawMacPointer(
                    in: ctx,
                    canvasSize: size,
                    logicalScale: videoScale,
                    pointFromTop: cursorPos,
                    pressScale: pressScale,
                    opacity: cursorOpacity
                )
            }
        }

        // Transition 3 -> 4: Review -> Stack Inspector (16 frames = 0.27s)
        for f in 0..<16 {
            let p = CGFloat(f + 1) / 16.0
            try mp4Writer.appendFrame { ctx, size in
                drawBlended(reviewCG, inspectorCG, progress: p, in: ctx)
                CursorOverlayPainter.drawMacPointer(
                    in: ctx,
                    canvasSize: size,
                    logicalScale: videoScale,
                    pointFromTop: documentsCardPos
                )
            }
        }

        // Segment 4: Stack Inspector + glide to "Done" & click (108 frames = 1.80s)
        for f in 0..<108 {
            let moveProgress = CGFloat(f - 24) / 52.0
            let cursorPos = CursorOverlayPainter.interpolatePoint(from: documentsCardPos, to: inspectorDonePos, progress: moveProgress)
            let clickDelta = f - 84
            let pressScale: CGFloat = (0..<8).contains(clickDelta) ? 0.88 : 1.0
            let rippleProgress = CGFloat(clickDelta) / 22.0

            try mp4Writer.appendFrame { ctx, size in
                ctx.draw(inspectorCG, in: fullRect)
                CursorOverlayPainter.drawClickRipple(
                    in: ctx,
                    canvasSize: size,
                    logicalScale: videoScale,
                    pointFromTop: inspectorDonePos,
                    progress: rippleProgress,
                    accentColor: indigoRipple
                )
                CursorOverlayPainter.drawMacPointer(
                    in: ctx,
                    canvasSize: size,
                    logicalScale: videoScale,
                    pointFromTop: cursorPos,
                    pressScale: pressScale
                )
            }
        }

        // Transition 4 -> 5: Stack Inspector -> Review (14 frames = 0.23s)
        for f in 0..<14 {
            let p = CGFloat(f + 1) / 14.0
            try mp4Writer.appendFrame { ctx, size in
                drawBlended(inspectorCG, reviewCG, progress: p, in: ctx)
                CursorOverlayPainter.drawMacPointer(
                    in: ctx,
                    canvasSize: size,
                    logicalScale: videoScale,
                    pointFromTop: inspectorDonePos
                )
            }
        }

        // Segment 5: Glide to "Organize 11 Files" & click (54 frames = 0.90s)
        for f in 0..<54 {
            let moveProgress = CGFloat(f) / 30.0
            let cursorPos = CursorOverlayPainter.interpolatePoint(from: inspectorDonePos, to: organizeButtonPos, progress: moveProgress)
            let clickDelta = f - 34
            let pressScale: CGFloat = (0..<8).contains(clickDelta) ? 0.88 : 1.0
            let rippleProgress = CGFloat(clickDelta) / 19.0

            try mp4Writer.appendFrame { ctx, size in
                ctx.draw(reviewCG, in: fullRect)
                CursorOverlayPainter.drawClickRipple(
                    in: ctx,
                    canvasSize: size,
                    logicalScale: videoScale,
                    pointFromTop: organizeButtonPos,
                    progress: rippleProgress,
                    accentColor: emeraldRipple
                )
                CursorOverlayPainter.drawMacPointer(
                    in: ctx,
                    canvasSize: size,
                    logicalScale: videoScale,
                    pointFromTop: cursorPos,
                    pressScale: pressScale
                )
            }
        }

        // Transition 5 -> 6: Quick snap into live Completed Celebration burst (10 frames = 0.17s)
        for f in 0..<10 {
            let p = CGFloat(f + 1) / 10.0
            try mp4Writer.appendFrame { ctx, size in
                drawBlended(reviewCG, celebrationVideoFrames[0], progress: p, in: ctx)
                CursorOverlayPainter.drawMacPointer(
                    in: ctx,
                    canvasSize: size,
                    logicalScale: videoScale,
                    pointFromTop: organizeButtonPos,
                    opacity: 1.0 - p
                )
            }
        }

        // Segment 6: 60fps Joyful Confetti, Shockwave & Cascading Folder Chips (132 frames = 2.20s) + brief settled hold (24 frames = 0.40s)
        for celFrame in celebrationVideoFrames {
            try mp4Writer.appendFrame { ctx, _ in
                ctx.draw(celFrame, in: fullRect)
            }
        }
        let finalCelebrationCG = celebrationVideoFrames.last ?? completedSettledVideoCG
        for _ in 0..<24 {
            try mp4Writer.appendFrame { ctx, _ in
                ctx.draw(finalCelebrationCG, in: fullRect)
            }
        }

        // Transition 6 -> 1: Seamless loop back to Home (22 frames = 0.37s)
        for f in 0..<22 {
            let p = CGFloat(f + 1) / 22.0
            try mp4Writer.appendFrame { ctx, size in
                drawBlended(finalCelebrationCG, homeCG, progress: p, in: ctx)
                CursorOverlayPainter.drawMacPointer(
                    in: ctx,
                    canvasSize: size,
                    logicalScale: videoScale,
                    pointFromTop: cursorStart,
                    opacity: p
                )
            }
        }

        try mp4Writer.finish()
        if FileManager.default.fileExists(atPath: mp4URL.path) {
            try FileManager.default.removeItem(at: mp4URL)
        }
        try FileManager.default.copyItem(at: tempMP4URL, to: mp4URL)

        // 2b. Delta-Compressed 24-bit True-Color APNG for GitHub & VS Code README.md
        let apngPixelWidth = Int((videoLogicalSize.width * apngScale).rounded())
        let apngPixelHeight = Int((videoLogicalSize.height * apngScale).rounded())
        let apngFullRect = CGRect(x: 0, y: 0, width: apngPixelWidth, height: apngPixelHeight)
        let apngSize = CGSize(width: apngPixelWidth, height: apngPixelHeight)
        let apngSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let apngDt = 1.0 / 30.0
        var apngFrames: [(image: CGImage, delaySeconds: Double)] = []

        func makeAPNGComposite(_ draw: (CGContext) -> Void) -> CGImage {
            let ctx = CGContext(
                data: nil,
                width: apngPixelWidth,
                height: apngPixelHeight,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: apngSpace,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            )!
            ctx.interpolationQuality = .high
            draw(ctx)
            return ctx.makeImage()!
        }

        // Home: hold 0.35s, then 30fps cursor glide + click on "Sift & Preview"
        apngFrames.append((
            makeAPNGComposite { ctx in
                ctx.draw(apngHomeCG, in: apngFullRect)
                CursorOverlayPainter.drawMacPointer(in: ctx, canvasSize: apngSize, logicalScale: apngScale, pointFromTop: cursorStart)
            },
            0.35
        ))
        for f in 0..<38 {
            let moveProgress = CGFloat(f) / 26.0
            let pos = CursorOverlayPainter.interpolatePoint(from: cursorStart, to: siftButtonPos, progress: moveProgress)
            let clickDelta = f - 28
            let press: CGFloat = (0..<4).contains(clickDelta) ? 0.88 : 1.0
            let ripple = CGFloat(clickDelta) / 9.0
            apngFrames.append((
                makeAPNGComposite { ctx in
                    ctx.draw(apngHomeCG, in: apngFullRect)
                    CursorOverlayPainter.drawClickRipple(in: ctx, canvasSize: apngSize, logicalScale: apngScale, pointFromTop: siftButtonPos, progress: ripple, accentColor: cyanRipple)
                    CursorOverlayPainter.drawMacPointer(in: ctx, canvasSize: apngSize, logicalScale: apngScale, pointFromTop: pos, pressScale: press)
                },
                apngDt
            ))
        }

        // Live Orbital Scanning (42 smooth frames @ 20fps = 2.1s)
        for scanImg in apngScanningFrames {
            apngFrames.append((scanImg, 0.05))
        }

        // Review: hold 0.55s, then 30fps cursor glide + click on "Documents" stack
        apngFrames.append((apngReviewCG, 0.55))
        for f in 0..<38 {
            let moveProgress = CGFloat(f) / 26.0
            let pos = CursorOverlayPainter.interpolatePoint(from: siftButtonPos, to: documentsCardPos, progress: moveProgress)
            let clickDelta = f - 28
            let press: CGFloat = (0..<4).contains(clickDelta) ? 0.88 : 1.0
            let ripple = CGFloat(clickDelta) / 9.0
            apngFrames.append((
                makeAPNGComposite { ctx in
                    ctx.draw(apngReviewCG, in: apngFullRect)
                    CursorOverlayPainter.drawClickRipple(in: ctx, canvasSize: apngSize, logicalScale: apngScale, pointFromTop: documentsCardPos, progress: ripple, accentColor: indigoRipple)
                    CursorOverlayPainter.drawMacPointer(in: ctx, canvasSize: apngSize, logicalScale: apngScale, pointFromTop: pos, pressScale: press)
                },
                apngDt
            ))
        }

        // Stack Inspector: hold 0.65s, then 30fps cursor glide + click "Done"
        apngFrames.append((
            makeAPNGComposite { ctx in
                ctx.draw(apngInspectorCG, in: apngFullRect)
                CursorOverlayPainter.drawMacPointer(in: ctx, canvasSize: apngSize, logicalScale: apngScale, pointFromTop: documentsCardPos)
            },
            0.65
        ))
        for f in 0..<34 {
            let moveProgress = CGFloat(f) / 22.0
            let pos = CursorOverlayPainter.interpolatePoint(from: documentsCardPos, to: inspectorDonePos, progress: moveProgress)
            let clickDelta = f - 24
            let press: CGFloat = (0..<4).contains(clickDelta) ? 0.88 : 1.0
            let ripple = CGFloat(clickDelta) / 9.0
            apngFrames.append((
                makeAPNGComposite { ctx in
                    ctx.draw(apngInspectorCG, in: apngFullRect)
                    CursorOverlayPainter.drawClickRipple(in: ctx, canvasSize: apngSize, logicalScale: apngScale, pointFromTop: inspectorDonePos, progress: ripple, accentColor: indigoRipple)
                    CursorOverlayPainter.drawMacPointer(in: ctx, canvasSize: apngSize, logicalScale: apngScale, pointFromTop: pos, pressScale: press)
                },
                apngDt
            ))
        }

        // Quick 30fps glide to "Organize 11 Files" & click
        for f in 0..<26 {
            let moveProgress = CGFloat(f) / 15.0
            let pos = CursorOverlayPainter.interpolatePoint(from: inspectorDonePos, to: organizeButtonPos, progress: moveProgress)
            let clickDelta = f - 17
            let press: CGFloat = (0..<4).contains(clickDelta) ? 0.88 : 1.0
            let ripple = CGFloat(clickDelta) / 8.0
            apngFrames.append((
                makeAPNGComposite { ctx in
                    ctx.draw(apngReviewCG, in: apngFullRect)
                    CursorOverlayPainter.drawClickRipple(in: ctx, canvasSize: apngSize, logicalScale: apngScale, pointFromTop: organizeButtonPos, progress: ripple, accentColor: emeraldRipple)
                    CursorOverlayPainter.drawMacPointer(in: ctx, canvasSize: apngSize, logicalScale: apngScale, pointFromTop: pos, pressScale: press)
                },
                apngDt
            ))
        }

        // Completed Chaos->Order file tuck + Liquid Glass ripple + settled hold
        for celImg in apngCelebrationFrames {
            apngFrames.append((celImg, 1.0 / 15.0))
        }
        apngFrames.append((apngCompletedSettledCG, 1.35))

        try ImageAssetWriter.writeAnimatedPNG(
            frames: apngFrames,
            to: outputDir.appendingPathComponent("siftify-walkthrough.png")
        )

        // 3. Siftify Pro Workbench Screenshot (2552 x 1592 @2x)
        let proStore = TidyStore()
        proStore.shutdown()
        var proConfig = try JSONDecoder().decode(TidyConfig.self, from: cleanConfigData)
        proConfig.folders["invoices_finance"]?.targetPath = "~/Documents/Taxes"
        proConfig.folders["3d_prints"]?.targetPath = "~/3D Printing"
        proStore.config = proConfig
        proStore.modelState = .installed(fileURL: fakeModelURL, sizeBytes: 1_825_361_100)
        proStore.engineOnline = true
        proStore.isStartingEngine = false
        proStore.targetFolderURL = downloadsURL
        proStore.totalTopLevelFilesInFolder = allItems.count
        proStore.scanScope = .all
        proStore.wrongCost = 2.2
        proStore.expandedTagKeys = ["documents_notes"]
        proStore.items = allItems
        proStore.selectedItemID = allItems.first?.id

        let proWindowWidth: CGFloat = 1220
        let proWindowHeight: CGFloat = 740
        let proCanvasSize = CGSize(width: proWindowWidth + pngMargin * 2, height: proWindowHeight + pngMargin * 2)
        let proRenderer = OffscreenStageRenderer(size: proCanvasSize)

        let proFrame = StudioFramedWindow(
            windowWidth: proWindowWidth,
            windowHeight: proWindowHeight,
            marginX: pngMargin,
            marginY: pngMargin,
            trafficLightsOffset: CGPoint(x: 16, y: 15),
            opaqueStudioBackdrop: false
        ) {
            ProWorkbenchSnapshotView(store: proStore)
        }

        proRenderer.updateRoot(proFrame, size: proCanvasSize, settleSeconds: 0.55)
        try ImageAssetWriter.writePNG(
            proRenderer.captureCGImage(scale: 2.0, opaque: false),
            to: outputDir.appendingPathComponent("siftify-pro.png")
        )
        proRenderer.close()

        print("Rendered Retina PNGs and 60fps MP4 walkthrough to \(outputDir.path)")
    }
}
