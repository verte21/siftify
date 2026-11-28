import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct FlowMainView: View {
    @Bindable var store: FlowStore
    @Namespace private var glassNamespace
    @State private var isDropTargeted: Bool = false

    var body: some View {
        ZStack {
            GlassWindowConfigurator()
                .frame(width: 0, height: 0)

            LivingAuroraBackdrop(stage: store.stage, isDropTargeted: isDropTargeted)

            VStack(spacing: 0) {
                topHeaderBar
                    .padding(.top, 12)
                    .padding(.horizontal, 22)
                    .padding(.bottom, 8)

                ZStack {
                    switch store.stage {
                    case .setupModel:
                        FlowModelSetupStageView(store: store)
                            .transition(.asymmetric(
                                insertion: .opacity.combined(with: .scale(scale: 0.95)),
                                removal: .opacity.combined(with: .scale(scale: 1.03))
                            ))

                    case .pickFolder:
                        FlowHomeStageView(
                            store: store,
                            namespace: glassNamespace,
                            isDropTargeted: isDropTargeted
                        )
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.96)),
                            removal: .opacity.combined(with: .scale(scale: 0.96))
                        ))

                    case .scanning:
                        FlowScanningStageView(store: store)
                            .transition(.asymmetric(
                                insertion: .opacity.combined(with: .scale(scale: 0.95)),
                                removal: .opacity.combined(with: .scale(scale: 1.03))
                            ))

                    case .review:
                        FlowReviewStageView(store: store, namespace: glassNamespace)
                            .transition(.asymmetric(
                                insertion: .opacity.combined(with: .move(edge: .bottom)),
                                removal: .opacity
                            ))

                    case .completed(let summary):
                        FlowCompletedStageView(store: store, summary: summary)
                            .transition(.asymmetric(
                                insertion: .opacity.combined(with: .scale(scale: 0.92)),
                                removal: .opacity
                            ))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .ignoresSafeArea(.container, edges: .top)

            if let toast = store.toastMessage {
                VStack {
                    toastBanner(toast)
                        .padding(.top, 56)
                        .transition(.move(edge: .top).combined(with: .opacity))
                    Spacer()
                }
                .zIndex(20)
            }

            if let target = store.inspectorTarget {
                FlowStackDetailOverlay(store: store, target: target) {
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
                        store.inspectorTarget = nil
                    }
                }
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                .zIndex(30)
            }

            if store.showCustomizeSheet {
                FlowCustomizeOverlay(store: store) {
                    store.closeCustomizeSheet()
                }
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                .zIndex(40)
            }

            if store.showPrivacySheet {
                FlowPrivacyOverlay(store: store) {
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
                        store.showPrivacySheet = false
                    }
                }
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                .zIndex(50)
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .preferredColorScheme(.dark)
        .onExitCommand {
            _ = store.handleEscapeOrCancel()
        }
        .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted) { providers in
            guard let first = providers.first else { return false }
            _ = first.loadObject(ofClass: URL.self) { url, _ in
                if let url {
                    DispatchQueue.main.async {
                        store.selectFolder(url)
                    }
                }
            }
            return true
        }
    }

    private var topHeaderBar: some View {
        HStack(spacing: 12) {
            // Leave room for macOS window traffic lights on the leading edge
            Color.clear
                .frame(width: 64, height: 28)

            HStack(spacing: 9) {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.30, green: 0.62, blue: 0.98),
                                    Color(red: 0.16, green: 0.84, blue: 0.72)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 26, height: 26)
                        .shadow(color: Color(red: 0.22, green: 0.72, blue: 0.94).opacity(0.45), radius: 8)

                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(.white)
                }

                Text("Siftify")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)

                privacyStatusPill
            }

            Spacer()

            if let undo = store.lastUndoBatch, !store.isScanning {
                Button {
                    store.undoLastSift()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Undo (\(undo.moves.count))")
                            .font(.system(size: 12, weight: .semibold))
                            .contentTransition(.numericText())
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                }
                .buttonStyle(TranslucentGlassButtonStyle())
                .help("Put the last organized batch of files right back (⌘Z)")
            }

            Button {
                store.openCustomizeList()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text("Folders & Style")
                        .font(.system(size: 12, weight: .semibold))
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 6)
            }
            .buttonStyle(TranslucentGlassButtonStyle())
            .help("Manage destination folders & sorting style (⌘,)")
        }
    }

    private var privacyStatusPill: some View {
        Button {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
                store.showPrivacySheet = true
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(statusDotColor)

                Text(statusLabelText)
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.86))
                    .lineLimit(1)

                Image(systemName: "info.circle")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.45))
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 4.5)
            .background(
                Capsule(style: .continuous)
                    .fill(statusDotColor.opacity(0.11))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(statusDotColor.opacity(0.35), lineWidth: 0.9)
                    )
            )
        }
        .buttonStyle(.plain)
        .help("Click to see how Siftify runs 100% offline on your Mac")
    }

    private var statusDotColor: Color {
        if store.engineOnline {
            return Color(red: 0.20, green: 0.90, blue: 0.58)
        }
        if store.isStartingEngine || store.modelState.isDownloading {
            return Color(red: 0.98, green: 0.74, blue: 0.24)
        }
        return Color(red: 0.34, green: 0.80, blue: 0.98)
    }

    private var statusLabelText: String {
        if store.isStartingEngine {
            return "Waking Up \(store.localChipName)…"
        }
        if store.engineOnline {
            return "On Your \(store.localChipName) · Offline"
        }
        if store.modelState.isDownloading {
            return "Setting Up Local AI…"
        }
        return "On Your \(store.localChipName) · Private"
    }

    private func toastBanner(_ text: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: store.toastIsError ? "exclamationmark.circle.fill" : "sparkles")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(
                    store.toastIsError
                        ? Color(red: 0.98, green: 0.62, blue: 0.26)
                        : Color(red: 0.24, green: 0.90, blue: 0.66)
                )

            Text(text)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.white)

            Button {
                withAnimation(.easeOut(duration: 0.2)) {
                    store.toastMessage = nil
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.55))
                    .padding(.leading, 4)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .glassSurface(
            cornerRadius: 999,
            tint: store.toastIsError ? .orange : .mint,
            tintOpacity: 0.08,
            borderOpacity: 0.38,
            isHighlighted: true
        )
    }
}

// MARK: - Stage 0: First-Launch Friendly Setup

struct FlowModelSetupStageView: View {
    @Bindable var store: FlowStore

    var body: some View {
        VStack(spacing: 24) {
            ZStack {
                Circle()
                    .fill(Color(red: 0.24, green: 0.68, blue: 0.98).opacity(0.16))
                    .frame(width: 98, height: 98)

                Circle()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.30, green: 0.54, blue: 0.98),
                                Color(red: 0.14, green: 0.80, blue: 0.74)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 72, height: 72)
                    .shadow(color: Color(red: 0.20, green: 0.70, blue: 0.95).opacity(0.5), radius: 16)

                Image(systemName: "wand.and.stars")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 110, height: 110)

            VStack(spacing: 9) {
                Text("Meet Your On-Device File Organizer")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)

