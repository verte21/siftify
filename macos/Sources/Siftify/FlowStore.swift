import AppKit
import Darwin
import Foundation
import Observation
import SwiftUI

enum CarefulnessPreset: String, CaseIterable, Identifiable {
    case relaxed
    case balanced
    case careful

    var id: String { rawValue }

    var title: String {
        switch self {
        case .relaxed: return "Relaxed"
        case .balanced: return "Balanced"
        case .careful: return "Extra Careful"
        }
    }

    var subtitle: String {
        switch self {
        case .relaxed: return "Sorts more files, including looser matches"
        case .balanced: return "Moves clear matches and leaves mysteries untouched"
        case .careful: return "Only moves files when it is very confident"
        }
    }

    var icon: String {
        switch self {
        case .relaxed: return "wind"
        case .balanced: return "sparkles"
        case .careful: return "shield.lefthalf.filled"
        }
    }

    var wrongCost: Double {
        switch self {
        case .relaxed: return 1.85
        case .balanced: return 2.20
        case .careful: return 3.00
        }
    }

    static func closest(to cost: Double) -> CarefulnessPreset {
        if cost < 2.0 { return .relaxed }
        if cost > 2.6 { return .careful }
        return .balanced
    }
}

struct SubfolderSummaryPill: Identifiable, Equatable {
    var id: String { name }
    let name: String
    let count: Int
}

struct FolderStackGroup: Identifiable, Equatable {
    var id: String { tagKey }
    let tagKey: String
    let title: String
    let icon: String
    let palette: TagPalette
    let entries: [(item: ScanItem, decision: EffectiveDecision)]
    let subfolderPills: [SubfolderSummaryPill]
    let targetLabel: String?
    let isCustomTarget: Bool

    var selectedCount: Int {
        entries.filter { $0.decision.shouldMove }.count
    }

    var totalCount: Int {
        entries.count
    }

    var totalBytes: Int64 {
        entries.reduce(0) { $0 + $1.item.xray.sizeBytes }
    }

    var totalFormattedSize: String {
        ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
    }

    var isAllSelected: Bool {
        selectedCount == totalCount && totalCount > 0
    }

    var isAnySelected: Bool {
        selectedCount > 0
    }

    static func == (lhs: FolderStackGroup, rhs: FolderStackGroup) -> Bool {
        guard lhs.tagKey == rhs.tagKey,
              lhs.title == rhs.title,
              lhs.icon == rhs.icon,
              lhs.palette == rhs.palette,
              lhs.subfolderPills == rhs.subfolderPills,
              lhs.targetLabel == rhs.targetLabel,
              lhs.isCustomTarget == rhs.isCustomTarget,
              lhs.entries.count == rhs.entries.count else {
            return false
        }
        for (a, b) in zip(lhs.entries, rhs.entries) {
            if a.item != b.item || a.decision != b.decision { return false }
        }
        return true
    }
}

struct OrganizedFolderCount: Identifiable, Equatable {
    var id: String { relPath }
    let relPath: String
    let tagKey: String
    let count: Int
    let folderURL: URL
}

struct CompletionSummary: Equatable {
    let movedCount: Int
    let untouchedCount: Int
    let rootFolderName: String
    let rootFolderURL: URL
    let folders: [OrganizedFolderCount]
    var sampleMovedPaths: [String] = []
}

enum FlowStage: Equatable {
    case setupModel
    case pickFolder
    case scanning
    case review
    case completed(CompletionSummary)
}

enum FlowInspectorTarget: Identifiable, Equatable {
    case group(String)
    case stayingPut

    var id: String {
        switch self {
        case .group(let key): return "group-\(key)"
        case .stayingPut: return "staying-put"
        }
    }
}

enum CustomizePane: Equatable {
    case list
    case create
    case edit(String)
}

private struct FlowEvaluatedSnapshot {
    let revision: Int
    let evaluatedItems: [(item: ScanItem, decision: EffectiveDecision)]
    let folderStacks: [FolderStackGroup]
    let stayingPutEntries: [(item: ScanItem, decision: EffectiveDecision)]
    let willMoveCount: Int
}

@MainActor
@Observable
final class FlowStore {
    let appSupportDir: URL
    let workspaceRoot: URL?
    let localChipName: String
    var config: TidyConfig {
        didSet {
            evaluationRevision &+= 1
        }
    }

    var targetFolderURL: URL? = nil {
        didSet {
            refreshCandidateCount()
        }
    }
    var scanScope: ScanScope = .all
    var performanceMode: ScanPerformanceMode = .balanced {
        didSet {
            UserDefaults.standard.set(performanceMode.rawValue, forKey: Self.performanceModeDefaultsKey)
            if oldValue != performanceMode, !isScanning, service.isProcessRunning {
                service.stopServer()
                engineOnline = false
                isStartingEngine = false
            }
        }
    }
    var carefulness: CarefulnessPreset = .balanced {
        didSet {
            wrongCost = carefulness.wrongCost
            saveConfigToDisk()
        }
    }
    var wrongCost: Double = 2.2 {
        didSet {
            evaluationRevision &+= 1
        }
    }

    var stage: FlowStage = .pickFolder
    var modelState: ModelInstallState = .notInstalled
    var engineOnline: Bool = false
    var isStartingEngine: Bool = false

    var isScanning: Bool = false
    var scanProgressCurrent: Int = 0
    var scanProgressTotal: Int = 0
    var smoothScanProgressOverride: Double? = nil
    var celebrationElapsedOverride: Double? = nil
    var currentScanningFilename: String = ""
    var currentScanningClue: String = ""
    var currentScanningPath: String = ""
    var totalTopLevelFilesInFolder: Int = 0

    var items: [ScanItem] = [] {
        didSet {
            evaluationRevision &+= 1
        }
    }
    var inspectorTarget: FlowInspectorTarget? = nil
    var showCustomizeSheet: Bool = false
    var customizePane: CustomizePane = .list
    var editingCategoryKey: String? = nil
    var showPrivacySheet: Bool = false

    var lastUndoBatch: UndoBatch? = nil
    var toastMessage: String? = nil
    var toastIsError: Bool = false

    private var evaluationRevision: Int = 0
    @ObservationIgnored private var cachedEvaluation: FlowEvaluatedSnapshot? = nil
    @ObservationIgnored private var lastEngineActivityTime: CFAbsoluteTime = CFAbsoluteTimeGetCurrent()

    private let service = ClassifierService()
    private let modelManager: ModelManager
    private var scanTask: Task<Void, Never>? = nil
    private var healthTimerTask: Task<Void, Never>? = nil
    private var toastDismissTask: Task<Void, Never>? = nil

    nonisolated private static let nonisolatedIgnoredExtensions: Set<String> = ["crdownload", "part", "download", "tmp"]
    private static let performanceModeDefaultsKey = "siftify.performanceMode"

