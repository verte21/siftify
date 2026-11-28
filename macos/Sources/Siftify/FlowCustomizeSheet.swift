import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct FlowCustomizeOverlay: View {
    @Bindable var store: FlowStore
    let onClose: () -> Void

    @State private var isDropTargeted: Bool = false

    // Form state for Create / Edit
    @State private var draftName: String = ""
    @State private var draftClues: String = ""
    @State private var draftColor: String = TagPalette.indigo.rawValue
    @State private var draftIcon: String = "folder.fill"
    @State private var draftTargetPath: String? = nil
    @State private var draftUseSubfolders: Bool = true

    private var pane: CustomizePane {
        store.customizePane
    }

    private func closeOverlay() {
        store.closeCustomizeSheet()
        onClose()
    }

    private func beginCreate() {
        draftName = ""
        draftClues = ""
        draftColor = TagPalette.indigo.rawValue
        draftIcon = "folder.fill"
        draftTargetPath = nil
        draftUseSubfolders = false
        withAnimation(.spring(response: 0.36, dampingFraction: 0.82)) {
            store.customizePane = .create
        }
    }

    private func populateDraft(for key: String) {
        guard let rule = store.config.folders[key] else { return }
        draftName = rule.path
        draftClues = rule.description
        draftColor = TagPalette.forTag(rule).rawValue
        draftIcon = TagPalette.iconForTag(rule)
        draftTargetPath = rule.targetPath
        draftUseSubfolders = rule.allowsSubfolders
    }

    private func beginEdit(_ key: String) {
        guard store.config.folders[key] != nil else { return }
        populateDraft(for: key)
        withAnimation(.spring(response: 0.36, dampingFraction: 0.82)) {
            store.editingCategoryKey = key
            store.customizePane = .edit(key)
        }
    }

    private var headerTitle: String {
        switch pane {
        case .list:
            return "Destination Folders & Style"
        case .create:
            return "Add Destination Folder"
        case .edit:
            return "Edit Destination Folder"
        }
    }

    private var headerSubtitle: String {
        switch pane {
        case .list:
            return "Pick real folders anywhere on your Mac, drop folders in, or use smart subfolders."
        case .create:
            return "Choose a folder on your Mac or name a smart subfolder and describe what goes inside."
        case .edit:
            return "Choose where matching files land on your Mac and refine what belongs inside."
        }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.70)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    // Absorb clicks outside the pane without closing it
                }

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(headerTitle)
                            .font(.system(size: 19, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                        Text(headerSubtitle)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.white.opacity(0.66))
                    }
                    Spacer()
                    Button {
                        store.stepBackCustomizeOrClose()
                    } label: {
                        Image(systemName: pane != .list ? "chevron.left" : "xmark")
                            .font(.system(size: 12, weight: .bold))
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(TranslucentGlassButtonStyle())
                    .help(pane != .list ? "Back to Destination Folders (Esc)" : "Close (Esc)")
                }
                .padding(.horizontal, 24)
                .padding(.top, 22)
                .padding(.bottom, 15)

                Divider()
                    .overlay(Color.white.opacity(0.10))

                switch pane {
                case .list:
                    preferencesBody
                        .transition(.move(edge: .leading).combined(with: .opacity))
                case .create:
                    folderEditorForm(editingKey: nil)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                case .edit(let key):
                    folderEditorForm(editingKey: key)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .frame(width: 670)
            .background(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(Color(red: 0.055, green: 0.075, blue: 0.14).opacity(0.92))
            )
            .glassSurface(
                cornerRadius: 26,
                tint: isDropTargeted ? Color(red: 0.16, green: 0.84, blue: 0.72) : Color(red: 0.34, green: 0.50, blue: 0.98),
                tintOpacity: isDropTargeted ? 0.09 : 0.04,
                borderOpacity: isDropTargeted ? 0.55 : 0.34,
                isHighlighted: true
            )
            .padding(.horizontal, 28)
            .padding(.vertical, 14)
            .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted) { providers in
                handleFolderDrop(providers)
            }
        }
        .onAppear {
            if case .edit(let key) = store.customizePane {
                populateDraft(for: key)
            } else if let key = store.editingCategoryKey, store.config.folders[key] != nil {
                beginEdit(key)
            }
        }
        .onChange(of: store.customizePane) { _, nextPane in
            if case .edit(let key) = nextPane {
                populateDraft(for: key)
            }
        }
    }

    private func handleFolderDrop(_ providers: [NSItemProvider]) -> Bool {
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

    // MARK: - Main Destination List & Carefulness

    private var preferencesBody: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Destination Folders Section
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("DESTINATION FOLDERS")
                            .font(.system(size: 10.5, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(.white.opacity(0.54))
                        Text(
                            isDropTargeted
                                ? "Drop Mac folders right here to sort items into them"
                                : "\(store.enabledCategoryCount) active · Drop folders from Finder or click Choose Mac Folders"
                        )
                        .font(.system(size: 11.5))
                        .foregroundStyle(isDropTargeted ? Color(red: 0.24, green: 0.90, blue: 0.72) : .white.opacity(0.52))
                    }

                    Spacer()

                    if store.hasAnyLinkedMacFolders {
                        Button {
                            store.toggleOnlyLinkedMacFolders()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: store.areOnlyLinkedFoldersEnabled ? "checkmark.circle.fill" : "line.3.horizontal.decrease.circle")
                                    .font(.system(size: 11, weight: .semibold))
                                Text(store.areOnlyLinkedFoldersEnabled ? "Only My Mac Folders" : "Only Mac Folders")
                                    .font(.system(size: 11.5, weight: .semibold))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(TranslucentGlassButtonStyle())
                        .help("Toggle whether Siftify sorts exclusively into your linked Mac folders or also uses smart subfolder presets")
                    }

                    Button {
                        beginCreate()
                    } label: {
                        Label("Custom Rule", systemImage: "plus")
                            .font(.system(size: 11.5, weight: .semibold))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(TranslucentGlassButtonStyle())

                    Button {
                        store.chooseDestinationFoldersFromMac()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "folder.badge.plus")
                                .font(.system(size: 11.5, weight: .bold))
                            Text("Choose Mac Folders…")
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 6.5)
                    }
                    .buttonStyle(
                        GlowActionButtonStyle(
                            accent: Color(red: 0.22, green: 0.62, blue: 0.98),
                            secondaryAccent: Color(red: 0.14, green: 0.80, blue: 0.70)
                        )
                    )
                }

                ScrollView {
                    VStack(spacing: 7) {
                        ForEach(store.orderedDestinationTags) { tag in
                            destinationRow(tag)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .scrollIndicators(.hidden)
                .frame(maxHeight: 248)
            }

            Divider()
                .overlay(Color.white.opacity(0.09))

            // Compact Carefulness + Scope Strip
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("CAREFULNESS")
                        .font(.system(size: 10.5, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(.white.opacity(0.50))

                    Spacer()

                    HStack(spacing: 5) {
                        Text("Scan limit:")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.white.opacity(0.54))
                        ForEach(ScanScope.allCases) { scope in
                            let active = store.scanScope == scope
                            Button {
                                withAnimation(.snappy(duration: 0.2)) {
                                    store.scanScope = scope
                                }
                            } label: {
                                Text(scope.rawValue)
                                    .font(.system(size: 11, weight: active ? .semibold : .medium))
                                    .foregroundStyle(active ? .white : .white.opacity(0.58))
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(
                                        Capsule()
                                            .fill(active ? Color.white.opacity(0.16) : Color.white.opacity(0.05))
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                HStack(spacing: 8) {
                    ForEach(CarefulnessPreset.allCases) { preset in
                        let selected = store.carefulness == preset
                        Button {
                            withAnimation(.spring(response: 0.36, dampingFraction: 0.80)) {
                                store.carefulness = preset
                            }
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: preset.icon)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(selected ? Color(red: 0.32, green: 0.82, blue: 0.98) : .white.opacity(0.60))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(preset.title)
                                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                        .foregroundStyle(.white)
                                    Text(preset.subtitle)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.white.opacity(0.56))
                                        .lineLimit(1)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 9)
                            .background(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .fill(selected ? Color.white.opacity(0.13) : Color.white.opacity(0.04))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                                            .strokeBorder(
                                                selected ? Color(red: 0.32, green: 0.82, blue: 0.98).opacity(0.72) : Color.white.opacity(0.09),
                                                lineWidth: selected ? 1.3 : 1.0
                                            )
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("SPEED & COOLING")
                        .font(.system(size: 10.5, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(.white.opacity(0.50))

                    HStack(spacing: 8) {
                        ForEach(ScanPerformanceMode.allCases) { mode in
                            let selected = store.performanceMode == mode
                            let tintColor: Color = mode == .quiet
                                ? Color(red: 0.24, green: 0.88, blue: 0.62)
                                : (mode == .fast ? Color(red: 0.98, green: 0.72, blue: 0.26) : Color(red: 0.32, green: 0.82, blue: 0.98))
                            Button {
                                withAnimation(.spring(response: 0.36, dampingFraction: 0.80)) {
                                    store.performanceMode = mode
                                }
                            } label: {
                                HStack(spacing: 7) {
                                    Image(systemName: mode.icon)
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(selected ? tintColor : .white.opacity(0.60))
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(mode.title)
                                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                            .foregroundStyle(.white)
                                        Text(mode.subtitle)
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(.white.opacity(0.56))
                                            .lineLimit(1)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 9)
                                .background(
                                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                                        .fill(selected ? Color.white.opacity(0.13) : Color.white.opacity(0.04))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                                .strokeBorder(
                                                    selected ? tintColor.opacity(0.72) : Color.white.opacity(0.09),
                                                    lineWidth: selected ? 1.3 : 1.0
                                                )
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.top, 4)
            }

            Divider()
                .overlay(Color.white.opacity(0.10))

            HStack {
                Button("Reset Default Folders") {
                    store.restoreDefaultCategories()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.58))

                if store.engineOnline {
                    Text("·")
                        .foregroundStyle(.white.opacity(0.3))
                    Button("Free AI Memory") {
                        store.unloadEngineFromMemory()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.58))
                }

                Spacer()

                Button {
                    closeOverlay()
                } label: {
                    Text("Done")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 22)
                        .padding(.vertical, 8)
                }
                .buttonStyle(GlowActionButtonStyle())
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
    }

    private func destinationRow(_ tag: TagRule) -> some View {
        let color = TagPalette.forTag(tag).swiftUIColor
        let enabled = tag.isEnabled
        let customAbbr = tag.abbreviatedTargetLabel
        let subCount = tag.allowsSubfolders ? tag.sortedSubtags.count : 0

        return HStack(spacing: 11) {
            Button {
                store.toggleCategory(tag.key)
            } label: {
                Image(systemName: enabled ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(enabled ? color : .white.opacity(0.28))
            }
            .buttonStyle(.plain)
            .help(enabled ? "Pause sorting into \(tag.path)" : "Enable sorting into \(tag.path)")

            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(enabled ? color.opacity(0.22) : Color.white.opacity(0.05))
                    .frame(width: 32, height: 32)
                Image(systemName: TagPalette.iconForTag(tag))
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(enabled ? color : .white.opacity(0.38))
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 7) {
                    Text(tag.path)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(enabled ? .white : .white.opacity(0.45))
                        .lineLimit(1)

                    if let customAbbr {
                        HStack(spacing: 4) {
                            Image(systemName: "folder.fill")
                                .font(.system(size: 9.5, weight: .semibold))
                            Text(customAbbr)
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .foregroundStyle(Color(red: 0.34, green: 0.88, blue: 0.82))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color(red: 0.16, green: 0.80, blue: 0.72).opacity(0.15))
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(Color(red: 0.24, green: 0.88, blue: 0.78).opacity(0.35), lineWidth: 0.8)
                                )
                        )
                    }
                }

                Text(
                    customAbbr != nil
                        ? (subCount > 0 ? "Linked Mac folder · \(subCount) smart subfolders" : "Linked Mac folder · \(tag.description)")
                        : (subCount > 0 ? "Subfolder inside scanned folder · \(subCount) smart subfolders" : "Subfolder inside scanned folder")
                )
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.48))
                .lineLimit(1)
            }

            Spacer(minLength: 8)

            if customAbbr != nil {
                Button {
                    store.setCategoryTargetFolder(tag.key, url: nil)
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.60))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .help("Reset to subfolder inside scanned folder")
            }

            Button {
                store.chooseTargetFolderForCategory(tag.key)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: customAbbr != nil ? "folder.badge.gearshape" : "folder")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text(customAbbr != nil ? "Change…" : "Pick Folder…")
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(.white.opacity(0.84))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(
                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(0.07))
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8)
                        )
                )
            }
            .buttonStyle(.plain)
            .help("Choose a real folder on your Mac for \(tag.path)")

            Button {
                beginEdit(tag.key)
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.70))
                    .frame(width: 28, height: 28)
                    .background(
                        Circle()
                            .fill(Color.white.opacity(0.06))
                    )
            }
            .buttonStyle(.plain)
            .help("Edit name, clues, icon, and subfolder behavior")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(enabled ? Color.white.opacity(0.065) : Color.white.opacity(0.025))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(
                            enabled ? color.opacity(customAbbr != nil ? 0.50 : 0.34) : Color.white.opacity(0.07),
                            lineWidth: 1
                        )
                )
        )
    }

    // MARK: - Create / Edit Folder Form

    private func folderEditorForm(editingKey: String?) -> some View {
        let existingRule = editingKey.flatMap { store.config.folders[$0] }
        let hasSubfolderDefinitions = !(existingRule?.sortedSubtags.isEmpty ?? true)

        return VStack(alignment: .leading, spacing: 15) {
            // Destination Location Card on Mac
            VStack(alignment: .leading, spacing: 8) {
                Text("WHERE ITEMS GO")
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(.white.opacity(0.52))

                HStack(spacing: 12) {
                    Image(systemName: draftTargetPath != nil ? "externaldrive.fill.badge.checkmark" : "folder.badge.questionmark")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(
                            draftTargetPath != nil
                                ? Color(red: 0.24, green: 0.88, blue: 0.76)
                                : Color(red: 0.42, green: 0.72, blue: 0.98)
                        )
                        .frame(width: 34, height: 34)
                        .background(
                            Circle()
                                .fill(Color.white.opacity(0.08))
                        )

                    VStack(alignment: .leading, spacing: 2) {
                        if let tp = draftTargetPath, !tp.isEmpty {
                            Text(TagRule.abbreviatePath(tp))
                                .font(.system(size: 13, weight: .bold, design: .monospaced))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text("Matching files move directly into this folder on your Mac.")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.58))
                        } else {
                            let previewName = draftName.trimmingCharacters(in: .whitespaces).isEmpty ? "Folder" : draftName
                            Text("Inside scanned folder › \(previewName)")
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white.opacity(0.9))
                            Text("Or pick any existing folder on your Mac to send items there instead.")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.56))
                        }
                    }

                    Spacer()

                    if let tp = draftTargetPath, !tp.isEmpty {
                        Button {
                            store.revealInFinder(tp)
                        } label: {
                            Image(systemName: "arrow.up.forward.square")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.75))
                                .frame(width: 28, height: 28)
                        }
                        .buttonStyle(.plain)
                        .help("Reveal folder in Finder")

                        Button("Use Subfolder") {
                            withAnimation(.snappy(duration: 0.2)) {
                                draftTargetPath = nil
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.68))
                    }

                    Button {
                        pickFolderForDraft()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "folder.badge.plus")
                                .font(.system(size: 11.5, weight: .semibold))
                            Text(draftTargetPath != nil ? "Change Folder…" : "Choose Folder on Mac…")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                    }
                    .buttonStyle(TranslucentGlassButtonStyle())
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.white.opacity(0.06))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(
                                    draftTargetPath != nil
                                        ? Color(red: 0.24, green: 0.88, blue: 0.76).opacity(0.45)
                                        : Color.white.opacity(0.14),
                                    lineWidth: 1
                                )
                        )
                )

                if hasSubfolderDefinitions {
                    Toggle(isOn: $draftUseSubfolders) {
                        Text("Organize into smart subfolders inside this destination (\(existingRule?.sortedSubtags.map(\.path).joined(separator: ", ") ?? ""))")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.white.opacity(0.75))
                            .lineLimit(1)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .padding(.top, 2)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Display / Subfolder Name")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                TextField("e.g. Taxes 2026, Client Projects, TinyWhoop Clips…", text: $draftName)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .foregroundStyle(.white)
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(Color.white.opacity(0.07))
                            .overlay(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
                            )
                    )
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("What belongs inside?")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                TextField("e.g. Invoices, receipts, tax statements, and expense spreadsheets", text: $draftClues)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(.white)
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(Color.white.opacity(0.07))
                            .overlay(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
                            )
                    )
            }

            HStack(alignment: .top, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Accent Color")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                    HStack(spacing: 7) {
                        ForEach(TagPalette.allCases) { pal in
                            Button {
                                draftColor = pal.rawValue
                            } label: {
                                Circle()
                                    .fill(pal.swiftUIColor)
                                    .frame(width: 20, height: 20)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(.white, lineWidth: draftColor == pal.rawValue ? 2 : 0)
                                    )
                                    .scaleEffect(draftColor == pal.rawValue ? 1.15 : 1.0)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 4)
                }

                Spacer()
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Icon")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 8), spacing: 6) {
                    ForEach(TagPalette.iconChoices, id: \.self) { icon in
                        let sel = draftIcon == icon
                        Button {
                            draftIcon = icon
                        } label: {
                            Image(systemName: icon)
                                .font(.system(size: 13.5))
                                .frame(width: 32, height: 32)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(sel ? Color.white.opacity(0.22) : Color.white.opacity(0.06))
                                )
                                .foregroundStyle(sel ? .white : .white.opacity(0.65))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack(spacing: 10) {
                Button {
                    store.stepBackCustomizeOrClose()
                } label: {
                    Text("Back")
                        .font(.system(size: 12.5, weight: .medium))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                }
                .buttonStyle(TranslucentGlassButtonStyle())
                .help("Back to Destination Folders (Esc)")

                if let key = editingKey, let rule = existingRule, !rule.isBuiltInCategory {
                    Button {
                        store.removeCustomCategory(key)
                        store.stepBackCustomizeOrClose()
                    } label: {
                        Label("Remove Folder", systemImage: "trash")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color(red: 0.98, green: 0.44, blue: 0.44))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(TranslucentGlassButtonStyle())
                }

                Spacer()

                let canSave = !draftName.trimmingCharacters(in: .whitespaces).isEmpty &&
                    !draftClues.trimmingCharacters(in: .whitespaces).isEmpty
                Button {
                    if let key = editingKey {
                        store.updateCategory(
                            key: key,
                            name: draftName,
                            description: draftClues,
                            icon: draftIcon,
                            color: draftColor,
                            targetPath: draftTargetPath,
                            useSubfolders: draftUseSubfolders
                        )
                    } else {
                        store.addCustomCategory(
                            name: draftName,
                            description: draftClues,
                            icon: draftIcon,
                            color: draftColor,
                            targetPath: draftTargetPath,
                            useSubfolders: draftUseSubfolders
                        )
                    }
                    store.stepBackCustomizeOrClose()
                } label: {
                    Label(editingKey != nil ? "Save Changes" : "Add Folder", systemImage: "checkmark")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 20)
                        .padding(.vertical, 8)
                }
                .buttonStyle(GlowActionButtonStyle())
                .disabled(!canSave)
                .opacity(canSave ? 1.0 : 0.45)
                .keyboardShortcut(.return, modifiers: [.command])
                .help("Save folder (⌘↩)")
            }
            .padding(.top, 4)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
    }

    private func pickFolderForDraft() {
        let panel = NSOpenPanel()
        panel.title = "Choose Destination Folder on Mac"
        panel.prompt = "Choose Folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        if let tp = draftTargetPath, !tp.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: (tp as NSString).expandingTildeInPath)
        }
        if panel.runModal() == .OK, let url = panel.url {
            let std = url.standardizedFileURL
            draftTargetPath = std.path
            if draftName.trimmingCharacters(in: .whitespaces).isEmpty {
                draftName = std.lastPathComponent
            }
            if draftClues.trimmingCharacters(in: .whitespaces).isEmpty {
                draftClues = "Files, documents, and items belonging in “\(std.lastPathComponent)”."
            }
        }
    }
}