                Text("One quick download installs Siftify’s local classifier onto your \(store.localChipName). After this, it works even with Wi-Fi off — your files never touch the cloud.")
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.72))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 460)
                    .lineSpacing(3)
            }

            HStack(spacing: 10) {
                featureBadge(icon: "cpu.fill", label: "Runs on \(store.localChipName)")
                featureBadge(icon: "wifi.slash", label: "Works Offline")
                featureBadge(icon: "arrow.uturn.backward.circle.fill", label: "1-Click Undo")
            }

            switch store.modelState {
            case .downloading(let downloaded, let total, let speed):
                let fraction = min(1.0, max(0.0, Double(downloaded) / Double(max(1, total))))
                let pct = Int((fraction * 100.0).rounded())
                let dlStr = ByteCountFormatter.string(fromByteCount: downloaded, countStyle: .file)
                let totStr = ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
                let speedMB = speed / (1024.0 * 1024.0)

                VStack(spacing: 12) {
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.10))
                            .frame(width: 340, height: 10)

                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.26, green: 0.64, blue: 0.98),
                                        Color(red: 0.18, green: 0.88, blue: 0.68)
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(14, 340 * fraction), height: 10)
                            .animation(.easeOut(duration: 0.22), value: fraction)
                    }

                    HStack(spacing: 6) {
                        Text("\(pct)% · \(dlStr) of \(totStr)")
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.88))
                            .contentTransition(.numericText())

                        if speedMB >= 0.1 {
                            Text(String(format: "· %.1f MB/s", speedMB))
                                .font(.system(size: 12, design: .rounded))
                                .foregroundStyle(.white.opacity(0.55))
                        }
                    }

                    Button {
                        store.cancelModelDownload()
                    } label: {
                        Text("Pause Download")
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 7)
                    }
                    .buttonStyle(TranslucentGlassButtonStyle())
                }

            case .failed(let err):
                VStack(spacing: 12) {
                    Text(err)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color(red: 0.98, green: 0.66, blue: 0.30))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 400)

                    Button {
                        store.startModelDownload()
                    } label: {
                        Label("Try Download Again", systemImage: "arrow.clockwise")
                            .font(.system(size: 14.5, weight: .bold, design: .rounded))
                            .padding(.horizontal, 26)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(GlowActionButtonStyle())
                }

            case .notInstalled, .installed:
                Button {
                    store.startModelDownload()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 16, weight: .semibold))
                        Text("Install Offline AI on This Mac (1.7 GB)")
                            .font(.system(size: 14.5, weight: .bold, design: .rounded))
                    }
                    .padding(.horizontal, 26)
                    .padding(.vertical, 13)
                }
                .buttonStyle(GlowActionButtonStyle())
            }
        }
        .padding(.horizontal, 42)
        .padding(.vertical, 38)
        .frame(maxWidth: 560)
        .glassSurface(
            cornerRadius: 30,
            tint: Color(red: 0.24, green: 0.58, blue: 0.98),
            tintOpacity: 0.05,
            borderOpacity: 0.34,
            isHighlighted: true
        )
        .padding(24)
    }

    private func featureBadge(icon: String, label: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color(red: 0.32, green: 0.84, blue: 0.96))
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.80))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            Capsule()
                .fill(Color.white.opacity(0.06))
                .overlay(
                    Capsule()
                        .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8)
                )
        )
    }
}

// MARK: - Stage 1: Home / Drop Portal

struct FlowHomeStageView: View {
    @Bindable var store: FlowStore
    let namespace: Namespace.ID
    let isDropTargeted: Bool

    @State private var isDestinationDropTargeted: Bool = false

    private var portalIconImage: NSImage {
        if let folderURL = store.targetFolderURL {
            return FileIconCache.shared.icon(forPath: folderURL.path)
        }
        return NSWorkspace.shared.icon(for: .folder)
    }

    private var portalHeadline: String {
        if isDropTargeted && !isDestinationDropTargeted {
            return "Drop Folder to Sift"
        }
        if let folderURL = store.targetFolderURL {
            return "Sift \(folderURL.lastPathComponent)"
        }
        return "Pick or Drop a Folder to Sift"
    }

    private var portalSubtitle: String {
        guard store.targetFolderURL != nil else {
            return "Drag any messy folder here, or choose one below to preview."
        }
        if store.totalTopLevelFilesInFolder == 0 {
            return "No loose files waiting right here — pick or drop another folder below."
        }
        let destSummary = store.linkedMacFolderCount > 0
            ? "\(store.enabledCategoryCount) destination folder\(store.enabledCategoryCount == 1 ? "" : "s") (\(store.linkedMacFolderCount) on Mac)"
            : "\(store.enabledCategoryCount) destination folder\(store.enabledCategoryCount == 1 ? "" : "s")"
        return "\(store.totalTopLevelFilesInFolder) loose file\(store.totalTopLevelFilesInFolder == 1 ? "" : "s") ready to sort into \(destSummary)"
    }

    private var destinationSummaryLabel: String {
        if isDestinationDropTargeted {
            return "Drop Mac folders here to sort items into them"
        }
        if store.areOnlyLinkedFoldersEnabled {
            return "\(store.linkedMacFolderCount) on Mac exclusively"
        }
        if store.linkedMacFolderCount > 0 {
            return "\(store.linkedMacFolderCount) on Mac · \(store.enabledCategoryCount) active"
        }
        return "\(store.enabledCategoryCount) active"
    }

    var body: some View {
        let sourceHighlighted = isDropTargeted && !isDestinationDropTargeted

        VStack(spacing: 14) {
            Spacer(minLength: 2)

            // Step 1: Centerpiece Source Folder Drop Portal
            VStack(spacing: 14) {
                ZStack {
                    Circle()
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.22),
                                    Color(red: 0.22, green: 0.82, blue: 0.96).opacity(0.28)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.2
                        )
                        .frame(width: 92, height: 92)

                    Circle()
                        .fill(Color.white.opacity(0.08))
                        .frame(width: 72, height: 72)
                        .overlay(
                            Circle()
                                .strokeBorder(Color.white.opacity(0.24), lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.22), radius: 10, y: 5)

                    Image(nsImage: portalIconImage)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 44, height: 44)
                        .scaleEffect(sourceHighlighted ? 1.12 : 1.0)
                        .animation(.spring(response: 0.34, dampingFraction: 0.72), value: sourceHighlighted)
                }
                .frame(width: 100, height: 100)

                VStack(spacing: 5) {
                    Text(portalHeadline)
                        .font(.system(size: 25, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .contentTransition(.interpolate)

                    Text(portalSubtitle)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.68))
                        .contentTransition(.numericText())
                }

