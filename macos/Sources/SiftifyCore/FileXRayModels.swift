import Foundation

enum DeterministicContainerDomain: Sendable {
    case threeDimensionalModel
    case installerOrArchive
    case flightControllerLog
    case audioRecording
    case videoRecording
    case sourceCodeOrDatabase

    var defaultTagKey: String {
        switch self {
        case .threeDimensionalModel:
            return "3d_prints"
        case .installerOrArchive:
            return "installers_archives"
        case .flightControllerLog:
            return "fpv_hobby"
        case .audioRecording, .videoRecording:
            return "media_photos"
        case .sourceCodeOrDatabase:
            return "code_configs"
        }
    }

    var badgeLabel: String {
        switch self {
        case .threeDimensionalModel:
            return "3D / CAD Container"
        case .installerOrArchive:
            return "Installer / Archive"
        case .flightControllerLog:
            return "Blackbox Log"
        case .audioRecording:
            return "Audio Media"
        case .videoRecording:
            return "Video Media"
        case .sourceCodeOrDatabase:
            return "Code / Data"
        }
    }

    var friendlyFormatLabel: String {
        switch self {
        case .threeDimensionalModel:
            return "3D model / CAD file"
        case .installerOrArchive:
            return "Installer or archive package"
        case .flightControllerLog:
            return "Flight controller Blackbox log"
        case .audioRecording:
            return "Audio recording"
        case .videoRecording:
            return "Video clip"
        case .sourceCodeOrDatabase:
            return "Source code / data file"
        }
    }

    var competingCustomKeywords: [String] {
        switch self {
        case .threeDimensionalModel:
            return ["3d", "stl", "3mf", "cad", "slicer", "mesh"]
        case .installerOrArchive:
            return ["installer", "dmg", "pkg", "archive"]
        case .flightControllerLog:
            return ["fpv", "betaflight", "blackbox", "whoop", "drone"]
        case .audioRecording:
            return ["audio", "music", "podcast", "sound", "voice"]
        case .videoRecording:
            return ["video", "movie", "footage", "clip"]
        case .sourceCodeOrDatabase:
            return ["code", "script", "sql", "database", "repo"]
        }
    }
}

struct DeterministicContainerMatch: Sendable {
    let domain: DeterministicContainerDomain
    var tagKey: String { domain.defaultTagKey }
}

enum DeterministicContainerCatalog {
    private static let threeDimensionalExtensions: Set<String> = [
        "3mf", "stl", "step", "stp", "iges", "igs", "f3d", "f3z", "scad",
        "gcode", "gco", "bgcode", "amf", "blend", "skp", "dwg", "dxf",
        "fcstd", "sldprt", "sldasm", "ipt"
    ]

    private static let installerArchiveExtensions: Set<String> = [
        "dmg", "pkg", "mpkg", "iso", "xip", "ipsw", "7z", "rar",
        "tar", "gz", "tgz", "bz2", "tbz", "tbz2", "xz", "txz", "zst",
        "apk", "ipa", "exe", "msi", "deb", "rpm", "appimage"
    ]

    private static let flightLogExtensions: Set<String> = [
        "bbl", "bfl"
    ]

    private static let audioExtensions: Set<String> = [
        "mp3", "m4a", "wav", "flac", "aac", "ogg", "oga", "opus",
        "aiff", "aif", "alac", "wma", "caf", "mid", "midi"
    ]

    private static let videoExtensions: Set<String> = [
        "mp4", "mov", "mkv", "webm", "avi", "m4v", "mts", "m2ts", "3gp", "flv", "wmv"
    ]

    private static let sourceCodeAndDatabaseExtensions: Set<String> = [
        "py", "ipynb", "ts", "tsx", "js", "jsx", "mjs", "cjs", "swift", "rs", "go",
        "sh", "zsh", "bash", "fish", "rb", "php", "java", "kt", "kts",
        "c", "cpp", "cc", "cxx", "h", "hpp", "cs", "lua", "zig", "scala",
        "sql", "sqlite", "sqlite3", "db", "parquet", "arrow", "wasm", "toml", "yaml", "yml"
    ]

    private static let fpvVideoMarkers: [String] = [
        "fpv", "betaflight", "btfl", "walksnail", "hdzero", "tinywhoop", "blackbox"
    ]