    init() {
        let fm = FileManager.default
        let supportBase = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        let support = supportBase.appendingPathComponent("Siftify", isDirectory: true)
        try? fm.createDirectory(at: support, withIntermediateDirectories: true)
        self.appSupportDir = support
        self.localChipName = Self.detectLocalChipName()

        let wsRoot = Self.detectWorkspaceRoot()
        self.workspaceRoot = wsRoot

        let loadedConfig = Self.loadInitialConfig(appSupportDir: support, workspaceRoot: wsRoot)
        self.config = loadedConfig
        let initialPreset = CarefulnessPreset.closest(to: loadedConfig.costs.wrong)
        self.carefulness = initialPreset
        self.wrongCost = initialPreset.wrongCost
        if let savedPerfRaw = UserDefaults.standard.string(forKey: Self.performanceModeDefaultsKey),
           let savedPerf = ScanPerformanceMode(rawValue: savedPerfRaw) {
            self.performanceMode = savedPerf
        }

        let manager = ModelManager(appSupportDirectory: support)
        self.modelManager = manager
        let initialModel = manager.currentInstallState()
        self.modelState = initialModel
        self.stage = initialModel.isInstalled ? .pickFolder : .setupModel

        // Only pre-select demo-inbox when explicitly requested via SIFTIFY_DEMO_START=1 (never touch TCC folders at launch)
        if ProcessInfo.processInfo.environment["SIFTIFY_DEMO_START"] == "1",
           let demo = wsRoot?.appendingPathComponent("demo-inbox"),
           fm.fileExists(atPath: demo.path) {
            self.targetFolderURL = demo
        }

        manager.onStateChange = { [weak self] nextState in
            guard let self else { return }
            let wasDownloading = self.modelState.isDownloading
            withAnimation(.spring(response: 0.48, dampingFraction: 0.82)) {
                self.modelState = nextState
                if nextState.isInstalled && self.stage == .setupModel {
                    self.stage = .pickFolder
                }
            }
            if wasDownloading, case .installed = nextState {
                self.showToast("Private organizer is ready on your \(self.localChipName)!", isError: false)
                Task {
                    _ = await self.ensureEngineRunning()
                }
            }
        }

        loadUndoHistory()
        if targetFolderURL != nil {
            refreshCandidateCount()
        }
        startHealthPolling()

        if initialModel.isInstalled,
           ProcessInfo.processInfo.environment["SIFTIFY_AUTOSCAN"] == "1",
           self.targetFolderURL != nil {
            Task {
                self.startPreviewScan()
            }
        }
    }