                // Quick Folder Switcher Row (only accesses a folder AFTER user clicks it)
                HStack(spacing: 8) {
                    quickFolderPill(
                        title: "Downloads",
                        icon: "arrow.down.circle.fill",
                        url: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
                    )
                    quickFolderPill(
                        title: "Desktop",
                        icon: "menubar.dock.rectangle",
                        url: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")
                    )
                    quickFolderPill(
                        title: "Documents",
                        icon: "doc.on.doc.fill",
                        url: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents")
                    )
                    if let demoURL = store.demoInboxURL {
                        quickFolderPill(
                            title: "Sample Inbox",
                            icon: "sparkles",
                            url: demoURL
                        )
                    }
                    Button {
                        store.chooseFolderPanel()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "folder.badge.plus")
                                .font(.system(size: 11.5, weight: .semibold))
                            Text("Choose…")
                                .font(.system(size: 12, weight: .semibold))
                                .lineLimit(1)
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(.white.opacity(0.84))
                        .padding(.horizontal, 13)
                        .padding(.vertical, 6.5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color.white.opacity(0.06))
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.8)
                                )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 18)
            .frame(maxWidth: 720)
            .glassSurface(
                cornerRadius: 28,
                tint: sourceHighlighted ? Color(red: 0.20, green: 0.84, blue: 0.96) : Color(red: 0.30, green: 0.52, blue: 0.98),
                tintOpacity: sourceHighlighted ? 0.11 : 0.04,
                borderOpacity: sourceHighlighted ? 0.55 : 0.30,
                isHighlighted: sourceHighlighted
            )
            .scaleEffect(sourceHighlighted ? 1.02 : 1.0)
            .animation(.spring(response: 0.35, dampingFraction: 0.76), value: sourceHighlighted)

            // Step 2: Liquid Glass "Into Your Folders" Destination Chooser & Drop Dock
            destinationFoldersDock

            // Carefulness Selector Bar + Primary Action CTA
            VStack(spacing: 12) {
                VStack(spacing: 6) {
                    HStack(spacing: 10) {
                        HStack(spacing: 6) {
                            ForEach(CarefulnessPreset.allCases) { preset in
                                let selected = store.carefulness == preset
                                Button {
                                    withAnimation(.spring(response: 0.36, dampingFraction: 0.80)) {
                                        store.carefulness = preset
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: preset.icon)
                                            .font(.system(size: 11, weight: .semibold))
                                        Text(preset.title)
                                            .font(.system(size: 12, weight: selected ? .bold : .medium, design: .rounded))
                                    }
                                    .foregroundStyle(selected ? .white : .white.opacity(0.62))
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 6)
                                    .background {
                                        if selected {
                                            Capsule(style: .continuous)
                                                .fill(Color.white.opacity(0.16))
                                                .overlay(
                                                    Capsule(style: .continuous)
                                                        .strokeBorder(Color.white.opacity(0.32), lineWidth: 1)
                                                )
                                                .matchedGeometryEffect(id: "carefulness_pill", in: namespace)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(3.5)
                        .glassSurface(cornerRadius: 999, borderOpacity: 0.20)

                        HStack(spacing: 4) {
                            ForEach(ScanPerformanceMode.allCases) { mode in
                                let selected = store.performanceMode == mode
                                Button {
                                    withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                                        store.performanceMode = mode
                                    }
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: mode.icon)
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .foregroundStyle(
                                                selected
                                                    ? (mode == .quiet ? Color(red: 0.26, green: 0.90, blue: 0.64) : (mode == .fast ? Color(red: 0.98, green: 0.72, blue: 0.28) : Color(red: 0.36, green: 0.84, blue: 0.98)))
                                                    : .white.opacity(0.55)
                                            )
                                        Text(mode.title)
                                            .font(.system(size: 11.5, weight: selected ? .bold : .medium, design: .rounded))
                                    }
                                    .foregroundStyle(selected ? .white : .white.opacity(0.60))
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .background {
                                        if selected {
                                            Capsule(style: .continuous)
                                                .fill(Color.white.opacity(0.15))
                                                .overlay(
                                                    Capsule(style: .continuous)
                                                        .strokeBorder(Color.white.opacity(0.28), lineWidth: 1)
                                                )
                                                .matchedGeometryEffect(id: "performance_mode_pill", in: namespace)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                                .help(mode.subtitle)
                            }
                        }
                        .padding(3.5)
                        .glassSurface(cornerRadius: 999, borderOpacity: 0.20)
                    }

                    Text("\(store.carefulness.subtitle) · \(store.performanceMode.subtitle)")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.52))
                }

                if store.targetFolderURL == nil {
                    Button {
                        store.chooseFolderPanel()
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: "folder.badge.plus")
                                .font(.system(size: 14.5, weight: .bold))
                            Text("Choose a Folder to Sift…")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                        }
                        .padding(.horizontal, 28)
                        .padding(.vertical, 12)
                    }
                    .buttonStyle(
                        GlowActionButtonStyle(
                            accent: Color(red: 0.26, green: 0.56, blue: 0.98),
                            secondaryAccent: Color(red: 0.14, green: 0.80, blue: 0.72)
                        )
                    )
                } else {
                    Button {
                        store.startPreviewScan()
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: "wand.and.stars")
                                .font(.system(size: 14.5, weight: .bold))
                            Text("Sift & Preview")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                        }
                        .padding(.horizontal, 32)
                        .padding(.vertical, 12)
                    }
                    .buttonStyle(
                        GlowActionButtonStyle(
                            accent: Color(red: 0.26, green: 0.56, blue: 0.98),
                            secondaryAccent: Color(red: 0.14, green: 0.80, blue: 0.72)
                        )
                    )
                    .disabled(store.totalTopLevelFilesInFolder == 0)
                    .opacity(store.totalTopLevelFilesInFolder == 0 ? 0.45 : 1.0)
                    .keyboardShortcut(.return, modifiers: [.command])
                }
            }

            Spacer(minLength: 4)
        }
        .padding(.horizontal, 28)
    }

    private var destinationFoldersDock: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.turn.down.right")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(Color(red: 0.28, green: 0.86, blue: 0.78))
                    Text("INTO YOUR FOLDERS")
                        .font(.system(size: 10.5, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(.white.opacity(0.72))
                }
                .fixedSize()

                Text("·")
                    .foregroundStyle(.white.opacity(0.28))

                Text(destinationSummaryLabel)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(
                        isDestinationDropTargeted
                            ? Color(red: 0.28, green: 0.92, blue: 0.76)
                            : .white.opacity(0.56)
                    )
                    .lineLimit(1)
                    .layoutPriority(-1)

                Spacer(minLength: 8)

                if store.hasAnyLinkedMacFolders {
                    Button {
                        store.toggleOnlyLinkedMacFolders()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: store.areOnlyLinkedFoldersEnabled ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 10.5, weight: .bold))
                            Text("Only Mac Folders")
                                .font(.system(size: 11, weight: .semibold))
                                .lineLimit(1)
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(
                            store.areOnlyLinkedFoldersEnabled
                                ? Color(red: 0.30, green: 0.92, blue: 0.80)
                                : .white.opacity(0.72)
                        )
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(
                                    store.areOnlyLinkedFoldersEnabled
                                        ? Color(red: 0.16, green: 0.82, blue: 0.72).opacity(0.18)
                                        : Color.white.opacity(0.06)
                                )
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(
                                            store.areOnlyLinkedFoldersEnabled
                                                ? Color(red: 0.26, green: 0.88, blue: 0.78).opacity(0.45)
                                                : Color.white.opacity(0.12),
                                            lineWidth: 0.8
                                        )
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .help("Sort exclusively into the Mac folders you picked, leaving everything else untouched")
                }

                Button {
                    store.chooseDestinationFoldersFromMac()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "folder.badge.plus")
                            .font(.system(size: 11, weight: .bold))
                        Text("Choose Folders…")
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5.5)
                    .background(
                        Capsule(style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.22, green: 0.62, blue: 0.96).opacity(0.38),
                                        Color(red: 0.14, green: 0.80, blue: 0.70).opacity(0.38)
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(Color(red: 0.32, green: 0.86, blue: 0.88).opacity(0.55), lineWidth: 0.9)
                            )
                    )
                }
                .buttonStyle(.plain)
                .help("Pick one or more existing folders on your Mac to sort items into")

                Button {
                    store.openCustomizeList()
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(width: 26, height: 26)
                        .background(
                            Circle()
                                .fill(Color.white.opacity(0.07))
                                .overlay(
                                    Circle()
                                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8)
                                )
                        )
                }
                .buttonStyle(.plain)
                .help("Manage all destination folders & sorting rules (⌘,)")
            }

            // Wraps all destination folders visibly across multiple rows (and falls back to mouse-wheel vertical scroll if 16+ folders are added)
            ViewThatFits(in: .vertical) {
                destinationChipsGrid
                    .frame(maxWidth: .infinity, alignment: .leading)

                ScrollView(.vertical, showsIndicators: true) {
                    destinationChipsGrid
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.trailing, 4)
                }
                .frame(maxHeight: 138)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxWidth: 720)
        .glassSurface(
            cornerRadius: 22,
            tint: isDestinationDropTargeted ? Color(red: 0.16, green: 0.88, blue: 0.74) : Color(red: 0.22, green: 0.72, blue: 0.88),
            tintOpacity: isDestinationDropTargeted ? 0.12 : 0.03,
            borderOpacity: isDestinationDropTargeted ? 0.60 : 0.24,
            isHighlighted: isDestinationDropTargeted
        )
        .scaleEffect(isDestinationDropTargeted ? 1.018 : 1.0)
        .animation(.spring(response: 0.32, dampingFraction: 0.78), value: isDestinationDropTargeted)
        .onDrop(of: [UTType.fileURL], isTargeted: $isDestinationDropTargeted) { providers in
            guard !providers.isEmpty else { return false }
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    DispatchQueue.main.async {
                        store.addDestinationFoldersFromURLs([url])
                    }
                }
            }
            return true
        }
    }

    private var destinationChipsGrid: some View {
        FlowWrapLayout(horizontalSpacing: 7, verticalSpacing: 7, rowAlignment: .leading) {
            ForEach(store.orderedDestinationTags) { tag in
                destinationChip(tag)
            }

            Button {
                store.chooseDestinationFoldersFromMac()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "plus")
                        .font(.system(size: 10.5, weight: .bold))
                    Text("Add Folder")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                }
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(.white.opacity(0.72))
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(
                    Capsule(style: .continuous)
                        .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        .foregroundStyle(Color.white.opacity(0.24))
                )
            }
            .buttonStyle(.plain)
            .help("Add one or more folders from your Mac")
        }
    }

    private func destinationChip(_ tag: TagRule) -> some View {
        let color = TagPalette.forTag(tag).swiftUIColor
        let enabled = tag.isEnabled
        let customAbbr = tag.abbreviatedTargetLabel
        let isMacLinked = customAbbr != nil
        let borderTint = isMacLinked ? Color(red: 0.24, green: 0.88, blue: 0.78) : color

        return HStack(spacing: 5) {
            Button {
                store.toggleCategory(tag.key)
            } label: {
                Image(systemName: enabled ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(enabled ? (isMacLinked ? Color(red: 0.28, green: 0.90, blue: 0.78) : color) : .white.opacity(0.30))
            }
            .buttonStyle(.plain)
            .help(enabled ? "Pause \(tag.path)" : "Enable \(tag.path)")

            Menu {
                if let customAbbr, let customURL = tag.resolvedCustomTargetURL {
                    Button {
                        NSWorkspace.shared.open(customURL)
                    } label: {
                        Label("Open \(customAbbr) in Finder", systemImage: "arrow.up.forward.square")
                    }

                    Button {
                        store.chooseTargetFolderForCategory(tag.key)
                    } label: {
                        Label("Change Mac Folder…", systemImage: "folder.badge.gearshape")
                    }

                    Button {
                        store.setCategoryTargetFolder(tag.key, url: nil)
                    } label: {
                        Label("Use Subfolder Inside Scanned Folder", systemImage: "arrow.uturn.backward")
                    }
                } else {
                    Button {
                        store.chooseTargetFolderForCategory(tag.key)
                    } label: {
                        Label("Point to Folder on Mac…", systemImage: "folder.badge.plus")
                    }
                }

                Divider()

                Button {
                    store.openEditorForCategory(tag.key)
                } label: {
                    Label("Edit Clues, Name & Icon…", systemImage: "slider.horizontal.3")
                }

                Button {
                    store.toggleCategory(tag.key)
                } label: {
                    Label(
                        enabled ? "Pause Folder" : "Enable Folder",
                        systemImage: enabled ? "pause.circle" : "checkmark.circle"
                    )
                }

                if !tag.isBuiltInCategory {
                    Divider()
                    Button(role: .destructive) {
                        store.removeCustomCategory(tag.key)
                    } label: {
                        Label("Remove Folder", systemImage: "trash")
                    }
                }
            } label: {
                Label(tag.path, systemImage: TagPalette.iconForTag(tag))
                    .font(.system(size: 11.5, weight: enabled ? .semibold : .medium, design: .rounded))
                    .foregroundStyle(enabled ? .white : .white.opacity(0.45))
                    .lineLimit(1)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(.leading, 9)
        .padding(.trailing, 7)
        .padding(.vertical, 5.5)
        .background(
            Capsule(style: .continuous)
                .fill(enabled ? borderTint.opacity(isMacLinked ? 0.18 : 0.11) : Color.white.opacity(0.035))
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(
                            enabled ? borderTint.opacity(isMacLinked ? 0.52 : 0.28) : Color.white.opacity(0.08),
                            lineWidth: isMacLinked && enabled ? 1.1 : 0.9
                        )
                )
        )
        .help(
            customAbbr.map { "\(tag.path) → \($0)" }
                ?? "\(tag.path) (subfolder inside scanned folder)"
        )
    }

    private func quickFolderPill(title: String, icon: String, url: URL) -> some View {
        let isSelected = store.targetFolderURL?.standardizedFileURL == url.standardizedFileURL
        return Button {
            store.selectFolder(url)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(isSelected ? Color(red: 0.36, green: 0.86, blue: 0.98) : .white.opacity(0.62))
                Text(title)
                    .font(.system(size: 12, weight: isSelected ? .bold : .medium, design: .rounded))
                    .foregroundStyle(isSelected ? .white : .white.opacity(0.74))
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background {
                if isSelected {
                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(0.16))
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(Color(red: 0.36, green: 0.86, blue: 0.98).opacity(0.65), lineWidth: 1.1)
                        )
                        .matchedGeometryEffect(id: "folder_quick_pill", in: namespace)
                } else {
                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(0.05))
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.8)
                        )
                }
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Stage 2: Live Magical Sorting View