    static func isExplicitFpvVideo(path: String, filename: String, ext: String) -> Bool {
        let lowerExt = ext.lowercased()
        guard videoExtensions.contains(lowerExt) else { return false }
        let lowerName = filename.lowercased()
        if fpvVideoMarkers.contains(where: { lowerName.contains($0) }) {
            return true
        }
        let base = URL(fileURLWithPath: path).deletingPathExtension().path
        for srtCandidate in [base + ".srt", base + ".SRT"] {
            if FileManager.default.fileExists(atPath: srtCandidate),
               let handle = try? FileHandle(forReadingFrom: URL(fileURLWithPath: srtCandidate)),
               let data = try? handle.read(upToCount: 4096) {
                try? handle.close()
                let head = String(decoding: data, as: UTF8.self).lowercased()
                if head.contains("uavbat") || head.contains("betaflight") || head.contains("craft") || head.contains("rssi") || head.contains("lq") {
                    return true
                }
            }
        }
        return false
    }

    static func match(path: String, filename: String, ext: String) -> DeterministicContainerMatch? {
        let lowerExt = ext.lowercased()
        guard !lowerExt.isEmpty else { return nil }

        if threeDimensionalExtensions.contains(lowerExt) {
            return DeterministicContainerMatch(domain: .threeDimensionalModel)
        }
        if installerArchiveExtensions.contains(lowerExt) {
            return DeterministicContainerMatch(domain: .installerOrArchive)
        }
        if flightLogExtensions.contains(lowerExt) {
            return DeterministicContainerMatch(domain: .flightControllerLog)
        }
        if audioExtensions.contains(lowerExt) {
            return DeterministicContainerMatch(domain: .audioRecording)
        }
        if videoExtensions.contains(lowerExt) {
            if isExplicitFpvVideo(path: path, filename: filename, ext: lowerExt) {
                return nil
            }
            return DeterministicContainerMatch(domain: .videoRecording)
        }
        if sourceCodeAndDatabaseExtensions.contains(lowerExt) {
            return DeterministicContainerMatch(domain: .sourceCodeOrDatabase)
        }
        return nil
    }
}

