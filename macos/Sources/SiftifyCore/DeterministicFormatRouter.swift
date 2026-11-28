import Foundation
import UniformTypeIdentifiers

enum DeterministicFormatRouter {
    static func partition(
        urls: [URL],
        config: TidyConfig
    ) -> (instantItems: [(index: Int, item: ScanItem)], semanticCandidates: [(index: Int, url: URL)]) {
        var instantItems: [(index: Int, item: ScanItem)] = []
        var semanticCandidates: [(index: Int, url: URL)] = []
        instantItems.reserveCapacity(urls.count / 2)
        semanticCandidates.reserveCapacity(urls.count)

        for (index, url) in urls.enumerated() {
            if let instant = instantStage0ScanItem(for: url, config: config) {
                instantItems.append((index, instant))
            } else {
                semanticCandidates.append((index, url))
            }
        }
        return (instantItems, semanticCandidates)
    }

    static func instantStage0ScanItem(for url: URL, config: TidyConfig) -> ScanItem? {
        let path = url.path
        let filename = url.lastPathComponent
        let ext = url.pathExtension.lowercased()
        guard !ext.isEmpty else { return nil }

        let matchedKey: String
        let extractionMethod: String

        if DeterministicContainerCatalog.isExplicitFpvVideo(path: path, filename: filename, ext: ext) {
            guard config.folders["fpv_hobby"] != nil,
                  !hasCompetingCustomCategory(domainKeywords: ["fpv", "drone", "video", "clip"], ext: ext, config: config) else {
                return nil
            }
            matchedKey = "fpv_hobby"
            extractionMethod = "stage0_container"
        } else if let match = DeterministicContainerCatalog.match(path: path, filename: filename, ext: ext) {
            guard config.folders[match.tagKey] != nil,
                  !hasCompetingCustomCategory(domainKeywords: match.domain.competingCustomKeywords, ext: ext, config: config) else {
                return nil
            }
            matchedKey = match.tagKey
            extractionMethod = "stage0_container"
        } else {
            return nil
        }

        let attrs = (try? FileManager.default.attributesOfItem(atPath: path)) ?? [:]
        let sizeBytes = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        let uti = UTType(filenameExtension: ext)?.identifier
        let whereFroms = FileXRayExtractor.readWhereFromsXattr(path: path)

        let xray = FileXRayData(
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
            extractionMethod: extractionMethod,
            textPreview: nil
        )
        return makeDeterministicScanItem(xray: xray, matchedKey: matchedKey, config: config)
    }

    static func classifyIfUnambiguous(xray: FileXRayData, config: TidyConfig) -> ScanItem? {
        let ext = xray.ext.lowercased()
        guard !ext.isEmpty else { return nil }

        if xray.imageLayoutKind == "camera_photo",
           xray.captureDevice != nil,
           xray.isScreenCapture != true,
           (xray.ocrLineCount ?? 0) <= 3,
           (xray.textCoveragePercent ?? 0) < 8,
           config.folders["media_photos"] != nil,
           !hasCompetingCustomCategory(domainKeywords: ["photo", "image", "picture", "camera", "media"], ext: ext, config: config) {
            return makeDeterministicScanItem(xray: xray, matchedKey: "media_photos", config: config)
        }

        if DeterministicContainerCatalog.isExplicitFpvVideo(path: xray.path, filename: xray.filename, ext: ext),
           config.folders["fpv_hobby"] != nil,
           !hasCompetingCustomCategory(domainKeywords: ["fpv", "drone", "video", "clip"], ext: ext, config: config) {
            return makeDeterministicScanItem(xray: xray, matchedKey: "fpv_hobby", config: config)
        }

        guard let match = DeterministicContainerCatalog.match(
            path: xray.path,
            filename: xray.filename,
            ext: ext
        ) else {
            return nil
        }

        guard config.folders[match.tagKey] != nil else {
            return nil
        }

        if hasCompetingCustomCategory(domainKeywords: match.domain.competingCustomKeywords, ext: ext, config: config) {
            return nil
        }

        return makeDeterministicScanItem(xray: xray, matchedKey: match.tagKey, config: config)
    }

    private static func hasCompetingCustomCategory(
        domainKeywords: [String],
        ext: String,
        config: TidyConfig
    ) -> Bool {
        let dottedExt = ".\(ext)"
        for rule in config.folders.values where !rule.isBuiltInCategory && rule.isEnabled {
            let searchable = "\(rule.path) \(rule.description)".lowercased()
            if searchable.contains(dottedExt) {
                return true
            }
            if domainKeywords.contains(where: { searchable.contains($0) }) {
                return true
            }
        }
        return false
    }

    private static func makeDeterministicScanItem(
        xray: FileXRayData,
        matchedKey: String,
        config: TidyConfig
    ) -> ScanItem {
        let allKeys = config.sortedTags.map(\.key)
        let dominantProbability = 0.97
        let otherCount = max(1, allKeys.filter { $0 != matchedKey }.count)
        let residualProbability = (1.0 - dominantProbability) / Double(otherCount)

        var probabilities: [String: Double] = [:]
        probabilities.reserveCapacity(allKeys.count + 1)
        for key in allKeys {
            probabilities[key] = (key == matchedKey) ? dominantProbability : residualProbability
        }
        probabilities[matchedKey] = dominantProbability

        return ScanItem(
            xray: xray,
            topKey: matchedKey,
            topConfidence: dominantProbability,
            topProbabilities: probabilities,
            subKey: nil,
            subConfidence: nil,
            subProbabilities: [:],
            elapsedMs: 0
        )
    }
}