struct FlowScanningStageView: View {
    @Bindable var store: FlowStore

    private var progressFraction: Double {
        if let override = store.smoothScanProgressOverride {
            return min(1.0, max(0.04, override))
        }
        guard store.scanProgressTotal > 0 else { return 0.05 }
        return min(1.0, max(0.04, Double(store.scanProgressCurrent) / Double(store.scanProgressTotal)))
    }

    var body: some View {
        VStack(spacing: 24) {
            Spacer(minLength: 8)

            // Circular Orbital Glass Progress Ring
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.09), lineWidth: 8)
                    .frame(width: 132, height: 132)

                Circle()
                    .trim(from: 0, to: progressFraction)
                    .stroke(
                        AngularGradient(
                            colors: [
                                Color(red: 0.24, green: 0.78, blue: 0.98),
                                Color(red: 0.44, green: 0.46, blue: 0.98),
                                Color(red: 0.18, green: 0.88, blue: 0.66),
                                Color(red: 0.24, green: 0.78, blue: 0.98)
                            ],
                            center: .center
                        ),
                        style: StrokeStyle(lineWidth: 8, lineCap: .round)
                    )
                    .frame(width: 132, height: 132)
                    .rotationEffect(.degrees(-90))
                    .shadow(color: Color(red: 0.20, green: 0.82, blue: 0.94).opacity(0.45), radius: 10)
                    .animation(
                        store.smoothScanProgressOverride == nil
                            ? .spring(response: 0.45, dampingFraction: 0.82)
                            : nil,
                        value: progressFraction
                    )