struct FileXRayData: Codable, Equatable, Sendable {
    let path: String
    let filename: String
    let ext: String
    let sizeBytes: Int64
    let uti: String?
    let downloadedFrom: [String]
    let spotlightTitle: String?
    let authors: [String]
    let subject: String?
    let pageCount: Int?
    let durationSeconds: Double?
    let dimensions: String?
    let captureDevice: String?
    let isScreenCapture: Bool?
    let ocrLineCount: Int?
    let textCoveragePercent: Int?
    let faceCount: Int?
    let hasBarcodeOrQR: Bool?
    let imageLayoutKind: String?
    let visionTags: [String]
    let archiveEntries: [String]
    let extractionMethod: String?
    let textPreview: String?

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: sizeBytes, countStyle: .file)
    }

    var signalBadges: [String] {
        if extractionMethod == "stage0_container",
           let match = DeterministicContainerCatalog.match(path: path, filename: filename, ext: ext) {
            return [match.domain.badgeLabel, ".\(ext.uppercased())"]
        }

        var badges: [String] = []
        if let firstUrl = downloadedFrom.first, let host = URL(string: firstUrl)?.host {
            badges.append(host.replacingOccurrences(of: "www.", with: ""))
        }
        if isScreenCapture == true {
            badges.append("Screen Capture")
        } else if let device = captureDevice,
                  let cameraLabel = device.components(separatedBy: " · ").first,
                  !cameraLabel.isEmpty {
            badges.append(cameraLabel)
        }
        if hasBarcodeOrQR == true && badges.count < 2 {
            badges.append("QR / Barcode")
        }
        if let faces = faceCount, faces > 0 && badges.count < 2 {
            badges.append(faces == 1 ? "1 Face" : "\(faces) Faces")
        }
        let chars = textPreview?.count ?? 0
        let pg = pageCount.map { "\($0)p · " } ?? ""
        switch extractionMethod {
        case "apple_vision_ocr" where chars > 0:
            if let pct = textCoveragePercent {
                badges.append("OCR · \(pct)% text")
            } else {
                badges.append("Vision OCR")
            }
        case "pdfkit_text" where chars > 0:
            badges.append("PDF · \(pg)\(chars)c")
        case "pdf_vision_ocr" where chars > 0:
            badges.append("Scanned PDF OCR")
        case "email_message" where chars > 0:
            badges.append("Email · \(chars)c")
        case "office_textutil" where chars > 0:
            badges.append("\(ext.uppercased()) · \(chars)c")
        case "pptx_slides" where chars > 0:
            badges.append("Slides · \(pg)\(chars)c")
        case "xlsx_sheets" where chars > 0:
            badges.append("Sheet · \(pg)\(chars)c")
        case "epub_content" where chars > 0:
            badges.append("EPUB · \(chars)c")
        case "iwork_vision_ocr" where chars > 0:
            badges.append("iWork OCR")
        case "zip_manifest" where !archiveEntries.isEmpty:
            badges.append("Archive · \(archiveEntries.count) items")
        default:
            if chars > 0 { badges.append("Text · \(chars)c") }
        }
        if !visionTags.isEmpty && badges.count < 2 {
            let cleanTag = visionTags[0].components(separatedBy: " (").first ?? visionTags[0]
            badges.append(cleanTag.replacingOccurrences(of: "_", with: " "))
        }
        if badges.isEmpty {
            badges.append(ext.isEmpty ? "Metadata" : ".\(ext)")
        }
        return badges
    }

    var friendlyClueDescription: String {
        if extractionMethod == "stage0_container",
           let match = DeterministicContainerCatalog.match(path: path, filename: filename, ext: ext) {
            return "\(match.domain.friendlyFormatLabel) (.\(ext.uppercased()))"
        }

        var parts: [String] = []
        if let firstUrl = downloadedFrom.first, let host = URL(string: firstUrl)?.host {
            let cleanHost = host.replacingOccurrences(of: "www.", with: "")
            parts.append("From \(cleanHost)")
        }
        if isScreenCapture == true {
            parts.append("Screen capture")
        } else if let device = captureDevice,
                  let cameraLabel = device.components(separatedBy: " · ").first,
                  !cameraLabel.isEmpty {
            parts.append(cameraLabel == "Camera EXIF" ? "Camera EXIF photo" : "Photo · \(cameraLabel)")
        } else if let faces = faceCount, faces > 0 {
            parts.append(faces == 1 ? "Portrait / 1 face" : "Group photo · \(faces) faces")
        }

        if hasBarcodeOrQR == true {
            parts.append("Detected QR / barcode")
        }

        let chars = textPreview?.count ?? 0
        switch extractionMethod {
        case "apple_vision_ocr" where chars > 0:
            if imageLayoutKind == "photo_or_graphic_with_minor_text" {
                parts.append("Image with small caption")
            } else {
                parts.append("Read text inside image")
            }
        case "pdfkit_text" where chars > 0:
            if let pages = pageCount, pages > 0 {
                parts.append("Read \(pages)-page PDF")
            } else {
                parts.append("Read PDF contents")
            }
        case "pdf_vision_ocr" where chars > 0:
            parts.append("Read scanned PDF")
        case "email_message" where chars > 0:
            parts.append("Read saved email")
        case "office_textutil" where chars > 0:
            parts.append("Read document text")
        case "pptx_slides" where chars > 0:
            if let slides = pageCount, slides > 0 {
                parts.append("Read \(slides) slides")
            } else {
                parts.append("Read presentation")
            }
        case "xlsx_sheets" where chars > 0:
            parts.append("Read spreadsheet")
        case "epub_content" where chars > 0:
            parts.append("Read ebook chapters")
        case "iwork_vision_ocr" where chars > 0:
            parts.append("Read document preview")
        case "zip_manifest" where !archiveEntries.isEmpty:
            parts.append("Checked \(archiveEntries.count) archive items")
        default:
            if chars > 0 {
                parts.append("Read text note")
            } else if !visionTags.isEmpty {
                let rawTag = visionTags[0].components(separatedBy: " (").first ?? visionTags[0]
                let firstTag = rawTag.replacingOccurrences(of: "_", with: " ")
                parts.append("Recognized \(firstTag)")
            }
        }

        if parts.isEmpty {
            return ext.isEmpty ? formattedSize : ".\(ext.uppercased()) file · \(formattedSize)"
        }
        return parts.prefix(2).joined(separator: " · ")
    }
}
