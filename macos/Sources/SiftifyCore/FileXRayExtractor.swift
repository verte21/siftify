import AppKit
import CoreServices
import Darwin
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import Vision

enum FileXRayExtractor {
    private static let textExtensions: Set<String> = [
        "txt", "md", "markdown", "json", "jsonl", "ini", "cfg", "conf",
        "csv", "tsv", "log", "srt", "xml", "html", "htm", "cli", "diff", "patch",
        "tex", "bib"
    ]

    private static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "heic", "heif", "webp", "tiff", "tif", "bmp", "gif"
    ]

    private static let legacyTextutilExtensions: Set<String> = [
        "doc", "rtf", "odt", "wordml"
    ]

    private static let iworkExtensions: Set<String> = [
        "pages", "key", "numbers"
    ]

    private static let videoExtensions: Set<String> = [
        "mp4", "mov", "mkv", "webm", "avi", "m4v", "mts", "m2ts", "3gp", "flv", "wmv"
    ]

    private static let directExtractorExtensions: Set<String> = {
        var all = textExtensions
        all.formUnion(imageExtensions)
        all.formUnion(legacyTextutilExtensions)
        all.formUnion(videoExtensions)
        all.formUnion(["pdf", "docx", "pptx", "xlsx", "epub", "eml", "zip"])
        return all
    }()

    private static let isScreenCaptureKey: CFString = "kMDItemIsScreenCapture" as CFString

    private static let spotlightMetadataAndTextKeys: [CFString] = [
        kMDItemWhereFroms,
        kMDItemTitle,
        kMDItemAuthors,
        kMDItemSubject,
        kMDItemNumberOfPages,
        kMDItemDurationSeconds,
        kMDItemPixelWidth,
        kMDItemPixelHeight,
        kMDItemAcquisitionMake,
        kMDItemAcquisitionModel,
        isScreenCaptureKey,
        kMDItemTextContent
    ]

    private static let markupStripRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "<[^>]+>",
        options: []
    )

    private static let rfc2047WordRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "=\\?([^?]+)\\?([BbQq])\\?([^?]*)\\?=",
        options: []
    )

    private static let visionConcurrencyGate = DispatchSemaphore(value: 2)
    private static let regexCacheLock = NSLock()
    private static var compiledRegexCache: [String: NSRegularExpression] = [:]

    static func inspect(path: String) -> FileXRayData {
        autoreleasepool {
            inspectImpl(path: path)
        }
    }

    static func readWhereFromsXattr(path: String) -> [String] {
        readXattrStrings(path: path, name: "com.apple.metadata:kMDItemWhereFroms")
    }

    private static func cachedRegex(_ pattern: String) -> NSRegularExpression? {
        regexCacheLock.lock()
        if let existing = compiledRegexCache[pattern] {
            regexCacheLock.unlock()
            return existing
        }
        regexCacheLock.unlock()

        guard let created = try? NSRegularExpression(
            pattern: pattern,
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        ) else {
            return nil
        }

        regexCacheLock.lock()
        compiledRegexCache[pattern] = created
        regexCacheLock.unlock()
        return created
    }

    private static func truncateClean(_ s: String, maxChars: Int = 2200) -> String {
        let collapsed = s
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        if collapsed.count <= maxChars { return collapsed }
        return String(collapsed.prefix(maxChars)) + "…"
    }

    private static func runCommandCapture(executable: String, arguments: [String], maxBytes: Int = 98_304) -> Data? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            let data = try? pipe.fileHandleForReading.read(upToCount: maxBytes)
            try? pipe.fileHandleForReading.close()
            if proc.isRunning {
                proc.terminate()
            }
            proc.waitUntilExit()
            return data
        } catch {
            return nil
        }
    }

    private static func decodeXMLEntities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        return s
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
    }

    private static func stripMarkupTags(_ raw: String) -> String {
        let noStyleOrScript = raw
            .replacingOccurrences(of: "<style[^>]*>[\\s\\S]*?</style>", with: " ", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "<script[^>]*>[\\s\\S]*?</script>", with: " ", options: [.regularExpression, .caseInsensitive])

        let withBreaks = noStyleOrScript
            .replacingOccurrences(of: "</p>", with: "\n")
            .replacingOccurrences(of: "</div>", with: "\n")
            .replacingOccurrences(of: "</li>", with: "\n")
            .replacingOccurrences(of: "</h1>", with: "\n")
            .replacingOccurrences(of: "</h2>", with: "\n")
            .replacingOccurrences(of: "</h3>", with: "\n")
            .replacingOccurrences(of: "<br>", with: "\n")
            .replacingOccurrences(of: "<br/>", with: "\n")
            .replacingOccurrences(of: "</a:p>", with: "\n")
            .replacingOccurrences(of: "</w:p>", with: "\n")
            .replacingOccurrences(of: "</w:tr>", with: "\n")
            .replacingOccurrences(of: "</w:tc>", with: "\t")
            .replacingOccurrences(of: "<w:br/>", with: "\n")
            .replacingOccurrences(of: "<w:cr/>", with: "\n")

        let stripped: String
        if let rx = markupStripRegex {
            let ns = withBreaks as NSString
            stripped = rx.stringByReplacingMatches(
                in: withBreaks,
                options: [],
                range: NSRange(location: 0, length: ns.length),
                withTemplate: " "
            )
        } else {
            stripped = withBreaks.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        }
        return decodeXMLEntities(stripped)
    }

    private static func regexCaptures(_ text: String, pattern: String, maxMatches: Int = 80) -> [String] {
        guard let rx = cachedRegex(pattern) else {
            return []
        }
        let ns = text as NSString
        let matches = rx.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length))
        var out: [String] = []
        for m in matches.prefix(maxMatches) {
            if m.numberOfRanges > 1 {
                let r = m.range(at: 1)
                if r.location != NSNotFound {
                    let val = stripMarkupTags(ns.substring(with: r)).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !val.isEmpty { out.append(val) }
                }
            }
        }
        return out
    }

    private static func readXattrData(path: String, name: String) -> Data? {
        let size = getxattr(path, name, nil, 0, 0, 0)
        guard size > 0, size <= 65_536 else { return nil }
        var buffer = Data(count: size)
        let read = buffer.withUnsafeMutableBytes { ptr in
            getxattr(path, name, ptr.baseAddress, size, 0, 0)
        }
        return read > 0 ? buffer : nil
    }

    private static func readXattrStrings(path: String, name: String) -> [String] {
        guard let buffer = readXattrData(path: path, name: name),
              let plist = try? PropertyListSerialization.propertyList(from: buffer, options: [], format: nil) else {
            return []
        }
        if let arr = plist as? [String] { return arr.filter { !$0.isEmpty } }
        if let str = plist as? String, !str.isEmpty { return [str] }
        return []
    }

    private static func readXattrBool(path: String, name: String) -> Bool? {
        guard let buffer = readXattrData(path: path, name: name),
              let plist = try? PropertyListSerialization.propertyList(from: buffer, options: [], format: nil) else {
            return nil
        }
        if let flag = plist as? Bool { return flag }
        if let num = plist as? NSNumber { return num.boolValue }
        return nil
    }

    private struct ImageCaptureMetadata {
        let captureDevice: String?
        let isScreenCapture: Bool?
        let widthPx: Int?
        let heightPx: Int?
    }

    private static func formatCameraName(make rawMake: String?, model rawModel: String?) -> String? {
        let cleanMake = rawMake?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanModel = rawModel?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let make = cleanMake, !make.isEmpty, let model = cleanModel, !model.isEmpty {
            if model.lowercased().hasPrefix(make.lowercased()) {
                return model
            }
            return "\(make) \(model)"
        }
        if let model = cleanModel, !model.isEmpty { return model }
        if let make = cleanMake, !make.isEmpty { return make }
        return nil
    }

    private static func extractImageCaptureMetadata(
        from imageSource: CGImageSource,
        spotlightMake: String?,
        spotlightModel: String?,
        xattrScreenCapture: Bool?
    ) -> ImageCaptureMetadata {
        let properties = (CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [CFString: Any]) ?? [:]
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let gps = properties[kCGImagePropertyGPSDictionary] as? [CFString: Any]

        let widthPx = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue
        let heightPx = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue

        let cameraName = formatCameraName(
            make: (tiff?[kCGImagePropertyTIFFMake] as? String) ?? spotlightMake,
            model: (tiff?[kCGImagePropertyTIFFModel] as? String) ?? spotlightModel
        )

        var opticalExposureParts: [String] = []
        if let fNumber = (exif?[kCGImagePropertyExifFNumber] as? NSNumber)?.doubleValue, fNumber > 0 {
            opticalExposureParts.append(String(format: "f/%.1f", fNumber))
        }
        if let focalLength = (exif?[kCGImagePropertyExifFocalLength] as? NSNumber)?.doubleValue, focalLength > 0 {
            opticalExposureParts.append(String(format: "%.1fmm", focalLength))
        }
        if let isoValues = exif?[kCGImagePropertyExifISOSpeedRatings] as? [NSNumber],
           let firstIso = isoValues.first?.intValue, firstIso > 0 {
            opticalExposureParts.append("ISO \(firstIso)")
        } else if let lensModel = (exif?[kCGImagePropertyExifLensModel] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !lensModel.isEmpty {
            opticalExposureParts.append(lensModel)
        }
        if gps?[kCGImagePropertyGPSLatitude] != nil {
            opticalExposureParts.append("GPS")
        }

        let captureDevice: String?
        if let cameraName {
            let details = opticalExposureParts.isEmpty ? "" : " · " + opticalExposureParts.joined(separator: " ")
            captureDevice = cameraName + details
        } else if !opticalExposureParts.isEmpty {
            captureDevice = "Camera EXIF · " + opticalExposureParts.joined(separator: " ")
        } else {
            captureDevice = nil
        }

        let exifUserComment = (exif?[kCGImagePropertyExifUserComment] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let hasScreenshotMarker = (xattrScreenCapture == true) ||
            (exifUserComment?.caseInsensitiveCompare("Screenshot") == .orderedSame)
        let isScreenCapture: Bool? = hasScreenshotMarker ? true : nil

        return ImageCaptureMetadata(
            captureDevice: captureDevice,
            isScreenCapture: isScreenCapture,
            widthPx: widthPx,
            heightPx: heightPx
        )
    }

    private struct ImageVisualAnalysis {
        let ocr: String?
        let tags: [String]
        let lineCount: Int
        let textCoveragePercent: Int
        let faceCount: Int
        let hasBarcodeOrQR: Bool
    }

    private static func analyzeImageWithVision(
        on cgImage: CGImage,
        includeSceneClassification: Bool,
        allowAccurateDocumentFallback: Bool
    ) -> ImageVisualAnalysis {
        visionConcurrencyGate.wait()
        defer { visionConcurrencyGate.signal() }

        let fastOcrReq = VNRecognizeTextRequest()
        fastOcrReq.recognitionLevel = .fast
        fastOcrReq.usesLanguageCorrection = false

        let classifyReq = VNClassifyImageRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])

        if includeSceneClassification {
            try? handler.perform([fastOcrReq, classifyReq])
        } else {
            try? handler.perform([fastOcrReq])
        }

        var observations = fastOcrReq.results ?? []
        var lines = observations
            .compactMap { $0.topCandidates(1).first?.string.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let rawObservations = includeSceneClassification ? (classifyReq.results ?? []) : []
        let topSceneObservations = rawObservations
            .filter { $0.confidence >= 0.25 }
            .sorted { $0.confidence > $1.confidence }
            .prefix(5)

        let tags = topSceneObservations.map {
            "\($0.identifier) (\(Int(($0.confidence * 100.0).rounded()))%)"
        }

        let sceneIdentifiers = Set(topSceneObservations.map { $0.identifier.lowercased() })
        let looksLikeDocumentOrText = sceneIdentifiers.contains("document") ||
            sceneIdentifiers.contains("printed_page") ||
            sceneIdentifiers.contains("diagram") ||
            sceneIdentifiers.contains("text")

        let fastCharCount = lines.reduce(0) { $0 + $1.count }
        if allowAccurateDocumentFallback && (looksLikeDocumentOrText || !includeSceneClassification) && fastCharCount < 24 {
            let accurateReq = VNRecognizeTextRequest()
            accurateReq.recognitionLevel = .accurate
            accurateReq.usesLanguageCorrection = true
            try? handler.perform([accurateReq])
            let accObservations = accurateReq.results ?? []
            let accLines = accObservations
                .compactMap { $0.topCandidates(1).first?.string.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if accLines.reduce(0, { $0 + $1.count }) > fastCharCount {
                observations = accObservations
                lines = accLines
            }
        }

        let rawAreaSum = observations.reduce(0.0) { partial, obs in
            partial + Double(obs.boundingBox.width * obs.boundingBox.height)
        }
        let coveragePct = lines.isEmpty ? 0 : min(100, max(1, Int((rawAreaSum * 100.0).rounded())))

        let inferredFaceCount = (sceneIdentifiers.contains("portrait") || sceneIdentifiers.contains("people") || sceneIdentifiers.contains("adult") || sceneIdentifiers.contains("child")) ? 1 : 0
        let inferredBarcode = sceneIdentifiers.contains("barcode") || sceneIdentifiers.contains("qrcode")
        let ocrText = lines.isEmpty ? nil : truncateClean(lines.joined(separator: "\n"), maxChars: 2200)

        return ImageVisualAnalysis(
            ocr: ocrText,
            tags: tags,
            lineCount: lines.count,
            textCoveragePercent: coveragePct,
            faceCount: inferredFaceCount,
            hasBarcodeOrQR: inferredBarcode
        )
    }

    private static func classifyImageLayoutKind(
        isScreenCapture: Bool?,
        captureDevice: String?,
        analysis: ImageVisualAnalysis
    ) -> String {
        if isScreenCapture == true {
            return "screen_capture"
        }
        let hasDocumentTag = analysis.tags.contains { tag in
            let lower = tag.lowercased()
            return lower.hasPrefix("document ") ||
                lower.hasPrefix("printed_page ") ||
                lower.hasPrefix("receipt ") ||
                lower.hasPrefix("invoice ")
        }
        if captureDevice != nil && analysis.lineCount <= 6 && analysis.textCoveragePercent < 18 && !hasDocumentTag {
            return "camera_photo"
        }
        if analysis.lineCount == 0 {
            return analysis.faceCount > 0 ? "portrait_or_people_photo" : "photo_or_graphic_no_text"
        }
        if analysis.lineCount <= 5 && analysis.textCoveragePercent <= 12 && !hasDocumentTag {
            return "photo_or_graphic_with_minor_text"
        }
        if hasDocumentTag || (analysis.lineCount >= 8 && analysis.textCoveragePercent >= 18 && analysis.faceCount == 0) {
            return "document_or_receipt_image"
        }
        return "image_with_moderate_text"
    }

    private struct PDFExtraction {
        let method: String?
        let text: String?
        let tags: [String]
        let pageCount: Int
        let title: String?
        let authors: [String]
        let subject: String?
        let hasBarcodeOrQR: Bool
    }

    private static func extractPDF(url: URL) -> PDFExtraction? {
        guard let doc = PDFDocument(url: url), doc.pageCount > 0 else { return nil }
        let pageCount = doc.pageCount
        let docAttrs = doc.documentAttributes ?? [:]
        let rawTitle = (docAttrs[PDFDocumentAttribute.titleAttribute] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawAuthor = (docAttrs[PDFDocumentAttribute.authorAttribute] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawSubject = (docAttrs[PDFDocumentAttribute.subjectAttribute] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let keywords = (docAttrs[PDFDocumentAttribute.keywordsAttribute] as? [String])?.joined(separator: ", ")

        let title = (rawTitle?.isEmpty == false) ? rawTitle : nil
        let authors = (rawAuthor?.isEmpty == false) ? [rawAuthor!] : []
        let combinedSubj = [rawSubject, keywords].compactMap { ($0?.isEmpty == false) ? $0 : nil }.joined(separator: " | ")
        let subject = combinedSubj.isEmpty ? nil : truncateClean(combinedSubj, maxChars: 240)

        var collected = ""
        for idx in 0..<min(pageCount, 4) {
            if let pageText = doc.page(at: idx)?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !pageText.isEmpty {
                collected += pageText + "\n"
                if collected.count >= 1400 { break }
            }
        }

        let cleaned = truncateClean(collected, maxChars: 1800)
        if cleaned.count >= 32 {
            return PDFExtraction(
                method: "pdfkit_text",
                text: cleaned,
                tags: [],
                pageCount: pageCount,
                title: title,
                authors: authors,
                subject: subject,
                hasBarcodeOrQR: false
            )
        }

        var ocrParts: [String] = []
        var sawBarcode = false
        for idx in 0..<min(pageCount, 2) {
            if let page = doc.page(at: idx) {
                let thumb = page.thumbnail(of: CGSize(width: 1150, height: 1150), for: .mediaBox)
                if let cgImage = thumb.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                    let vision = analyzeImageWithVision(
                        on: cgImage,
                        includeSceneClassification: false,
                        allowAccurateDocumentFallback: true
                    )
                    if vision.hasBarcodeOrQR { sawBarcode = true }
                    if let ocr = vision.ocr, !ocr.isEmpty { ocrParts.append(ocr) }
                    if ocrParts.joined(separator: "\n").count >= 200 { break }
                }
            }
        }
        let ocrCombined = ocrParts.isEmpty ? nil : truncateClean(ocrParts.joined(separator: "\n"), maxChars: 1800)
        return PDFExtraction(
            method: ocrCombined != nil ? "pdf_vision_ocr" : nil,
            text: ocrCombined,
            tags: [],
            pageCount: pageCount,
            title: title,
            authors: authors,
            subject: subject,
            hasBarcodeOrQR: sawBarcode
        )
    }

    private struct EmailMessageContent {
        let subject: String?
        let sender: String?
        let bodyPreview: String?
    }

    private static func decodeStringData(_ data: Data, charset: String) -> String? {
        let lower = charset.lowercased()
        if lower.contains("utf-8") || lower.contains("utf8") {
            return String(data: data, encoding: .utf8)
        }
        if lower.contains("8859-2") {
            return String(data: data, encoding: .isoLatin2)
        }
        if lower.contains("1250") {
            return String(data: data, encoding: .windowsCP1250)
        }
        if lower.contains("1252") {
            return String(data: data, encoding: .windowsCP1252)
        }
        if lower.contains("8859-1") || lower.contains("latin1") {
            return String(data: data, encoding: .isoLatin1)
        }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
    }

    private static func decodeQuotedPrintable(_ input: String, charset: String = "utf-8") -> String {
        let softJoined = input
            .replacingOccurrences(of: "=\r\n", with: "")
            .replacingOccurrences(of: "=\n", with: "")
        var bytes: [UInt8] = []
        bytes.reserveCapacity(softJoined.utf8.count)
        let utf8 = Array(softJoined.utf8)
        var i = 0
        while i < utf8.count {
            if utf8[i] == 0x3D, i + 2 < utf8.count {
                let hi = utf8[i + 1]
                let lo = utf8[i + 2]
                if let hVal = hexDigitValue(hi), let lVal = hexDigitValue(lo) {
                    bytes.append((hVal << 4) | lVal)
                    i += 3
                    continue
                }
            }
            bytes.append(utf8[i])
            i += 1
        }
        return decodeStringData(Data(bytes), charset: charset) ?? softJoined
    }

    private static func hexDigitValue(_ ascii: UInt8) -> UInt8? {
        switch ascii {
        case 0x30...0x39: return ascii - 0x30
        case 0x41...0x46: return ascii - 0x41 + 10
        case 0x61...0x66: return ascii - 0x61 + 10
        default: return nil
        }
    }

    private static func decodeRfc2047Header(_ rawHeader: String) -> String {
        guard let rx = rfc2047WordRegex, rawHeader.contains("=?") else {
            return rawHeader.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let ns = rawHeader as NSString
        let matches = rx.matches(in: rawHeader, options: [], range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else {
            return rawHeader.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var result = ""
        var cursor = 0
        for match in matches {
            let fullRange = match.range(at: 0)
            if fullRange.location > cursor {
                let between = ns.substring(with: NSRange(location: cursor, length: fullRange.location - cursor))
                if !between.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    result += between
                }
            }
            let charset = ns.substring(with: match.range(at: 1))
            let mode = ns.substring(with: match.range(at: 2)).uppercased()
            let payload = ns.substring(with: match.range(at: 3))
            if mode == "B", let data = Data(base64Encoded: payload, options: [.ignoreUnknownCharacters]),
               let decoded = decodeStringData(data, charset: charset) {
                result += decoded
            } else if mode == "Q" {
                let underscoreExpanded = payload.replacingOccurrences(of: "_", with: " ")
                result += decodeQuotedPrintable(underscoreExpanded, charset: charset)
            } else {
                result += ns.substring(with: fullRange)
            }
            cursor = fullRange.location + fullRange.length
        }
        if cursor < ns.length {
            result += ns.substring(from: cursor)
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decodeMimePartBody(_ rawBody: String, transferEncoding: String, charset: String) -> String {
        let lowerEnc = transferEncoding.lowercased()
        if lowerEnc.contains("base64") {
            if let data = Data(base64Encoded: rawBody, options: [.ignoreUnknownCharacters]),
               let decoded = decodeStringData(data, charset: charset) {
                return decoded
            }
        } else if lowerEnc.contains("quoted-printable") {
            return decodeQuotedPrintable(rawBody, charset: charset)
        }
        return rawBody
    }

    private static func parseMimeHeadersAndBody(_ rawSection: String) -> (headers: [String: String], body: String) {
        let normalized = rawSection.replacingOccurrences(of: "\r\n", with: "\n")
        let parts = normalized.components(separatedBy: "\n\n")
        let headerBlock = parts.first ?? ""
        let bodyBlock = parts.dropFirst().joined(separator: "\n\n")

        var unfoldedLines: [String] = []
        for line in headerBlock.components(separatedBy: "\n") {
            if (line.hasPrefix(" ") || line.hasPrefix("\t")), !unfoldedLines.isEmpty {
                unfoldedLines[unfoldedLines.count - 1] += " " + line.trimmingCharacters(in: .whitespaces)
            } else {
                unfoldedLines.append(line)
            }
        }

        var headers: [String: String] = [:]
        for line in unfoldedLines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if headers[key] == nil {
                headers[key] = value
            }
        }
        return (headers, bodyBlock)
    }

    private static func extractCharset(from contentType: String) -> String {
        if let hit = regexCaptures(contentType, pattern: "charset=\"?([^\";\\s]+)\"?", maxMatches: 1).first {
            return hit
        }
        return "utf-8"
    }

    private static func extractEmailMessage(url: URL) -> EmailMessageContent? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 131_072), !data.isEmpty else { return nil }
        let raw = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
        guard !raw.isEmpty else { return nil }

        let top = parseMimeHeadersAndBody(raw)
        let subject = top.headers["subject"].map { decodeRfc2047Header($0) }.flatMap { $0.isEmpty ? nil : $0 }
        let sender = top.headers["from"].map { decodeRfc2047Header($0) }.flatMap { $0.isEmpty ? nil : $0 }
        let contentType = top.headers["content-type"] ?? "text/plain"
        let transferEncoding = top.headers["content-transfer-encoding"] ?? ""

        var extractedBody = ""
        if let boundary = regexCaptures(contentType, pattern: "boundary=\"?([^\";]+)\"?", maxMatches: 1).first {
            let chunks = top.body.components(separatedBy: "--" + boundary)
            var plainCandidate: String?
            var htmlCandidate: String?
            for chunk in chunks.dropFirst() {
                let trimmedChunk = chunk.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmedChunk.isEmpty || trimmedChunk == "--" || trimmedChunk.hasPrefix("--") {
                    continue
                }
                let sub = parseMimeHeadersAndBody(chunk)
                let subType = (sub.headers["content-type"] ?? "text/plain").lowercased()
                let subEnc = sub.headers["content-transfer-encoding"] ?? ""
                let subCharset = extractCharset(from: subType)
                if subType.contains("text/plain") && plainCandidate == nil {
                    let decoded = decodeMimePartBody(sub.body, transferEncoding: subEnc, charset: subCharset)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !decoded.isEmpty { plainCandidate = decoded }
                } else if subType.contains("text/html") && htmlCandidate == nil {
                    let decoded = stripMarkupTags(decodeMimePartBody(sub.body, transferEncoding: subEnc, charset: subCharset))
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !decoded.isEmpty { htmlCandidate = decoded }
                }
            }
            extractedBody = plainCandidate ?? htmlCandidate ?? ""
        } else {
            let charset = extractCharset(from: contentType)
            let decoded = decodeMimePartBody(top.body, transferEncoding: transferEncoding, charset: charset)
            extractedBody = contentType.lowercased().contains("text/html") ? stripMarkupTags(decoded) : decoded
        }

        var summaryLines: [String] = []
        if let subject { summaryLines.append("Subject: \(subject)") }
        if let sender { summaryLines.append("From: \(sender)") }
        let cleanBody = truncateClean(extractedBody, maxChars: 1400)
        if !cleanBody.isEmpty { summaryLines.append(cleanBody) }
        let combined = truncateClean(summaryLines.joined(separator: "\n"), maxChars: 1800)

        return EmailMessageContent(
            subject: subject,
            sender: sender,
            bodyPreview: combined.isEmpty ? nil : combined
        )
    }

    private static func listZipEntriesFallback(path: String, maxEntries: Int = 200) -> [String] {
        guard let data = runCommandCapture(executable: "/usr/bin/zipinfo", arguments: ["-1", path], maxBytes: 65_536), !data.isEmpty else {
            return []
        }
        let out = String(data: data, encoding: .utf8) ?? ""
        return Array(
            out.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .prefix(maxEntries)
        )
    }

    private static func unzipEntryTextFallback(path: String, entries: [String], maxBytes: Int = 98_304) -> String? {
        guard !entries.isEmpty,
              let data = runCommandCapture(executable: "/usr/bin/unzip", arguments: ["-p", path] + entries, maxBytes: maxBytes),
              !data.isEmpty else {
            return nil
        }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
    }

    private static func extractTextutilDocument(path: String) -> String? {
        guard let data = runCommandCapture(executable: "/usr/bin/textutil", arguments: ["-convert", "txt", "-stdout", path], maxBytes: 65_536),
              let raw = String(data: data, encoding: .utf8) else {
            return nil
        }
        let cleaned = truncateClean(raw, maxChars: 1800)
        return cleaned.isEmpty ? nil : cleaned
    }

    private static func extractDocx(path: String) -> (title: String?, authors: [String], subject: String?, text: String?) {
        if let archive = ZipArchiveReader(path: path),
           let docXml = archive.extractCombinedText(entryNames: ["word/document.xml"], maxBytes: 98_304) {
            var title: String?
            var authors: [String] = []
            var subject: String?
            if let coreXml = archive.extractCombinedText(entryNames: ["docProps/core.xml"], maxBytes: 32_768) {
                title = regexCaptures(coreXml, pattern: "<dc:title[^>]*>(.*?)</dc:title>", maxMatches: 1).first
                authors = regexCaptures(coreXml, pattern: "<dc:creator[^>]*>(.*?)</dc:creator>", maxMatches: 4)
                subject = regexCaptures(coreXml, pattern: "<dc:subject[^>]*>(.*?)</dc:subject>", maxMatches: 1).first
            }
            let cleaned = truncateClean(stripMarkupTags(docXml), maxChars: 1800)
            return (title, authors, subject, cleaned.isEmpty ? nil : cleaned)
        }
        return (nil, [], nil, extractTextutilDocument(path: path))
    }

    private static func extractPptx(path: String) -> (slideCount: Int?, text: String?) {
        if let archive = ZipArchiveReader(path: path) {
            let slides = archive.entries
                .map(\.name)
                .filter { $0.hasPrefix("ppt/slides/slide") && $0.hasSuffix(".xml") }
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            guard !slides.isEmpty else { return (nil, nil) }
            if let xml = archive.extractCombinedText(entryNames: Array(slides.prefix(4)), maxBytes: 98_304) {
                let cleaned = truncateClean(stripMarkupTags(xml), maxChars: 1800)
                return (slides.count, cleaned.isEmpty ? nil : cleaned)
            }
        }

        let entries = listZipEntriesFallback(path: path, maxEntries: 300)
        let slides = entries
            .filter { $0.hasPrefix("ppt/slides/slide") && $0.hasSuffix(".xml") }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        guard !slides.isEmpty else { return (nil, nil) }
        guard let xml = unzipEntryTextFallback(path: path, entries: Array(slides.prefix(4)), maxBytes: 98_304) else {
            return (slides.count, nil)
        }
        let cleaned = truncateClean(stripMarkupTags(xml), maxChars: 1800)
        return (slides.count, cleaned.isEmpty ? nil : cleaned)
    }

    private static func extractXlsx(path: String) -> (sheetCount: Int?, text: String?) {
        var wbXml: String?
        var ssXml: String?

        if let archive = ZipArchiveReader(path: path) {
            wbXml = archive.extractCombinedText(entryNames: ["xl/workbook.xml"], maxBytes: 32_768)
            ssXml = archive.extractCombinedText(entryNames: ["xl/sharedStrings.xml"], maxBytes: 65_536)
        } else {
            let entries = Set(listZipEntriesFallback(path: path, maxEntries: 200))
            if entries.contains("xl/workbook.xml") {
                wbXml = unzipEntryTextFallback(path: path, entries: ["xl/workbook.xml"], maxBytes: 32_768)
            }
            if entries.contains("xl/sharedStrings.xml") {
                ssXml = unzipEntryTextFallback(path: path, entries: ["xl/sharedStrings.xml"], maxBytes: 65_536)
            }
        }

        var parts: [String] = []
        var sheetCount: Int?
        if let wbXml {
            let sheets = regexCaptures(wbXml, pattern: "<sheet[^>]*\\bname=\"([^\"]+)\"", maxMatches: 25)
            if !sheets.isEmpty {
                sheetCount = sheets.count
                parts.append("Sheets: " + sheets.joined(separator: ", "))
            }
        }
        if let ssXml {
            let cells = regexCaptures(ssXml, pattern: "<t(?:\\s[^>]*)?>([^<]+)</t>", maxMatches: 80)
            if !cells.isEmpty {
                parts.append("Headers & Values: " + cells.joined(separator: " | "))
            }
        }
        let combined = truncateClean(parts.joined(separator: "\n"), maxChars: 1800)
        return (sheetCount, combined.isEmpty ? nil : combined)
    }

    private static func extractEpub(path: String) -> (title: String?, authors: [String], subject: String?, text: String?) {
        var opfXml: String?
        var chapHtml: String?

        if let archive = ZipArchiveReader(path: path) {
            let names = archive.entries.map(\.name)
            if let opfEntry = names.first(where: { $0.lowercased().hasSuffix(".opf") }) {
                opfXml = archive.extractCombinedText(entryNames: [opfEntry], maxBytes: 65_536)
            }
            let chapterEntries = names.filter {
                let lower = $0.lowercased()
                return (lower.hasSuffix(".xhtml") || lower.hasSuffix(".html") || lower.hasSuffix(".htm")) &&
                    !lower.contains("nav") && !lower.contains("toc")
            }
            if !chapterEntries.isEmpty {
                chapHtml = archive.extractCombinedText(entryNames: Array(chapterEntries.prefix(2)), maxBytes: 65_536)
            }
        } else {
            let entries = listZipEntriesFallback(path: path, maxEntries: 300)
            if let opfEntry = entries.first(where: { $0.lowercased().hasSuffix(".opf") }) {
                opfXml = unzipEntryTextFallback(path: path, entries: [opfEntry], maxBytes: 65_536)
            }
            let chapterEntries = entries.filter {
                let lower = $0.lowercased()
                return (lower.hasSuffix(".xhtml") || lower.hasSuffix(".html") || lower.hasSuffix(".htm")) &&
                    !lower.contains("nav") && !lower.contains("toc")
            }
            if !chapterEntries.isEmpty {
                chapHtml = unzipEntryTextFallback(path: path, entries: Array(chapterEntries.prefix(2)), maxBytes: 65_536)
            }
        }

        var title: String?
        var authors: [String] = []
        var subject: String?
        var chunks: [String] = []

        if let opfXml {
            title = regexCaptures(opfXml, pattern: "<dc:title[^>]*>(.*?)</dc:title>", maxMatches: 1).first
            authors = regexCaptures(opfXml, pattern: "<dc:creator[^>]*>(.*?)</dc:creator>", maxMatches: 4)
            let subjects = regexCaptures(opfXml, pattern: "<dc:subject[^>]*>(.*?)</dc:subject>", maxMatches: 6)
            if !subjects.isEmpty { subject = subjects.joined(separator: ", ") }
            if let desc = regexCaptures(opfXml, pattern: "<dc:description[^>]*>(.*?)</dc:description>", maxMatches: 1).first {
                chunks.append(desc)
            }
        }
        if let chapHtml {
            let body = stripMarkupTags(chapHtml)
            if !body.isEmpty { chunks.append(body) }
        }
        let preview = chunks.isEmpty ? nil : truncateClean(chunks.joined(separator: "\n"), maxChars: 1800)
        return (title, authors, subject, preview)
    }

    private static func extractIWorkPreview(path: String) -> ImageVisualAnalysis? {
        var imgData: Data?
        if let archive = ZipArchiveReader(path: path),
           let previewEntry = archive.entries.map(\.name).first(where: {
               let l = $0.lowercased()
               return l.hasSuffix("preview.jpg") || l.hasSuffix("preview-micro.jpg") || l.hasSuffix("thumbnail.jpg")
           }) {
            imgData = archive.extractEntryData(named: previewEntry, maxBytes: 4_194_304)
        }

        if imgData == nil {
            let entries = listZipEntriesFallback(path: path, maxEntries: 80)
            if let previewEntry = entries.first(where: {
                let l = $0.lowercased()
                return l.hasSuffix("preview.jpg") || l.hasSuffix("preview-micro.jpg") || l.hasSuffix("thumbnail.jpg")
            }) {
                imgData = runCommandCapture(executable: "/usr/bin/unzip", arguments: ["-p", path, previewEntry], maxBytes: 4_194_304)
            }
        }

        guard let imgData, !imgData.isEmpty,
              let src = CGImageSourceCreateWithData(imgData as CFData, nil) else {
            return nil
        }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1024
        ]
        guard let cgImg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOptions as CFDictionary)
            ?? CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            return nil
        }
        return analyzeImageWithVision(
            on: cgImg,
            includeSceneClassification: true,
            allowAccurateDocumentFallback: true
        )
    }

    private static func listZipManifest(path: String, maxEntries: Int = 25) -> [String] {
        if let archive = ZipArchiveReader(path: path) {
            return Array(archive.entries.map(\.name).prefix(maxEntries))
        }
        return Array(listZipEntriesFallback(path: path, maxEntries: maxEntries))
    }

    private static func extractTextFile(url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 49_152), !data.isEmpty else { return nil }
        let raw = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
        if raw.isEmpty { return nil }
        if raw.count <= 1800 { return truncateClean(raw, maxChars: 1800) }

        let importantMarkers = ["Betaflight", "board_name", "manufacturer_id", "craft_name", "feature ", "serial "]
        let extraHits = raw
            .components(separatedBy: .newlines)
            .filter { line in importantMarkers.contains(where: { line.contains($0) }) }
            .prefix(10)
            .joined(separator: "\n")
        let combined = extraHits.isEmpty ? raw : (extraHits + "\n" + raw)
        return truncateClean(combined, maxChars: 1800)
    }

    private static func inspectImpl(path: String) -> FileXRayData {
        let url = URL(fileURLWithPath: path)
        let filename = url.lastPathComponent
        let ext = url.pathExtension.lowercased()
        let attrs = (try? FileManager.default.attributesOfItem(atPath: path)) ?? [:]
        let sizeBytes = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        let uti = ext.isEmpty ? nil : UTType(filenameExtension: ext)?.identifier

        var whereFroms = readXattrStrings(path: path, name: "com.apple.metadata:kMDItemWhereFroms")
        let xattrScreenCapture = readXattrBool(path: path, name: "com.apple.metadata:kMDItemIsScreenCapture")

        if DeterministicContainerCatalog.match(path: path, filename: filename, ext: ext) != nil {
            return FileXRayData(
                path: path,
                filename: filename,
                ext: ext,
                sizeBytes: sizeBytes,
                uti: uti,
                downloadedFrom: whereFroms,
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
            )
        }

        var spotlightTitle: String?
        var authors: [String] = []
        var subject: String?
        var pageCount: Int?
        var spotlightText: String?
        var durationSeconds: Double?
        var widthPx: Int?
        var heightPx: Int?
        var acquisitionMake: String?
        var acquisitionModel: String?
        var spotlightScreenCapture: Bool? = xattrScreenCapture

        let needsSpotlightLookup = iworkExtensions.contains(ext) || !directExtractorExtensions.contains(ext)
        if needsSpotlightLookup,
           let mdItem = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL),
           let mdDict = MDItemCopyAttributes(mdItem, spotlightMetadataAndTextKeys as CFArray) as? [String: Any] {
            if whereFroms.isEmpty, let urls = mdDict[kMDItemWhereFroms as String] as? [String] {
                whereFroms = urls.filter { !$0.isEmpty }
            }
            spotlightTitle = mdDict[kMDItemTitle as String] as? String
            if let mdAuthors = mdDict[kMDItemAuthors as String] as? [String] {
                authors = mdAuthors.filter { !$0.isEmpty }
            }
            subject = mdDict[kMDItemSubject as String] as? String
            pageCount = mdDict[kMDItemNumberOfPages as String] as? Int
            spotlightText = mdDict[kMDItemTextContent as String] as? String
            durationSeconds = mdDict[kMDItemDurationSeconds as String] as? Double
            widthPx = mdDict[kMDItemPixelWidth as String] as? Int
            heightPx = mdDict[kMDItemPixelHeight as String] as? Int
            acquisitionMake = mdDict[kMDItemAcquisitionMake as String] as? String
            acquisitionModel = mdDict[kMDItemAcquisitionModel as String] as? String
            if spotlightScreenCapture == nil {
                spotlightScreenCapture = (mdDict[isScreenCaptureKey as String] as? NSNumber)?.boolValue
            }
        }

        var captureDevice: String? = formatCameraName(make: acquisitionMake, model: acquisitionModel)
        var isScreenCapture: Bool? = (spotlightScreenCapture == true) ? true : nil
        var ocrLineCount: Int?
        var textCoveragePercent: Int?
        var faceCount: Int?
        var hasBarcodeOrQR: Bool?
        var imageLayoutKind: String?
        var visionTags: [String] = []
        var archiveEntries: [String] = []
        var method: String?
        var textPreview: String?

        if ext == "pdf" {
            if let pdf = extractPDF(url: url) {
                method = pdf.method
                textPreview = pdf.text
                visionTags = pdf.tags
                pageCount = pdf.pageCount
                if pdf.hasBarcodeOrQR { hasBarcodeOrQR = true }
                if spotlightTitle == nil { spotlightTitle = pdf.title }
                if authors.isEmpty { authors = pdf.authors }
                if subject == nil { subject = pdf.subject }
            }
        } else if imageExtensions.contains(ext) {
            let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
            if let src = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) {
                let captureMeta = extractImageCaptureMetadata(
                    from: src,
                    spotlightMake: acquisitionMake,
                    spotlightModel: acquisitionModel,
                    xattrScreenCapture: spotlightScreenCapture
                )
                captureDevice = captureMeta.captureDevice
                isScreenCapture = captureMeta.isScreenCapture
                if widthPx == nil { widthPx = captureMeta.widthPx }
                if heightPx == nil { heightPx = captureMeta.heightPx }

                let isHardwareCameraPhoto = (captureDevice != nil && isScreenCapture != true)
                let maxThumbSide = isHardwareCameraPhoto ? 768 : 1024
                let thumbOptions: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: maxThumbSide,
                    kCGImageSourceShouldCacheImmediately: true
                ]
                if let cgImg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOptions as CFDictionary)
                    ?? CGImageSourceCreateImageAtIndex(src, 0, nil) {
                    if widthPx == nil { widthPx = cgImg.width }
                    if heightPx == nil { heightPx = cgImg.height }
                    let analysis = analyzeImageWithVision(
                        on: cgImg,
                        includeSceneClassification: !isHardwareCameraPhoto,
                        allowAccurateDocumentFallback: !isHardwareCameraPhoto
                    )
                    method = analysis.ocr != nil ? "apple_vision_ocr" : (analysis.tags.isEmpty ? nil : "apple_vision_scene")
                    textPreview = analysis.ocr
                    visionTags = analysis.tags
                    ocrLineCount = analysis.lineCount > 0 ? analysis.lineCount : nil
                    textCoveragePercent = analysis.textCoveragePercent > 0 ? analysis.textCoveragePercent : nil
                    faceCount = analysis.faceCount > 0 ? analysis.faceCount : nil
                    hasBarcodeOrQR = analysis.hasBarcodeOrQR ? true : nil
                    imageLayoutKind = classifyImageLayoutKind(
                        isScreenCapture: isScreenCapture,
                        captureDevice: captureDevice,
                        analysis: analysis
                    )
                }
            }
        } else if ext == "eml" {
            if let email = extractEmailMessage(url: url) {
                method = "email_message"
                if spotlightTitle == nil { spotlightTitle = email.subject }
                if authors.isEmpty, let sender = email.sender { authors = [sender] }
                textPreview = email.bodyPreview
            }
        } else if ext == "docx" {
            let docx = extractDocx(path: path)
            method = "office_textutil"
            if spotlightTitle == nil { spotlightTitle = docx.title }
            if authors.isEmpty { authors = docx.authors }
            if subject == nil { subject = docx.subject }
            textPreview = docx.text
        } else if legacyTextutilExtensions.contains(ext) {
            method = "office_textutil"
            textPreview = extractTextutilDocument(path: path)
        } else if ext == "pptx" {
            let pptx = extractPptx(path: path)
            method = "pptx_slides"
            if pageCount == nil { pageCount = pptx.slideCount }
            textPreview = pptx.text
        } else if ext == "xlsx" {
            let xlsx = extractXlsx(path: path)
            method = "xlsx_sheets"
            if pageCount == nil { pageCount = xlsx.sheetCount }
            textPreview = xlsx.text
        } else if ext == "epub" {
            let epub = extractEpub(path: path)
            method = "epub_content"
            if spotlightTitle == nil { spotlightTitle = epub.title }
            if authors.isEmpty { authors = epub.authors }
            if subject == nil { subject = epub.subject }
            textPreview = epub.text
        } else if iworkExtensions.contains(ext) {
            if let spText = spotlightText, !spText.isEmpty {
                method = "spotlight_text"
                textPreview = truncateClean(spText, maxChars: 1800)
            } else if let preview = extractIWorkPreview(path: path) {
                method = preview.ocr != nil ? "iwork_vision_ocr" : nil
                textPreview = preview.ocr
                visionTags = preview.tags
            }
        } else if textExtensions.contains(ext) {
            method = "text_head"
            if ext == "html" || ext == "htm" {
                if let raw = extractTextFile(url: url) {
                    textPreview = truncateClean(stripMarkupTags(raw), maxChars: 1800)
                }
            } else {
                textPreview = extractTextFile(url: url)
            }
        } else if ext == "zip" {
            method = "zip_manifest"
            archiveEntries = listZipManifest(path: path, maxEntries: 25)
        } else if videoExtensions.contains(ext) {
            let base = url.deletingPathExtension().path
            for srtCandidate in [base + ".srt", base + ".SRT"] {
                if FileManager.default.fileExists(atPath: srtCandidate) {
                    method = "video_sidecar_srt"
                    textPreview = extractTextFile(url: URL(fileURLWithPath: srtCandidate))
                    break
                }
            }
        } else if let spText = spotlightText, !spText.isEmpty {
            method = "spotlight_text"
            textPreview = truncateClean(spText, maxChars: 1800)
        }

        let dimensions = (widthPx != nil && heightPx != nil) ? "\(widthPx!)x\(heightPx!)" : nil

        return FileXRayData(
            path: path,
            filename: filename,
            ext: ext,
            sizeBytes: sizeBytes,
            uti: uti,
            downloadedFrom: whereFroms,
            spotlightTitle: spotlightTitle,
            authors: authors,
            subject: subject,
            pageCount: pageCount,
            durationSeconds: durationSeconds,
            dimensions: dimensions,
            captureDevice: captureDevice,
            isScreenCapture: isScreenCapture,
            ocrLineCount: ocrLineCount,
            textCoveragePercent: textCoveragePercent,
            faceCount: faceCount,
            hasBarcodeOrQR: hasBarcodeOrQR,
            imageLayoutKind: imageLayoutKind,
            visionTags: visionTags,
            archiveEntries: archiveEntries,
            extractionMethod: method,
            textPreview: textPreview
        )
    }
}