                VStack(spacing: 2) {
                    Text("\(store.scanProgressCurrent) / \(store.scanProgressTotal)")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .contentTransition(.numericText())
                    Text("files read")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                }
            }

            VStack(spacing: 6) {
                Text("Sifting \(store.selectedFolderDisplayName)…")
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)

                Text("Reading text, images, and metadata — nothing has moved yet.")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.62))
            }

            HStack(spacing: 14) {
                Image(nsImage: FileIconCache.shared.icon(forPath: store.currentScanningPath))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 38, height: 38)

                VStack(alignment: .leading, spacing: 3) {
                    Text(store.currentScanningFilename.isEmpty ? "Wrapping up…" : store.currentScanningFilename)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Text(store.currentScanningClue.isEmpty ? "Matching best folder…" : store.currentScanningClue)
                        .font(.system(size: 12))
                        .foregroundStyle(Color(red: 0.36, green: 0.86, blue: 0.98))
                        .lineLimit(1)
                }

                Spacer()

                ProgressView()
                    .controlSize(.small)
                    .tint(Color(red: 0.30, green: 0.86, blue: 0.96))
                    .frame(width: 18, height: 18)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .frame(maxWidth: 480)
            .overlay {
                ScanningLightSweep()
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .glassSurface(
                cornerRadius: 18,
                tint: Color(red: 0.22, green: 0.78, blue: 0.96),
                tintOpacity: 0.06,
                borderOpacity: 0.34,
                isHighlighted: true
            )

            // Live-forming Folder Stacks
            let liveStacks = store.folderStacks
            if !liveStacks.isEmpty {
                VStack(spacing: 8) {
                    Text("FORMING STACKS")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.9)
                        .foregroundStyle(.white.opacity(0.45))

                    HStack(spacing: 8) {
                        ForEach(liveStacks.prefix(5)) { group in
                            let color = group.palette.swiftUIColor
                            HStack(spacing: 6) {
                                Image(systemName: group.icon)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(color)

                                Text(group.title)
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.white.opacity(0.9))
                                    .lineLimit(1)

                                Text("\(group.totalCount)")
                                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(color)
                                    .contentTransition(.numericText())
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1.5)
                                    .background(Capsule().fill(color.opacity(0.18)))
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .glassSurface(cornerRadius: 999, tint: color, tintOpacity: 0.06, borderOpacity: 0.28)
                            .transition(.scale(scale: 0.78).combined(with: .opacity))
                        }
                    }
                }
                .padding(.top, 2)
            }

            Button {
                store.cancelScan()
            } label: {
                Text("Stop")
                    .font(.system(size: 12.5, weight: .semibold))
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
            }
            .buttonStyle(TranslucentGlassButtonStyle())
            .help("Stop scanning (Esc)")

            Spacer(minLength: 10)
        }
        .padding(.horizontal, 28)
    }
}

// MARK: - Stage 3: Visual Folder Stacks Review

struct FlowReviewStageView: View {
    @Bindable var store: FlowStore
    let namespace: Namespace.ID

    private let columns = [
        GridItem(.flexible(minimum: 0, maximum: .infinity), spacing: 14, alignment: .top),
        GridItem(.flexible(minimum: 0, maximum: .infinity), spacing: 14, alignment: .top)
    ]

    var body: some View {
        VStack(spacing: 0) {
            reviewHeader
                .padding(.horizontal, 28)
                .padding(.top, 6)
                .padding(.bottom, 14)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if store.folderStacks.isEmpty {
                        emptyMoveSuggestionCard
                    } else {
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(Array(store.folderStacks.enumerated()), id: \.element.id) { index, group in
                                FolderStackGlassCard(
                                    store: store,
                                    group: group,
                                    entranceDelay: Double(index) * 0.045,
                                    onInspect: {
                                        withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
                                            store.inspectorTarget = .group(group.tagKey)
                                        }
                                    },
                                    onToggleAll: {
                                        store.toggleGroupSelection(group.tagKey)
                                    }
                                )
                            }
                        }
                    }