    private static func detectLocalChipName() -> String {
        var size: Int = 0
        guard sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0) == 0, size > 0 else {
            return "Mac"
        }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("machdep.cpu.brand_string", &buffer, &size, nil, 0) == 0 else {
            return "Mac"
        }
        let raw = String(cString: buffer).trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.isEmpty ? "Mac" : raw
    }

    static func detectWorkspaceRoot() -> URL? {
        let fm = FileManager.default
        if let env = ProcessInfo.processInfo.environment["SIFTIFY_ROOT"], !env.isEmpty {
            let envURL = URL(fileURLWithPath: env)
            if fm.fileExists(atPath: envURL.appendingPathComponent("siftify.config.json").path) {
                return envURL
            }
        }

        var cur = Bundle.main.bundleURL.standardizedFileURL
        for _ in 0..<5 {
            let parent = cur.deletingLastPathComponent()
            if parent.path == cur.path { break }
            cur = parent
            if fm.fileExists(atPath: cur.appendingPathComponent("siftify.config.json").path) {
                return cur
            }
        }
        return nil
    }

    private static func loadInitialConfig(appSupportDir: URL, workspaceRoot: URL?) -> TidyConfig {
        let fm = FileManager.default
        let userConfigURL = appSupportDir.appendingPathComponent("siftify.config.json")

        var candidates: [URL] = [userConfigURL]
        if let ws = workspaceRoot {
            candidates.append(ws.appendingPathComponent("siftify.config.json"))
        }
        if let bundled = Bundle.main.url(forResource: "siftify.config", withExtension: "json") {
            candidates.append(bundled)
        }
        if let resDir = Bundle.main.resourceURL {
            candidates.append(resDir.appendingPathComponent("siftify.config.json"))
        }

        for url in candidates {
            if let data = try? Data(contentsOf: url),
               let decoded = try? JSONDecoder().decode(TidyConfig.self, from: data) {
                if !fm.fileExists(atPath: userConfigURL.path) {
                    try? data.write(to: userConfigURL, options: .atomic)
                }
                return decoded
            }
        }

        return TidyConfig(
            engineUrl: "http://127.0.0.1:8766",
            costs: CostsConfig(wrong: 2.2, deferCost: 1.0),
            folders: [:]
        )
    }

    var historyDirectoryURL: URL {
        appSupportDir.appendingPathComponent("history", isDirectory: true)
    }

    var demoInboxURL: URL? {
        guard let ws = workspaceRoot else { return nil }
        let url = ws.appendingPathComponent("demo-inbox", isDirectory: true)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    var selectedFolderDisplayName: String {
        targetFolderURL?.lastPathComponent ?? "Your Folder"
    }

    func tagRule(for key: String) -> TagRule? {
        guard var rule = config.folders[key] else { return nil }
        rule.key = key
        return rule
    }

    private var currentEvaluation: FlowEvaluatedSnapshot {
        let currentItems = items
        let currentConfig = config
        let currentWrongCost = wrongCost
        let rev = evaluationRevision

        if let cached = cachedEvaluation, cached.revision == rev {
            return cached
        }

        var evaluated: [(item: ScanItem, decision: EffectiveDecision)] = []
        evaluated.reserveCapacity(currentItems.count)

        var bucketed: [String: [(item: ScanItem, decision: EffectiveDecision)]] = [:]
        var stayingPut: [(item: ScanItem, decision: EffectiveDecision)] = []
        var moveTotal = 0

        for item in currentItems {
            let dec = item.evaluate(config: currentConfig, wrongCost: currentWrongCost)
            let pair = (item: item, decision: dec)
            evaluated.append(pair)
            if dec.shouldMove {
                moveTotal += 1
            }
            if dec.wouldAutoMove {
                bucketed[dec.tagKey, default: []].append(pair)
            } else {
                stayingPut.append(pair)
            }
        }

        let orderedTagKeys = currentConfig.sortedTags.map(\.key)
        let extraKeys = bucketed.keys.filter { !orderedTagKeys.contains($0) }.sorted()
        let allKeys = orderedTagKeys + extraKeys

        let stacks: [FolderStackGroup] = allKeys.compactMap { key in
            guard let entries = bucketed[key], !entries.isEmpty else { return nil }
            var rule = currentConfig.folders[key]
            rule?.key = key
            let title = rule?.path ?? key
            let palette = rule.map { TagPalette.forTag($0) } ?? .indigo
            let icon = rule.map { TagPalette.iconForTag($0) } ?? "folder.fill"

            var subCounts: [String: Int] = [:]
            for (_, dec) in entries where dec.shouldMove {
                let parts = dec.destinationRelPath.split(separator: "/")
                if parts.count >= 2 {
                    let subName = parts.dropFirst().joined(separator: " › ")
                    subCounts[subName, default: 0] += 1
                }
            }
            let pills = subCounts
                .map { SubfolderSummaryPill(name: $0.key, count: $0.value) }
                .sorted { a, b in
                    if a.count != b.count { return a.count > b.count }
                    return a.name.localizedStandardCompare(b.name) == .orderedAscending
                }

            return FolderStackGroup(
                tagKey: key,
                title: title,
                icon: icon,
                palette: palette,
                entries: entries,
                subfolderPills: pills,
                targetLabel: rule?.abbreviatedTargetLabel,
                isCustomTarget: rule?.hasCustomTargetFolder ?? false
            )
        }
        .sorted { a, b in
            if a.entries.count != b.entries.count {
                return a.entries.count > b.entries.count
            }
            return a.title.localizedStandardCompare(b.title) == .orderedAscending
        }

        let snapshot = FlowEvaluatedSnapshot(
            revision: rev,
            evaluatedItems: evaluated,
            folderStacks: stacks,
            stayingPutEntries: stayingPut,
            willMoveCount: moveTotal
        )
        cachedEvaluation = snapshot
        return snapshot
    }

    var evaluatedItems: [(item: ScanItem, decision: EffectiveDecision)] {
        currentEvaluation.evaluatedItems
    }

    var folderStacks: [FolderStackGroup] {
        currentEvaluation.folderStacks
    }

    var stayingPutEntries: [(item: ScanItem, decision: EffectiveDecision)] {
        currentEvaluation.stayingPutEntries
    }

    var willMoveCount: Int {
        currentEvaluation.willMoveCount
    }

    var keepingInPlaceCount: Int {
        items.count - willMoveCount
    }

    var enabledCategoryCount: Int {
        config.sortedTags.filter(\.isEnabled).count
    }

    var linkedMacFolderCount: Int {
        config.sortedTags.filter { $0.isEnabled && $0.hasCustomTargetFolder }.count
    }

    var hasAnyLinkedMacFolders: Bool {
        config.sortedTags.contains { $0.hasCustomTargetFolder }
    }

    var areOnlyLinkedFoldersEnabled: Bool {
        hasAnyLinkedMacFolders && config.sortedTags.allSatisfy { !$0.isEnabled || $0.hasCustomTargetFolder }
    }

    var orderedDestinationTags: [TagRule] {
        config.sortedTags.sorted { a, b in
            if a.isEnabled != b.isEnabled { return a.isEnabled && !b.isEnabled }
            if a.hasCustomTargetFolder != b.hasCustomTargetFolder {
                return a.hasCustomTargetFolder && !b.hasCustomTargetFolder
            }
            return false
        }
    }

    // MARK: - Model & Engine Lifecycle

    func startModelDownload() {
        toastMessage = nil
        modelManager.startDownload()
    }

    func cancelModelDownload() {
        modelManager.cancelDownload()
    }

    func revealModelInFinder() {
        if let url = modelState.installedURL {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(modelManager.modelsDirectory)
        }
    }

    func unloadEngineFromMemory() {
        cancelScan()
        service.stopServer()
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
            engineOnline = false
            isStartingEngine = false
            showToast("Paused local AI engine to free memory.", isError: false)
        }
    }

    func shutdown() {
        scanTask?.cancel()
        healthTimerTask?.cancel()
        toastDismissTask?.cancel()
        modelManager.cancelDownload()
        service.stopServer()
    }

    private func startHealthPolling() {
        healthTimerTask?.cancel()
        healthTimerTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if !self.isScanning,
                   self.engineOnline,
                   (CFAbsoluteTimeGetCurrent() - self.lastEngineActivityTime) > 60.0 {
                    self.service.stopServer()
                    withAnimation(.easeInOut(duration: 0.25)) {
                        self.engineOnline = false
                        self.isStartingEngine = false
                    }
                } else {
                    let ok = await self.service.checkHealth()
                    if self.engineOnline != ok {
                        withAnimation(.easeInOut(duration: 0.28)) {
                            self.engineOnline = ok
                            if ok { self.isStartingEngine = false }
                        }
                    }
                }
                try? await Task.sleep(nanoseconds: 2_500_000_000)
            }
        }
    }

    func ensureEngineRunning() async -> Bool {
        lastEngineActivityTime = CFAbsoluteTimeGetCurrent()
        let refreshedState = modelManager.currentInstallState()
        if !modelState.isDownloading {
            modelState = refreshedState
        }
        guard let modelURL = refreshedState.installedURL else {
            engineOnline = false
            isStartingEngine = false
            withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
                stage = .setupModel
            }
            return false
        }

        if await service.checkHealth() {
            engineOnline = true
            isStartingEngine = false
            return true
        }

        withAnimation(.easeInOut(duration: 0.25)) {
            isStartingEngine = true
        }

        do {
            try service.startEmbeddedServer(modelURL: modelURL, performanceMode: performanceMode)
        } catch {
            isStartingEngine = false
            showToast("Could not start local organizer engine: \(error.localizedDescription)", isError: true)
            return false
        }

        for _ in 0..<375 {
            if Task.isCancelled { break }
            try? await Task.sleep(nanoseconds: 40_000_000)
            if await service.checkHealth() {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.82)) {
                    engineOnline = true
                    isStartingEngine = false
                }
                return true
            }
            if !service.isProcessRunning {
                break
            }
        }

        isStartingEngine = false
        showToast("Local AI engine stopped unexpectedly. Try again in a moment.", isError: true)
        return false
    }

    // MARK: - Folder Selection & Navigation

    func refreshCandidateCount() {
        guard let folderSnapshot = targetFolderURL else {
            totalTopLevelFilesInFolder = 0
            return
        }
        let topNames = Set(config.folders.values.map(\.path))
        Task { [weak self] in
            let count = await Task.detached(priority: .utility) {
                Self.collectCandidateURLs(
                    in: folderSnapshot,
                    configuredTopFolders: topNames,
                    limit: nil
                ).count
            }.value
            guard let self, self.targetFolderURL == folderSnapshot else { return }
            withAnimation(.snappy(duration: 0.24)) {
                self.totalTopLevelFilesInFolder = count
            }
        }
    }

    nonisolated static func collectCandidateURLs(
        in folderURL: URL,
        configuredTopFolders: Set<String>,
        limit: Int?
    ) -> [URL] {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: folderURL,
            includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let files: [(url: URL, mtime: Date)] = entries.compactMap { url in
            let name = url.lastPathComponent
            if configuredTopFolders.contains(name) { return nil }
            let ext = url.pathExtension.lowercased()
            if Self.nonisolatedIgnoredExtensions.contains(ext) { return nil }
            guard let vals = try? url.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey]),
                  vals.isRegularFile == true else {
                return nil
            }
            return (url, vals.contentModificationDate ?? .distantPast)
        }.sorted { a, b in
            if a.mtime != b.mtime { return a.mtime > b.mtime }
            return a.url.lastPathComponent.localizedStandardCompare(b.url.lastPathComponent) == .orderedAscending
        }

        if let limit {
            return Array(files.prefix(limit)).map(\.url)
        }
        return files.map(\.url)
    }

    func selectFolder(_ url: URL, autoStart: Bool = false) {
        var isDir: ObjCBool = false
        let target: URL
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) {
            target = isDir.boolValue ? url : url.deletingLastPathComponent()
        } else {
            return
        }

        cancelScan()
        withAnimation(.spring(response: 0.46, dampingFraction: 0.82)) {
            targetFolderURL = target
            items = []
            inspectorTarget = nil
            if modelState.isInstalled {
                stage = .pickFolder
            }
        }

        if autoStart && modelState.isInstalled {
            startPreviewScan()
        }
    }

    func chooseFolderPanel() {
        let panel = NSOpenPanel()
        panel.title = "Choose a Folder to Sift"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if let existing = targetFolderURL {
            panel.directoryURL = existing
        }
        if panel.runModal() == .OK, let url = panel.url {
            selectFolder(url)
        }
    }

    func returnToHome() {
        cancelScan()
        withAnimation(.spring(response: 0.50, dampingFraction: 0.82)) {
            items = []
            inspectorTarget = nil
            stage = modelState.isInstalled ? .pickFolder : .setupModel
        }
        refreshCandidateCount()
    }

    // MARK: - Categories & Preferences

    func saveConfigToDisk() {
        let roundedWrong = (wrongCost * 100.0).rounded() / 100.0
        if abs(config.costs.wrong - roundedWrong) > 1e-9 {
            config.costs.wrong = roundedWrong
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(config) else { return }

        let userConfigURL = appSupportDir.appendingPathComponent("siftify.config.json")
        try? data.write(to: userConfigURL, options: .atomic)
    }

    func toggleCategory(_ key: String) {
        guard var tag = config.folders[key] else { return }
        let next = !tag.isEnabled
        if !next && enabledCategoryCount <= 1 {
            showToast("Keep at least one destination folder turned on.", isError: true)
            return
        }
        withAnimation(.spring(response: 0.36, dampingFraction: 0.80)) {
            tag.isEnabled = next
            if var subs = tag.subfolders {
                for sk in subs.keys {
                    subs[sk]?.isEnabled = next
                }
                tag.subfolders = subs
            }
            config.folders[key] = tag
        }
        saveConfigToDisk()
    }

    func openCustomizeList() {
        withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
            editingCategoryKey = nil
            customizePane = .list
            showCustomizeSheet = true
        }
    }

    func openEditorForCategory(_ key: String) {
        guard config.folders[key] != nil else { return }
        withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
            editingCategoryKey = key
            customizePane = .edit(key)
            showCustomizeSheet = true
        }
    }

    func closeCustomizeSheet() {
        withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
            editingCategoryKey = nil
            customizePane = .list
            showCustomizeSheet = false
        }
    }

    func stepBackCustomizeOrClose() {
        if customizePane != .list {
            editingCategoryKey = nil
            withAnimation(.spring(response: 0.36, dampingFraction: 0.82)) {
                customizePane = .list
            }
        } else {
            closeCustomizeSheet()
        }
    }

    var availableInspectorTargets: [FlowInspectorTarget] {
        var targets = folderStacks.map { FlowInspectorTarget.group($0.tagKey) }
        if !stayingPutEntries.isEmpty {
            targets.append(.stayingPut)
        }
        return targets
    }

    @discardableResult
    func stepInspectorTarget(delta: Int) -> Bool {
        let targets = availableInspectorTargets
        guard targets.count > 1, let current = inspectorTarget,
              let idx = targets.firstIndex(of: current) else {
            return false
        }
        let nextIndex = (idx + delta + targets.count) % targets.count
        withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
            inspectorTarget = targets[nextIndex]
        }
        return true
    }

    @discardableResult
    func handleEscapeOrCancel() -> Bool {
        if showPrivacySheet {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
                showPrivacySheet = false
            }
            return true
        }

        if showCustomizeSheet {
            stepBackCustomizeOrClose()
            return true
        }

        if inspectorTarget != nil {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
                inspectorTarget = nil
            }
            return true
        }

        switch stage {
        case .scanning:
            cancelScan()
            return true
        case .review, .completed:
            returnToHome()
            return true
        case .pickFolder:
            if toastMessage != nil {
                withAnimation(.easeOut(duration: 0.2)) {
                    toastMessage = nil
                }
                return true
            }
            return false
        case .setupModel:
            if modelState.isDownloading {
                cancelModelDownload()
                return true
            }
            return false
        }
    }

    private func handleStepBack(allowClosingCustomizeRoot: Bool) -> Bool {
        if showPrivacySheet {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
                showPrivacySheet = false
            }
            return true
        }

        if showCustomizeSheet {
            if customizePane != .list {
                stepBackCustomizeOrClose()
                return true
            } else if allowClosingCustomizeRoot {
                closeCustomizeSheet()
                return true
            }
            return false
        }

        if inspectorTarget != nil {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
                inspectorTarget = nil
            }
            return true
        }

        switch stage {
        case .review, .completed:
            returnToHome()
            return true
        default:
            return false
        }
    }

    func handleKeyDown(_ event: NSEvent) -> Bool {
        guard NSApp.modalWindow == nil else { return false }
        // Only skip when an AppKit NSMenu / drag loop is actively tracking
        guard RunLoop.current.currentMode != .eventTracking else { return false }

        let targetWin = event.window ?? NSApp.keyWindow ?? NSApp.mainWindow
        // Ignore NSPanels (NSOpenPanel, NSMenu popups, MenuBarExtra popover)
        if targetWin is NSPanel {
            return false
        }

        if let textView = targetWin?.firstResponder as? NSTextView, textView.hasMarkedText() {
            return false
        }

        let isEditingText = (targetWin?.firstResponder is NSText)
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let cmd = flags.contains(.command)
        let opt = flags.contains(.option)
        let ctrl = flags.contains(.control)
        let shift = flags.contains(.shift)
        let noMods = !cmd && !opt && !ctrl && !shift
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

        // 1. Escape (keyCode 53), ⌘., or Ctrl+[ — Step back in sub-pane, close active overlay, or go back a stage
        let isEscape = (event.keyCode == 53 && !cmd && !opt && !ctrl)
            || (cmd && !opt && !ctrl && !shift && chars == ".")
            || (ctrl && !cmd && !opt && !shift && chars == "[")
        if isEscape {
            if isEditingText {
                targetWin?.makeFirstResponder(nil)
            }
            return handleEscapeOrCancel()
        }

        // 2. ⌘, — Toggle Folders & Style studio
        if cmd && !opt && !ctrl && !shift && chars == "," {
            guard stage != .setupModel else { return false }
            targetWin?.makeFirstResponder(nil)
            if showPrivacySheet {
                withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
                    showPrivacySheet = false
                }
            }
            if showCustomizeSheet {
                closeCustomizeSheet()
            } else {
                openCustomizeList()
            }
            return true
        }

        // Let normal typing, cursor arrows, Backspace, ⌘Z, and ⌘Return flow into active TextFields
        guard !isEditingText else { return false }

        // 3. ⌘[ or Backspace (⌫, keyCode 51) — Step back
        if (cmd && !opt && !ctrl && !shift && chars == "[") || (event.keyCode == 51 && noMods) {
            return handleStepBack(allowClosingCustomizeRoot: cmd)
        }

        // 4. Left / Right Arrows (keyCode 123 / 124) — Step back in Customize sub-pane or cycle Inspector stacks
        if noMods && (event.keyCode == 123 || event.keyCode == 124) {
            let delta = event.keyCode == 123 ? -1 : 1
            if showPrivacySheet {
                return false
            }
            if showCustomizeSheet {
                if customizePane != .list && delta == -1 {
                    stepBackCustomizeOrClose()
                    return true
                }
                return false
            }
            if inspectorTarget != nil {
                return stepInspectorTarget(delta: delta)
            }
        }

        // 5. Return / Enter (keyCode 36 / 76)
        if event.keyCode == 36 || event.keyCode == 76 {
            if showPrivacySheet && noMods {
                withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
                    showPrivacySheet = false
                }
                return true
            }
            if showCustomizeSheet {
                if customizePane == .list && noMods {
                    closeCustomizeSheet()
                    return true
                }
                return false
            }
            if inspectorTarget != nil && noMods {
                withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
                    inspectorTarget = nil
                }
                return true
            }
            if noMods || (cmd && !opt && !ctrl && !shift) {
                switch stage {
                case .pickFolder:
                    if targetFolderURL == nil {
                        chooseFolderPanel()
                        return true
                    } else if totalTopLevelFilesInFolder > 0 {
                        startPreviewScan()
                        return true
                    }
                case .review:
                    if cmd && willMoveCount > 0 {
                        organizeSelectedFiles()
                        return true
                    }
                default:
                    break
                }
            }
        }

        // 6. Stage-level shortcuts when no modal overlay is open
        let hasOverlay = showPrivacySheet || showCustomizeSheet || inspectorTarget != nil
        if !hasOverlay {
            if cmd && !opt && !ctrl && !shift && chars == "z", lastUndoBatch != nil, !isScanning {
                undoLastSift()
                return true
            }

            if cmd && !opt && !ctrl && !shift && chars == "o", stage != .setupModel, !isScanning {
                chooseFolderPanel()
                return true
            }

            if cmd && !opt && !ctrl && !shift && chars == "r", !isScanning {
                if stage == .review || (stage == .pickFolder && targetFolderURL != nil && totalTopLevelFilesInFolder > 0) {
                    startPreviewScan()
                    return true
                }
            }

            if noMods && (stage == .pickFolder || stage == .review) {
                switch chars {
                case "1":
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.80)) { carefulness = .relaxed }
                    return true
                case "2":
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.80)) { carefulness = .balanced }
                    return true
                case "3":
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.80)) { carefulness = .careful }
                    return true
                default:
                    break
                }
            }
        }

        return false
    }

    func chooseDestinationFoldersFromMac() {
        let panel = NSOpenPanel()
        panel.title = "Choose Destination Folders"
        panel.message = "Pick one or more folders on your Mac where Siftify should put matching items."
        panel.prompt = "Add Folders"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            addDestinationFoldersFromURLs(panel.urls)
        }
    }

    func addDestinationFoldersFromURLs(_ urls: [URL]) {
        let fm = FileManager.default
        var addedNames: [String] = []
        var reEnabledNames: [String] = []

        for rawURL in urls {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: rawURL.path, isDirectory: &isDir), isDir.boolValue else {
                continue
            }
            let stdURL = rawURL.standardizedFileURL

            // If a folder rule already points to this exact Mac directory, just make sure it is active
            if let existingEntry = config.folders.first(where: { $0.value.resolvedCustomTargetURL == stdURL }) {
                let k = existingEntry.key
                var updated = existingEntry.value
                updated.isEnabled = true
                if var subs = updated.subfolders {
                    for sk in subs.keys { subs[sk]?.isEnabled = true }
                    updated.subfolders = subs
                }
                config.folders[k] = updated
                reEnabledNames.append(updated.path)
                continue
            }

            let profile = Self.inferSmartFolderProfile(for: stdURL)
            let key = Self.slugKey(from: profile.name, existing: Set(config.folders.keys))
            let rule = TagRule(
                key: key,
                path: profile.name,
                description: profile.description,
                enabled: true,
                icon: profile.icon,
                color: profile.color,
                order: max(1, config.folders.count + 1),
                subCostWrong: nil,
                subfolders: nil,
                targetPath: stdURL.path,
                useSubfolders: false
            )
            config.folders[key] = rule
            addedNames.append(profile.name)
        }

        guard !addedNames.isEmpty || !reEnabledNames.isEmpty else { return }

        withAnimation(.spring(response: 0.40, dampingFraction: 0.80)) {
            saveConfigToDisk()
        }

        if addedNames.count == 1 {
            let suffix = items.isEmpty ? "" : " · Re-scan to match into it"
            showToast("Added destination folder “\(addedNames[0])”\(suffix).", isError: false)
        } else if addedNames.count > 1 {
            let suffix = items.isEmpty ? "" : " · Re-scan to match into them"
            showToast("Added \(addedNames.count) destination folders\(suffix).", isError: false)
        } else if let first = reEnabledNames.first {
            showToast("Re-enabled “\(first)”.", isError: false)
        }
    }

    func chooseTargetFolderForCategory(_ key: String) {
        guard let rule = config.folders[key] else { return }
        let panel = NSOpenPanel()
        panel.title = "Choose Mac Folder for “\(rule.path)”"
        panel.message = "Select where Siftify should place items sorted into “\(rule.path)”."
        panel.prompt = "Choose Folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        if let current = rule.resolvedCustomTargetURL {
            panel.directoryURL = current
        }
        if panel.runModal() == .OK, let chosen = panel.url {
            setCategoryTargetFolder(key, url: chosen)
        }
    }

    func setCategoryTargetFolder(_ key: String, url: URL?) {
        guard var rule = config.folders[key] else { return }
        withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
            if let url {
                rule.targetPath = url.standardizedFileURL.path
                rule.isEnabled = true
                if var subs = rule.subfolders {
                    for sk in subs.keys { subs[sk]?.isEnabled = true }
                    rule.subfolders = subs
                }
            } else {
                rule.targetPath = nil
            }
            config.folders[key] = rule
        }
        saveConfigToDisk()
        if let url {
            showToast("“\(rule.path)” now puts items in \(TagRule.abbreviatePath(url.path)).", isError: false)
        } else {
            showToast("“\(rule.path)” will use a subfolder inside the scanned folder.", isError: false)
        }
    }

    func toggleOnlyLinkedMacFolders() {
        guard hasAnyLinkedMacFolders else { return }
        let switchToOnlyLinked = !areOnlyLinkedFoldersEnabled
        withAnimation(.spring(response: 0.38, dampingFraction: 0.80)) {
            for key in Array(config.folders.keys) {
                guard var tag = config.folders[key] else { continue }
                let next = switchToOnlyLinked ? tag.hasCustomTargetFolder : true
                tag.isEnabled = next
                if var subs = tag.subfolders {
                    for sk in subs.keys { subs[sk]?.isEnabled = next }
                    tag.subfolders = subs
                }
                config.folders[key] = tag
            }
        }
        saveConfigToDisk()
        showToast(
            switchToOnlyLinked
                ? "Sorting exclusively into your chosen Mac folders."
                : "Enabled smart preset categories alongside your Mac folders.",
            isError: false
        )
    }

    func addCustomCategory(
        name: String,
        description: String,
        icon: String,
        color: String,
        targetPath: String? = nil,
        useSubfolders: Bool = false
    ) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanDesc = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty, !cleanDesc.isEmpty else { return }

        let cleanTarget = targetPath?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTarget = (cleanTarget?.isEmpty == false) ? cleanTarget : nil

        let key = Self.slugKey(from: cleanName, existing: Set(config.folders.keys))
        let rule = TagRule(
            key: key,
            path: cleanName,
            description: cleanDesc,
            enabled: true,
            icon: icon,
            color: color,
            order: config.folders.count + 10,
            subCostWrong: nil,
            subfolders: nil,
            targetPath: resolvedTarget,
            useSubfolders: useSubfolders
        )
        withAnimation(.spring(response: 0.40, dampingFraction: 0.80)) {
            config.folders[key] = rule
        }
        saveConfigToDisk()
        showToast("Added “\(cleanName)” destination folder.", isError: false)
    }

    func updateCategory(
        key: String,
        name: String,
        description: String,
        icon: String,
        color: String,
        targetPath: String?,
        useSubfolders: Bool
    ) {
        guard var rule = config.folders[key] else { return }
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanDesc = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty, !cleanDesc.isEmpty else { return }

        let cleanTarget = targetPath?.trimmingCharacters(in: .whitespacesAndNewlines)
        withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
            rule.path = cleanName
            rule.description = cleanDesc
            rule.icon = icon
            rule.color = color
            rule.targetPath = (cleanTarget?.isEmpty == false) ? cleanTarget : nil
            rule.useSubfolders = useSubfolders
            config.folders[key] = rule
        }
        saveConfigToDisk()
        showToast("Updated “\(cleanName)”.", isError: false)
    }

    func removeCustomCategory(_ key: String) {
        guard let rule = config.folders[key], !rule.isBuiltInCategory else { return }
        if rule.isEnabled && enabledCategoryCount <= 1 {
            // Re-enable first built-in category so at least 1 destination stays active
            if let fallbackKey = TidyConfig.builtInOrder.first(where: { config.folders[$0] != nil }) {
                config.folders[fallbackKey]?.isEnabled = true
            }
        }
        withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
            config.folders.removeValue(forKey: key)
            if editingCategoryKey == key {
                editingCategoryKey = nil
            }
        }
        saveConfigToDisk()
        showToast("Removed “\(rule.path)”.", isError: false)
    }

    private static func inferSmartFolderProfile(for url: URL) -> (name: String, description: String, icon: String, color: String) {
        let rawName = url.lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
        let folderName = rawName.isEmpty ? "Selected Folder" : rawName
        let lower = folderName.lowercased()

        let (icon, color, baseHint): (String, String, String) = {
            if lower.contains("tax") || lower.contains("invoice") || lower.contains("receipt") || lower.contains("bill") || lower.contains("finance") || lower.contains("bank") || lower.contains("budget") {
                return ("creditcard.fill", TagPalette.emerald.rawValue, "Invoices, receipts, tax forms, billing statements, and financial records")
            }
            if lower.contains("3d") || lower.contains("stl") || lower.contains("print") || lower.contains("cad") || lower.contains("mesh") || lower.contains("slicer") {
                return ("cube.transparent.fill", TagPalette.cyan.rawValue, "3D printable meshes, CAD models, slicer projects, .stl, .3mf, .step, and .obj files")
            }
            if lower.contains("fpv") || lower.contains("drone") || lower.contains("betaflight") || lower.contains("whoop") || lower.contains("blackbox") || lower.contains("quad") {
                return ("airplane.circle.fill", TagPalette.orange.rawValue, "RC FPV hobby files, Betaflight CLI dumps, flight controller pinouts, firmware, and Blackbox logs")
            }
            if lower.contains("screen") || lower.contains("snip") || lower.contains("shot") || lower.contains("capture") {
                return ("camera.viewfinder", TagPalette.purple.rawValue, "Screen captures, UI snips, window screenshots, and visual clips")
            }
            if lower.contains("photo") || lower.contains("pic") || lower.contains("image") || lower.contains("wallpaper") || lower.contains("video") || lower.contains("movie") || lower.contains("media") || lower.contains("art") || lower.contains("design") {
                return ("photo.on.rectangle.angled", TagPalette.pink.rawValue, "Photos, camera images, graphics, artwork, wallpapers, and media clips")
            }
            if lower.contains("music") || lower.contains("audio") || lower.contains("sound") || lower.contains("podcast") || lower.contains("voice") {
                return ("waveform", TagPalette.amber.rawValue, "Audio recordings, music tracks, sound samples, and voice memos")
            }
            if lower.contains("code") || lower.contains("dev") || lower.contains("script") || lower.contains("git") || lower.contains("config") || lower.contains("repo") {
                return ("chevron.left.forwardslash.chevron.right", TagPalette.teal.rawValue, "Source code, scripts, developer configs, JSON/YAML data, and technical logs")
            }
            if lower.contains("install") || lower.contains("dmg") || lower.contains("pkg") || lower.contains("archive") || lower.contains("zip") || lower.contains("app") || lower.contains("backup") {
                return ("shippingbox.fill", TagPalette.blue.rawValue, "macOS app installers, disk images, .dmg, .pkg, and compressed archives")
            }
            if lower.contains("book") || lower.contains("paper") || lower.contains("study") || lower.contains("research") || lower.contains("read") || lower.contains("ebook") || lower.contains("course") || lower.contains("school") {
                return ("book.closed.fill", TagPalette.indigo.rawValue, "Ebooks, research papers, study materials, guides, and reading PDFs")
            }
            if lower.contains("work") || lower.contains("client") || lower.contains("contract") || lower.contains("project") || lower.contains("resume") || lower.contains("cv") || lower.contains("career") || lower.contains("legal") {
                return ("briefcase.fill", TagPalette.blue.rawValue, "Work documents, client deliverables, contracts, proposals, and career files")
            }
            if lower.contains("travel") || lower.contains("trip") || lower.contains("ticket") || lower.contains("flight") || lower.contains("booking") || lower.contains("hotel") {
                return ("ticket.fill", TagPalette.rose.rawValue, "Boarding passes, event tickets, travel itineraries, and booking confirmations")
            }
            return ("folder.fill", TagPalette.indigo.rawValue, "Files, documents, and items belonging in “\(folderName)”")
        }()

        // Peek locally at up to 24 existing entries inside the chosen folder to enrich clues automatically
        var extCounts: [String: Int] = [:]
        var sampleNames: [String] = []
        if let entries = try? FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) {
            for itemURL in entries.prefix(24) {
                let name = itemURL.lastPathComponent
                let ext = itemURL.pathExtension.lowercased()
                if !ext.isEmpty {
                    extCounts[ext, default: 0] += 1
                }
                if sampleNames.count < 3 && name.count <= 36 {
                    sampleNames.append(name)
                }
            }
        }

        let topExts = extCounts.sorted { $0.value > $1.value }.prefix(4).map { ".\($0.key)" }
        var extraParts: [String] = []
        if !topExts.isEmpty {
            extraParts.append("typical formats: \(topExts.joined(separator: ", "))")
        }
        if !sampleNames.isEmpty {
            extraParts.append("examples: \(sampleNames.joined(separator: ", "))")
        }

        let fullDesc = extraParts.isEmpty
            ? "\(baseHint)."
            : "\(baseHint) (\(extraParts.joined(separator: "; ")))."
        return (folderName, String(fullDesc.prefix(220)), icon, color)
    }

    func restoreDefaultCategories() {
        guard let bundled = Bundle.main.url(forResource: "siftify.config", withExtension: "json")
                ?? Bundle.main.resourceURL?.appendingPathComponent("siftify.config.json"),
              let data = try? Data(contentsOf: bundled),
              let defaults = try? JSONDecoder().decode(TidyConfig.self, from: data) else {
            return
        }
        withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) {
            config = defaults
            carefulness = .balanced
            wrongCost = CarefulnessPreset.balanced.wrongCost
        }
        saveConfigToDisk()
        showToast("Restored default folder categories.", isError: false)
    }

    private static func slugKey(from label: String, existing: Set<String>) -> String {
        let base = label.lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: "_", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        let stem = base.isEmpty ? "custom_folder" : String(base.prefix(28))
        if !existing.contains(stem) { return stem }
        var idx = 2
        while existing.contains("\(stem)_\(idx)") { idx += 1 }
        return "\(stem)_\(idx)"
    }

    // MARK: - Live Preview Scan

    func startPreviewScan() {
        cancelScan()
        guard modelManager.currentInstallState().isInstalled else {
            modelState = modelManager.currentInstallState()
            withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
                stage = .setupModel
            }
            return
        }

        guard let folderSnapshot = targetFolderURL else {
            chooseFolderPanel()
            return
        }

        let scopeLimit = scanScope.limit
        let cfgSnapshot = config
        let costSnapshot = wrongCost
        let topNames = Set(cfgSnapshot.folders.values.map(\.path))
        saveConfigToDisk()

        withAnimation(.spring(response: 0.48, dampingFraction: 0.82)) {
            items = []
            inspectorTarget = nil
            isScanning = true
            scanProgressCurrent = 0
            scanProgressTotal = max(1, totalTopLevelFilesInFolder)
            currentScanningFilename = "Preparing folder…"
            currentScanningClue = "Inspecting loose files…"
            currentScanningPath = folderSnapshot.path
            stage = .scanning
        }

        scanTask = Task { [weak self] in
            guard let self else { return }
            let urls = await Task.detached(priority: .userInitiated) {
                Self.collectCandidateURLs(
                    in: folderSnapshot,
                    configuredTopFolders: topNames,
                    limit: scopeLimit
                )
            }.value

            guard !Task.isCancelled else {
                await MainActor.run { self.isScanning = false }
                return
            }

            await MainActor.run {
                self.totalTopLevelFilesInFolder = scopeLimit == nil ? urls.count : max(self.totalTopLevelFilesInFolder, urls.count)
                self.scanProgressTotal = max(1, urls.count)
            }

            guard !urls.isEmpty else {
                await MainActor.run {
                    withAnimation(.spring(response: 0.46, dampingFraction: 0.82)) {
                        self.isScanning = false
                        self.stage = .pickFolder
                    }
                    self.showToast("\(folderSnapshot.lastPathComponent) is already organized — no loose files found!", isError: false)
                }
                return
            }

            do {
                try await ScanPipelineCoordinator.execute(
                    urls: urls,
                    config: cfgSnapshot,
                    wrongCost: costSnapshot,
                    service: self.service,
                    ensureEngineReady: { [weak self] in
                        guard let self else { return false }
                        return await self.ensureEngineRunning()
                    }
                ) { [weak self] update in
                    guard let self else { return }
                    if !update.activeFilename.isEmpty {
                        self.currentScanningFilename = update.activeFilename
                        self.currentScanningPath = update.activePath
                        self.currentScanningClue = update.activeClue
                    }
                    if let updatedItems = update.orderedItems {
                        self.items = updatedItems
                        self.scanProgressCurrent = update.completedCount
                        self.lastEngineActivityTime = CFAbsoluteTimeGetCurrent()
                    }
                }
            } catch {
                if !(Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled) {
                    await MainActor.run {
                        self.showToast("Stopped while reading folder: \(error.localizedDescription)", isError: true)
                    }
                }
            }

            guard !Task.isCancelled else {
                await MainActor.run { self.isScanning = false }
                return
            }

            await MainActor.run {
                withAnimation(.spring(response: 0.50, dampingFraction: 0.82)) {
                    self.isScanning = false
                    self.currentScanningFilename = ""
                    self.currentScanningClue = ""
                    self.stage = self.items.isEmpty ? .pickFolder : .review
                }
            }
        }
    }

    func cancelScan() {
        scanTask?.cancel()
        scanTask = nil
        if isScanning {
            isScanning = false
            currentScanningFilename = ""
            currentScanningClue = ""
            if items.isEmpty {
                stage = modelState.isInstalled ? .pickFolder : .setupModel
            } else {
                stage = .review
            }
        }
    }

    // MARK: - Stack & Per-File Overrides

    func toggleGroupSelection(_ tagKey: String) {
        guard let group = folderStacks.first(where: { $0.tagKey == tagKey }) else { return }
        let targetInclude = !group.isAllSelected
        let ids = Set(group.entries.map { $0.item.id })
        withAnimation(.spring(response: 0.36, dampingFraction: 0.80)) {
            for idx in items.indices where ids.contains(items[idx].id) {
                items[idx].manualIncludeOverride = targetInclude
            }
        }
    }

    func toggleItemMove(_ id: String) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        let dec = items[idx].evaluate(config: config, wrongCost: wrongCost)
        withAnimation(.spring(response: 0.32, dampingFraction: 0.80)) {
            items[idx].manualIncludeOverride = !dec.shouldMove
        }
    }

    func setManualDestination(itemID: String, relPath: String?, tagKey: String?) {
        guard let idx = items.firstIndex(where: { $0.id == itemID }) else { return }
        withAnimation(.spring(response: 0.38, dampingFraction: 0.80)) {
            items[idx].manualCustomFolderURLPath = nil
            items[idx].manualDestinationRelPath = relPath
            items[idx].manualTagKey = tagKey
            if relPath == "__leave__" {
                items[idx].manualIncludeOverride = false
            } else if relPath != nil {
                items[idx].manualIncludeOverride = true
            } else {
                items[idx].manualIncludeOverride = nil
            }
        }
    }

    func chooseCustomFolderForItem(_ itemID: String) {
        guard let idx = items.firstIndex(where: { $0.id == itemID }) else { return }
        let panel = NSOpenPanel()
        panel.title = "Choose Folder for “\(items[idx].xray.filename)”"
        panel.prompt = "Choose Folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let chosen = panel.url {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.80)) {
                items[idx].manualCustomFolderURLPath = chosen.standardizedFileURL.path
                items[idx].manualDestinationRelPath = nil
                items[idx].manualIncludeOverride = true
            }
        }
    }

    // MARK: - Organize & Undo

    func organizeSelectedFiles() {
        guard let folderURL = targetFolderURL else { return }
        let fm = FileManager.default
        let pairsToMove = evaluatedItems.filter { $0.decision.shouldMove }
        guard !pairsToMove.isEmpty else { return }

        var moveRecords: [MoveRecord] = []
        var countsByPath: [String: (tagKey: String, count: Int, folderURL: URL)] = [:]

        for (item, dec) in pairsToMove {
            let srcURL = URL(fileURLWithPath: item.xray.path)
            guard fm.fileExists(atPath: srcURL.path) else { continue }
            let destDir = dec.resolvedDestinationDirectory(in: folderURL, config: config)
            // Guard against moving a file into the exact folder it already lives in
            if srcURL.deletingLastPathComponent().standardizedFileURL == destDir.standardizedFileURL {
                continue
            }
            try? fm.createDirectory(at: destDir, withIntermediateDirectories: true)
            let destURL = Self.uniqueDestinationURL(in: destDir, filename: item.xray.filename)
            let displayPath = dec.displayDestinationLabel(config: config)
            do {
                try fm.moveItem(at: srcURL, to: destURL)
                let keyCombo = dec.subtagKey.map { "\(dec.tagKey)/\($0)" } ?? dec.tagKey
                moveRecords.append(
                    MoveRecord(
                        from: srcURL.path,
                        to: destURL.path,
                        folderKey: keyCombo,
                        folderPath: displayPath,
                        confidence: dec.confidence
                    )
                )
                let prev = countsByPath[displayPath]?.count ?? 0
                countsByPath[displayPath] = (dec.tagKey, prev + 1, destDir)
            } catch {
                showToast("Could not move \(item.xray.filename): \(error.localizedDescription)", isError: true)
            }
        }

        guard !moveRecords.isEmpty else { return }

        let historyDir = historyDirectoryURL
        try? fm.createDirectory(at: historyDir, withIntermediateDirectories: true)
        let iso = ISO8601DateFormatter().string(from: Date())
        let batch = UndoBatch(timestamp: iso, targetDir: folderURL.path, moves: moveRecords)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        if let data = try? encoder.encode(batch) {
            try? data.write(to: historyDir.appendingPathComponent("latest.json"), options: .atomic)
            let ts = Int(Date().timeIntervalSince1970 * 1000)
            try? data.write(to: historyDir.appendingPathComponent("run-\(ts).json"), options: .atomic)
        }

        let organizedFolders = countsByPath.map { relPath, info in
            OrganizedFolderCount(
                relPath: relPath,
                tagKey: info.tagKey,
                count: info.count,
                folderURL: info.folderURL
            )
        }.sorted { a, b in
            if a.count != b.count { return a.count > b.count }
            return a.relPath.localizedStandardCompare(b.relPath) == .orderedAscending
        }

        let summary = CompletionSummary(
            movedCount: moveRecords.count,
            untouchedCount: max(0, items.count - moveRecords.count),
            rootFolderName: folderURL.lastPathComponent,
            rootFolderURL: folderURL,
            folders: organizedFolders,
            sampleMovedPaths: Array(moveRecords.prefix(5).map(\.to))
        )

        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.58) {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }

        withAnimation(.spring(response: 0.52, dampingFraction: 0.74)) {
            inspectorTarget = nil
            items = []
            lastUndoBatch = batch
            stage = .completed(summary)
        }
        refreshCandidateCount()
    }

    func undoLastSift() {
        loadUndoHistory()
        guard let batch = lastUndoBatch else {
            showToast("Nothing recent to undo.", isError: true)
            return
        }
        let fm = FileManager.default
        var restored = 0
        var touchedDirs = Set<URL>()

        for m in batch.moves {
            let fromURL = URL(fileURLWithPath: m.from)
            let toURL = URL(fileURLWithPath: m.to)
            if fm.fileExists(atPath: toURL.path) && !fm.fileExists(atPath: fromURL.path) {
                touchedDirs.insert(toURL.deletingLastPathComponent())
                if (try? fm.moveItem(at: toURL, to: fromURL)) != nil {
                    restored += 1
                }
            }
        }

        let stopRoot = URL(fileURLWithPath: batch.targetDir).standardizedFileURL
        let customRoots = config.folders.values.compactMap(\.resolvedCustomTargetURL)
        for dir in touchedDirs {
            Self.pruneEmptyDirsUpTo(leaf: dir, stopAt: stopRoot)
            for cRoot in customRoots {
                Self.pruneEmptyDirsUpTo(leaf: dir, stopAt: cRoot)
            }
        }

        let latestURL = historyDirectoryURL.appendingPathComponent("latest.json")
        try? fm.removeItem(at: latestURL)

        withAnimation(.spring(response: 0.48, dampingFraction: 0.82)) {
            lastUndoBatch = nil
            if case .completed = stage {
                stage = .pickFolder
            }
        }
        refreshCandidateCount()
        showToast("Put \(restored) file\(restored == 1 ? "" : "s") right back in \(stopRoot.lastPathComponent).", isError: false)
    }

    func loadUndoHistory() {
        let latestURL = historyDirectoryURL.appendingPathComponent("latest.json")
        if let data = try? Data(contentsOf: latestURL),
           let batch = try? JSONDecoder().decode(UndoBatch.self, from: data),
           !batch.moves.isEmpty {
            lastUndoBatch = batch
        } else {
            lastUndoBatch = nil
        }
    }

    func revealInFinder(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    func openFile(_ path: String) {
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    func showToast(_ message: String, isError: Bool) {
        toastDismissTask?.cancel()
        withAnimation(.spring(response: 0.38, dampingFraction: 0.80)) {
            toastMessage = message
            toastIsError = isError
        }
        toastDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            guard !Task.isCancelled, let self else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                self.toastMessage = nil
            }
        }
    }

    private static func uniqueDestinationURL(in dir: URL, filename: String) -> URL {
        let fm = FileManager.default
        let ns = filename as NSString
        let ext = ns.pathExtension
        let stem = ns.deletingPathExtension
        var candidate = dir.appendingPathComponent(filename)
        var counter = 1
        while fm.fileExists(atPath: candidate.path) {
            let nextName = ext.isEmpty ? "\(stem) (\(counter))" : "\(stem) (\(counter)).\(ext)"
            candidate = dir.appendingPathComponent(nextName)
            counter += 1
        }
        return candidate
    }

    private static func pruneEmptyDirsUpTo(leaf: URL, stopAt: URL) {
        let fm = FileManager.default
        var cur = leaf.standardizedFileURL
        while cur.path != stopAt.path && cur.path.hasPrefix(stopAt.path + "/") {
            if let contents = try? fm.contentsOfDirectory(atPath: cur.path), contents.isEmpty {
                try? fm.removeItem(at: cur)
                cur = cur.deletingLastPathComponent()
            } else {
                break
            }
        }
    }
}
