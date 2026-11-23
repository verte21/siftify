import Foundation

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
    let visionTags: [String]
    let archiveEntries: [String]
    let extractionMethod: String?
    let textPreview: String?

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: sizeBytes, countStyle: .file)
    }

    var signalBadges: [String] {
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
        let chars = textPreview?.count ?? 0
        let pg = pageCount.map { "\($0)p · " } ?? ""
        switch extractionMethod {
        case "apple_vision_ocr" where chars > 0:
            badges.append("Vision OCR")
        case "pdfkit_text" where chars > 0:
            badges.append("PDF · \(pg)\(chars)c")
        case "pdf_vision_ocr" where chars > 0:
            badges.append("Scanned PDF OCR")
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
        case "blackbox_header" where chars > 0:
            badges.append("Blackbox Header")
        case "stl_header" where chars > 0:
            badges.append("3D Mesh")
        case "zip_manifest" where !archiveEntries.isEmpty:
            badges.append("Archive · \(archiveEntries.count) items")
        default:
            if chars > 0 { badges.append("Text · \(chars)c") }
        }
        if !visionTags.isEmpty && badges.count < 2 {
            badges.append(visionTags[0].replacingOccurrences(of: "_", with: " "))
        }
        if badges.isEmpty {
            badges.append(ext.isEmpty ? "Metadata" : ".\(ext)")
        }
        return badges
    }

    var friendlyClueDescription: String {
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
        }

        let chars = textPreview?.count ?? 0
        switch extractionMethod {
        case "apple_vision_ocr" where chars > 0:
            parts.append("Read text inside image")
        case "pdfkit_text" where chars > 0:
            if let pages = pageCount, pages > 0 {
                parts.append("Read \(pages)-page PDF")
            } else {
                parts.append("Read PDF contents")
            }
        case "pdf_vision_ocr" where chars > 0:
            parts.append("Read scanned PDF")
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
        case "blackbox_header" where chars > 0:
            parts.append("Read flight controller log")
        case "stl_header" where chars > 0:
            parts.append("Inspected 3D model")
        case "zip_manifest" where !archiveEntries.isEmpty:
            parts.append("Checked \(archiveEntries.count) archive items")
        default:
            if chars > 0 {
                parts.append("Read text note")
            } else if !visionTags.isEmpty {
                let firstTag = visionTags[0].replacingOccurrences(of: "_", with: " ")
                parts.append("Recognized \(firstTag)")
            }
        }

        if parts.isEmpty {
            return ext.isEmpty ? formattedSize : ".\(ext.uppercased()) file · \(formattedSize)"
        }
        return parts.prefix(2).joined(separator: " · ")
    }
}