                    if !store.stayingPutEntries.isEmpty {
                        stayingPutStripCard
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, 4)
                .padding(.bottom, 22)
            }
            .scrollIndicators(.hidden)

            bottomFloatingDock
                .padding(.horizontal, 28)
                .padding(.top, 10)
                .padding(.bottom, 18)
        }
    }

    private var reviewHeader: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(
                    store.willMoveCount > 0
                        ? "Ready to sift \(store.willMoveCount) file\(store.willMoveCount == 1 ? "" : "s") in \(store.selectedFolderDisplayName)"
                        : "All files are set to stay in place"
                )
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .contentTransition(.numericText())

                Text("Nothing has moved yet — click any folder stack to inspect or change individual files.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.white.opacity(0.62))
            }

            Spacer()

            // Instant 0ms Carefulness Switcher
            HStack(spacing: 4) {
                ForEach(CarefulnessPreset.allCases) { preset in
                    let active = store.carefulness == preset
                    Button {
                        withAnimation(.spring(response: 0.36, dampingFraction: 0.80)) {
                            store.carefulness = preset
                        }
                    } label: {
                        Text(preset.title)
                            .font(.system(size: 11.5, weight: active ? .bold : .medium, design: .rounded))
                            .foregroundStyle(active ? .white : .white.opacity(0.60))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5.5)
                            .background {
                                if active {
                                    Capsule(style: .continuous)
                                        .fill(Color.white.opacity(0.16))
                                        .matchedGeometryEffect(id: "carefulness_pill", in: namespace)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3.5)
            .glassSurface(cornerRadius: 999, borderOpacity: 0.20)
        }
    }

    private var emptyMoveSuggestionCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "shield.lefthalf.filled")
                .font(.system(size: 28))
                .foregroundStyle(Color(red: 0.36, green: 0.82, blue: 0.98))
            Text("No confident matches at this carefulness setting")
                .font(.system(size: 15.5, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            Text("Try switching to “Relaxed” above, or click below to assign folders manually.")
                .font(.system(size: 12.5))
                .foregroundStyle(.white.opacity(0.65))
        }
        .frame(maxWidth: .infinity)
        .padding(28)
        .glassSurface(cornerRadius: 22, borderOpacity: 0.24)
    }

    private var stayingPutStripCard: some View {
        let entries = store.stayingPutEntries
        let count = entries.count
        return Button {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
                store.inspectorTarget = .stayingPut
            }
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.09))
                        .frame(width: 40, height: 40)
                    Image(systemName: "shield.checkered")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color(red: 0.56, green: 0.78, blue: 0.98))
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Keeping \(count) unsure file\(count == 1 ? "" : "s") safely in place")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.92))
                    Text("We never guess on ambiguous files — click if you’d like to pick a folder for \(count == 1 ? "it" : "them").")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.58))
                }

                Spacer()

                StackedFileIconsView(paths: entries.map(\.item.xray.path), iconSize: 24)

                HStack(spacing: 4) {
                    Text("Inspect")
                        .font(.system(size: 12, weight: .semibold))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10.5, weight: .bold))
                }
                .foregroundStyle(.white.opacity(0.72))
                .padding(.leading, 6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .glassSurface(cornerRadius: 20, borderOpacity: 0.22)
        }
        .buttonStyle(.plain)
    }

    private var bottomFloatingDock: some View {
        HStack(spacing: 12) {
            Button {
                store.returnToHome()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11.5, weight: .bold))
                    Text("Change Folder")
                        .font(.system(size: 13, weight: .semibold))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .buttonStyle(TranslucentGlassButtonStyle())
            .help("Go back and choose another folder (Esc)")

            Button {
                store.startPreviewScan()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11.5, weight: .bold))
                    Text("Re-scan")
                        .font(.system(size: 13, weight: .semibold))
                }
                .padding(.horizontal, 15)
                .padding(.vertical, 10)
            }
            .buttonStyle(TranslucentGlassButtonStyle())
            .help("Re-scan folder (⌘R)")

            Spacer()

            if store.keepingInPlaceCount > 0 {
                Text("\(store.keepingInPlaceCount) staying untouched")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.54))
                    .padding(.trailing, 4)
            }

            Button {
                store.organizeSelectedFiles()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 15, weight: .bold))
                    Text("Organize \(store.willMoveCount) File\(store.willMoveCount == 1 ? "" : "s")")
                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                        .contentTransition(.numericText())
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 11)
            }
            .buttonStyle(
                GlowActionButtonStyle(
                    accent: Color(red: 0.12, green: 0.76, blue: 0.50),
                    secondaryAccent: Color(red: 0.12, green: 0.68, blue: 0.74)
                )
            )
            .disabled(store.willMoveCount == 0)
            .opacity(store.willMoveCount == 0 ? 0.42 : 1.0)
            .help("Move selected files into their destination folders (⌘↩)")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .glassSurface(cornerRadius: 22, borderOpacity: 0.26)
    }
}

struct FolderStackGlassCard: View {
    @Bindable var store: FlowStore
    let group: FolderStackGroup
    let entranceDelay: Double
    let onInspect: () -> Void
    let onToggleAll: () -> Void

    @State private var appeared: Bool = false
    @State private var isHovered: Bool = false

    private var accent: Color {
        group.palette.swiftUIColor
    }

    private var previewFilenames: String {
        let names = group.entries.map(\.item.xray.filename)
        if names.count <= 2 {
            return names.joined(separator: ", ")
        }
        return "\(names[0]), \(names[1]) +\(names.count - 2) more"
    }

    private var subtitleCountText: String {
        if group.isAllSelected {
            return "\(group.totalCount) file\(group.totalCount == 1 ? "" : "s") ready"
        }
        if group.isAnySelected {
            return "\(group.selectedCount) of \(group.totalCount) selected"
        }
        return "Paused · staying in place"
    }

    var body: some View {
        let active = group.isAnySelected
        VStack(alignment: .leading, spacing: 12) {
            // Row 1: Category Icon + Title + Destination Folder Menu + Move/Skip Pill (fixed 40pt height)
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(accent.opacity(active ? 0.24 : 0.10))
                        .frame(width: 40, height: 40)
                        .overlay(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .strokeBorder(accent.opacity(active ? 0.55 : 0.20), lineWidth: 1)
                        )
                    Image(systemName: group.icon)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(active ? accent : .white.opacity(0.45))
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(group.title)
                        .font(.system(size: 15.5, weight: .bold, design: .rounded))
                        .foregroundStyle(active ? .white : .white.opacity(0.55))
                        .lineLimit(1)

                    HStack(spacing: 5) {
                        Text(subtitleCountText)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(active ? .white.opacity(0.66) : .white.opacity(0.42))
                            .contentTransition(.numericText())
                            .lineLimit(1)

                        if let target = group.targetLabel {
                            Text("·")
                                .foregroundStyle(.white.opacity(0.30))
                            Text(target)
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(
                                    active
                                        ? Color(red: 0.34, green: 0.90, blue: 0.80)
                                        : .white.opacity(0.38)
                                )
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                }

                Spacer(minLength: 6)

                cardDestinationMenu

                Button(action: onToggleAll) {
                    HStack(spacing: 5) {
                        Image(systemName: group.isAllSelected ? "checkmark.circle.fill" : (active ? "minus.circle.fill" : "circle"))
                            .font(.system(size: 14, weight: .semibold))
                        Text(active ? "Move" : "Skip")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(active ? accent : .white.opacity(0.50))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule(style: .continuous)
                            .fill(active ? accent.opacity(0.18) : Color.white.opacity(0.06))
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(active ? accent.opacity(0.42) : Color.white.opacity(0.12), lineWidth: 0.9)
                            )
                    )
                }
                .buttonStyle(.plain)
                .help(active ? "Skip moving this folder stack" : "Include this folder stack")
            }

            // Row 2: Fanned Icons + Reserved 2-Line Filename Preview (consistent height across all cards)
            HStack(spacing: 12) {
                StackedFileIconsView(paths: group.entries.map(\.item.xray.path), iconSize: 28)
                    .fixedSize()
                    .opacity(active ? 1.0 : 0.5)

                Text(previewFilenames)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(active ? 0.72 : 0.42))
                    .lineLimit(2, reservesSpace: true)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Spacer(minLength: 0)

            // Row 3: Always-present 26pt Footer Strip (subfolders OR destination + total size, never horizontally clipped)
            Group {
                if !group.subfolderPills.isEmpty {
                    ViewThatFits(in: .horizontal) {
                        subfolderFooterRow(maxVisible: 2)
                        subfolderFooterRow(maxVisible: 1)
                    }
                } else {
                    HStack(spacing: 6) {
                        HStack(spacing: 4) {
                            Image(systemName: group.isCustomTarget ? "folder.fill" : "arrow.turn.down.right")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(
                                    group.isCustomTarget
                                        ? Color(red: 0.34, green: 0.90, blue: 0.80)
                                        : accent.opacity(0.85)
                                )
                            Text(group.targetLabel ?? group.title)
                                .font(.system(size: 11, weight: .medium, design: group.isCustomTarget ? .monospaced : .default))
                                .foregroundStyle(.white.opacity(0.82))
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(group.isCustomTarget ? Color(red: 0.16, green: 0.82, blue: 0.72).opacity(0.13) : Color.white.opacity(0.065))
                                .overlay(
                                    Capsule()
                                        .strokeBorder(
                                            group.isCustomTarget ? Color(red: 0.24, green: 0.88, blue: 0.78).opacity(0.34) : Color.white.opacity(0.12),
                                            lineWidth: 0.8
                                        )
                                )
                        )

                        Text(group.totalFormattedSize)
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.55))
                            .fixedSize()
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                Capsule()
                                    .fill(Color.white.opacity(0.045))
                            )

                        Spacer(minLength: 4)

                        HStack(spacing: 3) {
                            Text("Inspect")
                                .font(.system(size: 10.5, weight: .semibold))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8.5, weight: .bold))
                        }
                        .fixedSize()
                        .foregroundStyle(.white.opacity(isHovered ? 0.80 : 0.42))
                    }
                }
            }
            .frame(height: 26)
        }
        .padding(17)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 168, maxHeight: 168, alignment: .topLeading)
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .onTapGesture {
            onInspect()
        }
        .glassSurface(
            cornerRadius: 22,
            tint: accent,
            tintOpacity: active ? 0.055 : 0.015,
            borderOpacity: isHovered ? 0.42 : 0.25,
            isHighlighted: isHovered
        )
        .scaleEffect(appeared ? (isHovered ? 1.014 : 1.0) : 0.92)
        .opacity(appeared ? 1.0 : 0.0)
        .animation(.spring(response: 0.30, dampingFraction: 0.78), value: isHovered)
        .onHover { isHovered = $0 }
        .onAppear {
            withAnimation(.spring(response: 0.48, dampingFraction: 0.80).delay(entranceDelay)) {
                appeared = true
            }
        }
    }

    private var cardDestinationMenu: some View {
        let rule = store.tagRule(for: group.tagKey)
        return Menu {
            Button {
                store.chooseTargetFolderForCategory(group.tagKey)
            } label: {
                Label(
                    group.isCustomTarget ? "Change Mac Folder…" : "Choose Folder on Mac…",
                    systemImage: "folder.badge.plus"
                )
            }

            if let customURL = rule?.resolvedCustomTargetURL {
                Button {
                    NSWorkspace.shared.open(customURL)
                } label: {
                    Label("Open Destination in Finder", systemImage: "arrow.up.forward.square")
                }

                Button {
                    store.setCategoryTargetFolder(group.tagKey, url: nil)
                } label: {
                    Label("Use Subfolder Inside \(store.selectedFolderDisplayName)", systemImage: "arrow.uturn.backward")
                }
            }

            Divider()

            Button {
                store.openEditorForCategory(group.tagKey)
            } label: {
                Label("Edit Folder Settings…", systemImage: "slider.horizontal.3")
            }
        } label: {
            Image(systemName: group.isCustomTarget ? "folder.fill.badge.gearshape" : "folder.badge.plus")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(
                    group.isCustomTarget
                        ? Color(red: 0.34, green: 0.90, blue: 0.80)
                        : .white.opacity(0.68)
                )
                .frame(width: 27, height: 27)
                .background(
                    Circle()
                        .fill(
                            group.isCustomTarget
                                ? Color(red: 0.16, green: 0.82, blue: 0.72).opacity(0.18)
                                : Color.white.opacity(0.06)
                        )
                        .overlay(
                            Circle()
                                .strokeBorder(
                                    group.isCustomTarget
                                        ? Color(red: 0.24, green: 0.88, blue: 0.78).opacity(0.45)
                                        : Color.white.opacity(0.14),
                                    lineWidth: 0.8
                                )
                        )
                )
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Choose where on your Mac \(group.title) files should be placed")
    }

    private func subfolderFooterRow(maxVisible: Int) -> some View {
        let visible = Array(group.subfolderPills.prefix(maxVisible))
        let overflowCount = max(0, group.subfolderPills.count - visible.count)

        return HStack(spacing: 6) {
            ForEach(visible) { pill in
                HStack(spacing: 4) {
                    Image(systemName: "arrow.turn.down.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(accent.opacity(0.85))
                    Text(pill.name)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.84))
                        .lineLimit(1)
                    Text("\(pill.count)")
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .foregroundStyle(accent)
                }
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(Color.white.opacity(0.065))
                        .overlay(
                            Capsule()
                                .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8)
                        )
                )
            }

            if overflowCount > 0 {
                Text("+\(overflowCount) more")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.62))
                    .fixedSize()
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        Capsule()
                            .fill(Color.white.opacity(0.05))
                            .overlay(
                                Capsule()
                                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.8)
                            )
                    )
            }

            Spacer(minLength: 4)

            HStack(spacing: 3) {
                Text("Inspect")
                    .font(.system(size: 10.5, weight: .semibold))
                Image(systemName: "chevron.right")
                    .font(.system(size: 8.5, weight: .bold))
            }
            .fixedSize()
            .foregroundStyle(.white.opacity(isHovered ? 0.80 : 0.42))
        }
    }
}

// MARK: - Stage 4: Celebration & Instant Undo

struct FlowCompletedStageView: View {
    @Bindable var store: FlowStore
    let summary: CompletionSummary
    @State private var startTime: TimeInterval = Date().timeIntervalSinceReferenceDate
    @State private var isAnimationDone: Bool = false

    private static func dampedSpringScale(
        elapsed: Double,
        delay: Double,
        stiffness: Double,
        damping: Double,
        startScale: CGFloat
    ) -> CGFloat {
        let dt = elapsed - delay
        guard dt > 0 else { return startScale }
        let decay = exp(-damping * stiffness * dt)
        let osc = cos(stiffness * sqrt(max(0.05, 1.0 - damping * damping)) * dt)
        return 1.0 - (1.0 - startScale) * CGFloat(decay * osc)
    }

    private func chipRevealState(index: Int, elapsed: Double) -> (scale: CGFloat, offsetY: CGFloat, opacity: Double) {
        let delay = 0.52 + Double(index) * 0.036
        let dt = elapsed - delay
        guard dt > 0 else { return (0.92, 8.0, 0.0) }
        let scale = Self.dampedSpringScale(elapsed: elapsed, delay: delay, stiffness: 15.0, damping: 0.76, startScale: 0.92)
        let p = min(1.0, dt / 0.24)
        let eased = 1.0 - pow(1.0 - p, 3.0)
        return (scale, CGFloat((1.0 - eased) * 8.0), min(1.0, dt / 0.18))
    }

    private func triggerReplay() {
        startTime = Date().timeIntervalSinceReferenceDate
        isAnimationDone = false
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.58) {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
    }

    var body: some View {
        Group {
            if let override = store.celebrationElapsedOverride {
                completedScene(elapsed: max(0, override))
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: isAnimationDone)) { timeline in
                    let elapsed = isAnimationDone
                        ? 3.0
                        : max(0, timeline.date.timeIntervalSinceReferenceDate - startTime)
                    completedScene(elapsed: elapsed)
                }
            }
        }
        .onAppear {
            startTime = Date().timeIntervalSinceReferenceDate
            isAnimationDone = false
        }
        .task(id: startTime) {
            guard store.celebrationElapsedOverride == nil else { return }
            try? await Task.sleep(nanoseconds: 2_350_000_000)
            isAnimationDone = true
        }
    }

    private func completedScene(elapsed: Double) -> some View {
        let cardScale = Self.dampedSpringScale(elapsed: elapsed, delay: 0.0, stiffness: 14.0, damping: 0.78, startScale: 0.95)
        let countProgress = min(1.0, max(0.0, (elapsed - 0.12) / 0.52))
        let shownMovedCount = max(1, Int((Double(summary.movedCount) * countProgress).rounded()))

        return ZStack {
            // Soft ambient emerald-teal aura behind the card
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color(red: 0.14, green: 0.88, blue: 0.64).opacity(0.22),
                            Color(red: 0.20, green: 0.74, blue: 0.94).opacity(0.09),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: 12,
                        endRadius: 300
                    )
                )
                .frame(width: 580, height: 580)
                .offset(y: -44)
                .allowsHitTesting(false)

            VStack(spacing: 18) {
                // Chaos -> Order Hero: scattered file icons glide & tuck neatly into a frosted Liquid Glass folder pocket
                Button {
                    triggerReplay()
                } label: {
                    MagneticFolderTuckHeroView(
                        filePaths: summary.sampleMovedPaths,
                        elapsed: elapsed
                    )
                }
                .buttonStyle(.plain)
                .help("Click folder to replay animation")

                VStack(spacing: 9) {
                    HStack(spacing: 5) {
                        Image(systemName: "folder.fill.badge.checkmark")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color(red: 0.32, green: 0.94, blue: 0.74))
                        Text("ALL IN PLACE · 100% ON-DEVICE")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .tracking(0.8)
                            .foregroundStyle(Color(red: 0.48, green: 0.96, blue: 0.80))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4.5)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color(red: 0.16, green: 0.86, blue: 0.60).opacity(0.14))
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(Color(red: 0.28, green: 0.92, blue: 0.70).opacity(0.36), lineWidth: 0.9)
                            )
                    )

                    Text("\(summary.rootFolderName) is neatly organized.")
                        .font(.system(size: 26.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)

                    HStack(spacing: 8) {
                        completionStatPill(
                            icon: "checkmark.circle.fill",
                            text: "\(shownMovedCount) file\(summary.movedCount == 1 ? "" : "s") tucked away",
                            tint: Color(red: 0.22, green: 0.92, blue: 0.64)
                        )
                        completionStatPill(
                            icon: "folder.fill",
                            text: "\(summary.folders.count) neat folder\(summary.folders.count == 1 ? "" : "s")",
                            tint: Color(red: 0.30, green: 0.84, blue: 0.98)
                        )
                        if summary.untouchedCount > 0 {
                            completionStatPill(
                                icon: "shield.checkered",
                                text: "\(summary.untouchedCount) kept safe in place",
                                tint: Color(red: 0.64, green: 0.76, blue: 0.98)
                            )
                        }
                    }
                    .padding(.top, 2)
                }

                ViewThatFits(in: .vertical) {
                    completedFoldersWrapGrid(elapsed: elapsed)
                        .frame(maxWidth: .infinity)

                    ScrollView(.vertical, showsIndicators: true) {
                        completedFoldersWrapGrid(elapsed: elapsed)
                            .frame(maxWidth: .infinity)
                            .padding(.trailing, 4)
                    }
                    .frame(maxHeight: 140)
                }

                HStack(spacing: 12) {
                    Button {
                        NSWorkspace.shared.open(summary.rootFolderURL)
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "folder.fill")
                                .font(.system(size: 13.5, weight: .semibold))
                            Text("Open in Finder")
                                .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        }
                        .padding(.horizontal, 22)
                        .padding(.vertical, 11)
                    }
                    .buttonStyle(
                        GlowActionButtonStyle(
                            accent: Color(red: 0.14, green: 0.78, blue: 0.54),
                            secondaryAccent: Color(red: 0.14, green: 0.70, blue: 0.78)
                        )
                    )

                    if store.lastUndoBatch != nil {
                        Button {
                            store.undoLastSift()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.uturn.backward")
                                    .font(.system(size: 12.5, weight: .semibold))
                                Text("Undo & Put Back")
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 11)
                        }
                        .buttonStyle(TranslucentGlassButtonStyle())
                        .help("Undo & put moved files back (⌘Z)")
                    }

                    Button {
                        store.returnToHome()
                    } label: {
                        Text("Sift Another Folder")
                            .font(.system(size: 13, weight: .semibold))
                            .padding(.horizontal, 18)
                            .padding(.vertical, 11)
                    }
                    .buttonStyle(TranslucentGlassButtonStyle())
                    .help("Return to folder picker (Esc)")
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, 38)
            .padding(.vertical, 30)
            .frame(maxWidth: 690)
            .overlay {
                CalmLiquidGlassRippleView(elapsed: elapsed)
                    .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
            }
            .glassSurface(
                cornerRadius: 30,
                tint: Color(red: 0.14, green: 0.84, blue: 0.60),
                tintOpacity: 0.055,
                borderOpacity: 0.38,
                isHighlighted: true
            )
            .scaleEffect(cardScale)
            .padding(24)
        }
    }

    private func completionStatPill(icon: String, text: String, tint: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
            Text(text)
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.88))
                .lineLimit(1)
        }
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            Capsule(style: .continuous)
                .fill(tint.opacity(0.11))
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(tint.opacity(0.28), lineWidth: 0.8)
                )
        )
    }

    private func completedFoldersWrapGrid(elapsed: Double) -> some View {
        FlowWrapLayout(horizontalSpacing: 8, verticalSpacing: 8, rowAlignment: .center) {
            ForEach(Array(summary.folders.enumerated()), id: \.element.id) { index, folder in
                let color = store.tagRule(for: folder.tagKey).map { TagPalette.forTag($0).swiftUIColor }
                    ?? Color(red: 0.24, green: 0.82, blue: 0.68)
                let reveal = chipRevealState(index: index, elapsed: elapsed)
                Button {
                    NSWorkspace.shared.open(folder.folderURL)
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(color)
                            .frame(width: 7.5, height: 7.5)
                        Text(folder.relPath.replacingOccurrences(of: "/", with: " › "))
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text("\(folder.count)")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(color)
                        Image(systemName: "arrow.up.forward")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.white.opacity(0.45))
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .glassSurface(cornerRadius: 999, tint: color, tintOpacity: 0.06, borderOpacity: 0.28)
                }
                .buttonStyle(.plain)
                .scaleEffect(reveal.scale)
                .offset(y: reveal.offsetY)
                .opacity(reveal.opacity)
                .help("Open \(folder.relPath) in Finder")
            }
        }
    }
}
