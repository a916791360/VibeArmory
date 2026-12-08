import SwiftUI

public struct FloatingHUDView: View {
    private enum OverlayRoute: Equatable {
        case detail(PromptItem)
        case add
        case edit(PromptItem)
        case settings
    }

    @EnvironmentObject private var store: PromptStore

    @State private var selectedIndex: Int = 0
    @State private var activeOverlay: OverlayRoute?
    @State private var toastMessage: String?
    @State private var pendingToastWorkItem: DispatchWorkItem?
    @State private var currentHotKeyDisplay = HotKeyManager.shared.currentKeyDisplayString

    public var body: some View {
        ZStack {
            // Layer 1: Hardware-accelerated True Apple Native Liquid Glass
            VisualEffectView(
                material: .popover,
                blendingMode: .behindWindow,
                state: .active
            )
            .ignoresSafeArea()

            // Layer 2: Main Two-Column Layout (macOS Native Sidebar + Content)
            HStack(spacing: 0) {
                // Column 1: Left Sidebar Navigation
                sidebarView

                // Vertical Hairline Specular Glass Separator
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.18),
                                Color(nsColor: .separatorColor).opacity(0.35),
                                Color.white.opacity(0.06)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 1)
                    .ignoresSafeArea()

                // Column 2: Right Main HUD Content
                mainContentView
            }

            // Layer 3: Mutually Exclusive Active Overlay
            if let overlay = activeOverlay {
                Group {
                    switch overlay {
                    case .detail(let detailItem):
                        DetailSheetView(
                            item: detailItem,
                            onCopy: { copyItem(detailItem) },
                            onDismiss: { dismissOverlay() }
                        )
                    case .add:
                        EditPromptView(existingItem: nil) {
                            dismissOverlay()
                        }
                        .environmentObject(store)
                    case .edit(let editItem):
                        EditPromptView(existingItem: editItem) {
                            dismissOverlay()
                        }
                        .environmentObject(store)
                    case .settings:
                        SettingsView {
                            dismissOverlay()
                        }
                    }
                }
                .transition(.asymmetric(
                    insertion: .move(edge: .trailing).combined(with: .opacity),
                    removal: .move(edge: .trailing).combined(with: .opacity)
                ))
                .zIndex(5)
            }

            // Layer 4: Toast Overlay
            if let msg = toastMessage {
                ToastView(message: msg)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(10)
                    .padding(.top, 16)
            }
        }
        .frame(width: 730, height: 510)
        // Apple Liquid Glass Specular Double-Rim Optics
        .overlay(
            // Primary Glass Chamfer Highlight (1.2px)
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.48),
                            Color.white.opacity(0.12),
                            Color.white.opacity(0.04),
                            Color.white.opacity(0.16)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.2
                )
        )
        .overlay(
            // Top Glare Ambient Reflection (simulating overhead studio light)
            VStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(
                        LinearGradient(
                            colors: [Color.white.opacity(0.65), Color.white.opacity(0.0)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1.5
                    )
                    .frame(height: 28)
                    .mask(
                        LinearGradient(
                            colors: [Color.black, Color.clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                Spacer()
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .onReceive(NotificationCenter.default.publisher(for: .vibeArmoryMoveSelectionDown)) { _ in
            handleMoveDown()
        }
        .onReceive(NotificationCenter.default.publisher(for: .vibeArmoryMoveSelectionUp)) { _ in
            handleMoveUp()
        }
        .onReceive(NotificationCenter.default.publisher(for: .vibeArmoryConfirmSelection)) { _ in
            handleConfirm(forceDismiss: false)
        }
        .onReceive(NotificationCenter.default.publisher(for: .vibeArmoryConfirmAndDismiss)) { _ in
            handleConfirm(forceDismiss: true)
        }
        .onReceive(NotificationCenter.default.publisher(for: .vibeArmoryDismissOrBack)) { _ in
            handleDismissOrBack()
        }
        .onReceive(NotificationCenter.default.publisher(for: .vibeArmoryOpenSettingsRequested)) { notif in
            let action = notif.object as? String
            if action == "settings" {
                presentOverlay(.settings)
            } else if action == "add" {
                presentOverlay(.add)
            } else if action == "detail" {
                if !store.filteredItems.isEmpty {
                    let idx = max(0, min(selectedIndex, store.filteredItems.count - 1))
                    presentOverlay(.detail(store.filteredItems[idx]))
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .vibeArmoryHotKeyChanged)) { _ in
            currentHotKeyDisplay = HotKeyManager.shared.currentKeyDisplayString
        }
        .onChange(of: store.searchText) { _ in
            selectedIndex = 0
        }
        .onChange(of: store.selectedCategory) { _ in
            selectedIndex = 0
        }
        .onChange(of: activeOverlay) { newOverlay in
            let isForm: Bool
            let isSettings: Bool
            switch newOverlay {
            case .add, .edit:
                isForm = true
                isSettings = false
            case .settings:
                isForm = false
                isSettings = true
            default:
                isForm = false
                isSettings = false
            }
            FloatingPanelController.shared.updateOverlayState(
                isFormActive: isForm,
                isSettingsActive: isSettings
            )
        }
    }

    private func presentOverlay(_ route: OverlayRoute) {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
            activeOverlay = route
        }
    }

    private func dismissOverlay() {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
            activeOverlay = nil
        }
    }

    // MARK: - Column 1: Left Sidebar

    private var sidebarView: some View {
        VStack(spacing: 0) {
            // App Brand Header
            HStack(spacing: 8) {
                if let logoImg = AppAssets.logoImage {
                    Image(nsImage: logoImg)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 25, height: 25)
                        .shadow(color: Color.black.opacity(0.35), radius: 3, x: 0, y: 1.5)
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.accentColor.opacity(0.2))
                            .frame(width: 24, height: 24)

                        Image(systemName: "bolt.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.accentColor)
                    }
                }

                Text("VibeArmory")
                    .font(.system(size: 13.5, weight: .bold, design: .default))
                    .foregroundColor(.primary)

                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 16)
            .padding(.bottom, 12)

            // Category Section Title
            HStack {
                Text("战区分类")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.secondary.opacity(0.75))
                Spacer()
                Text("\(store.items.count) 款就绪")
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundColor(.secondary.opacity(0.6))
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 6)

            // Category Vertical List
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 3) {
                    ForEach(PromptCategory.allCases) { cat in
                        let isSelected = (store.selectedCategory == cat)
                        let count = store.count(for: cat)

                        Button(action: {
                            withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                                store.selectedCategory = cat
                                selectedIndex = 0
                            }
                        }) {
                            HStack(spacing: 8) {
                                Image(systemName: cat.icon)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(isSelected ? .white : cat.color)
                                    .frame(width: 15)

                                Text(cat.rawValue)
                                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                                    .foregroundColor(isSelected ? .white : .primary)
                                    .lineLimit(1)

                                Spacer()

                                // Badge count
                                Text("\(count)")
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .padding(.horizontal, 5.5)
                                    .padding(.vertical, 1.5)
                                    .background(
                                        isSelected
                                            ? Color.white.opacity(0.25)
                                            : Color.primary.opacity(0.06)
                                    )
                                    .foregroundColor(isSelected ? .white : .secondary)
                                    .clipShape(Capsule())
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                Group {
                                    if isSelected {
                                        LinearGradient(
                                            colors: [Color.accentColor, Color.accentColor.opacity(0.85)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    } else {
                                        Color.clear
                                    }
                                }
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 6)
            }

            Spacer(minLength: 0)

            Divider()
                .background(Color(nsColor: .separatorColor).opacity(0.35))

            // Sidebar Bottom: Add Custom Weapon Action
            Button(action: {
                presentOverlay(.add)
            }) {
                HStack(spacing: 6) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 11.5))
                        .foregroundColor(.accentColor)

                    Text("新增自定义武器")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(.primary)

                    Spacer()
                }
                .padding(.horizontal, 14)
                .frame(height: 38)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .frame(width: 195)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.22))
    }

    // MARK: - Column 2: Right Main Content

    private var mainContentView: some View {
        VStack(spacing: 0) {
            // Search Header Bar
            searchHeaderView
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 12)

            Divider()
                .background(Color(nsColor: .separatorColor).opacity(0.35))

            // Cards List
            cardsList

            Divider()
                .background(Color(nsColor: .separatorColor).opacity(0.35))

            // Footer Bar
            footerView
                .padding(.horizontal, 16)
                .frame(height: 38)
        }
        .frame(maxWidth: .infinity)
    }

    private var searchHeaderView: some View {
        HStack(spacing: 8) {
            // Apple Spotlight-style Integrated Search Bar
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(.secondary)

                TextField("搜索痛点症状 (例如: 样式、死循环、重构)...", text: $store.searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))

                if !store.searchText.isEmpty {
                    Button(action: { store.searchText = "" }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }

                Text(currentHotKeyDisplay)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.06))
                    .foregroundColor(.secondary)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6.5)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.4))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.white.opacity(0.12), lineWidth: 0.8)
            )
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            // Action Button: Settings
            Button(action: {
                presentOverlay(.settings)
            }) {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 11.5, weight: .medium))
                    .padding(6.5)
                    .background(Color(nsColor: .controlBackgroundColor).opacity(0.4))
                    .overlay(Circle().stroke(Color.white.opacity(0.1), lineWidth: 0.5))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help("偏好设置 (⌘,)")
        }
    }

    private var cardsList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 5) {
                    let items = store.filteredItems
                    if items.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "tray")
                                .font(.system(size: 32, weight: .light))
                                .foregroundColor(.secondary)
                            Text("未在该战区找到匹配武器")
                                .font(.system(size: 13))
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 240)
                    } else {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            PromptCardView(
                                item: item,
                                isSelected: index == selectedIndex,
                                onSelect: {
                                    selectedIndex = index
                                },
                                onCopy: {
                                    copyItem(item)
                                },
                                onDetail: {
                                    presentOverlay(.detail(item))
                                },
                                onEdit: {
                                    presentOverlay(.edit(item))
                                },
                                onDelete: {
                                    deleteCustomItem(item)
                                }
                            )
                            .id(item.id)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
            .onChange(of: selectedIndex) { newIndex in
                let items = store.filteredItems
                if newIndex >= 0 && newIndex < items.count {
                    withAnimation(.spring(response: 0.2, dampingFraction: 0.8)) {
                        proxy.scrollTo(items[newIndex].id, anchor: .center)
                    }
                }
            }
        }
    }

    private var footerView: some View {
        HStack {
            HStack(spacing: 14) {
                // Keycap badge for arrows
                HStack(spacing: 5) {
                    Text("↑↓")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Color.primary.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    Text("切换")
                }

                // Keycap badge for Return
                HStack(spacing: 5) {
                    Text("↵")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Color.primary.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    Text("装弹")
                }

                // Keycap badge for Esc
                HStack(spacing: 5) {
                    Text("Esc")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Color.primary.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    Text("隐退")
                }
            }
            .font(.system(size: 11))
            .foregroundColor(.secondary)

            Spacer()

            Text("\(store.filteredItems.count) 款武器就绪 · 零输入真原生")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.secondary)
        }
    }

    // MARK: - Keyboard Handling

    private func handleMoveDown() {
        guard activeOverlay == nil else { return }
        let total = store.filteredItems.count
        if total > 0 {
            selectedIndex = min(selectedIndex + 1, total - 1)
        }
    }

    private func handleMoveUp() {
        guard activeOverlay == nil else { return }
        if store.filteredItems.count > 0 {
            selectedIndex = max(selectedIndex - 1, 0)
        }
    }

    private func handleConfirm(forceDismiss: Bool) {
        switch activeOverlay {
        case .detail(let detail):
            copyItem(detail, forceDismiss: forceDismiss)
            dismissOverlay()
        case .add, .edit, .settings:
            // Never hijack Enter for list copy while editing forms or viewing settings
            return
        case nil:
            let items = store.filteredItems
            if selectedIndex >= 0 && selectedIndex < items.count {
                copyItem(items[selectedIndex], forceDismiss: forceDismiss)
            }
        }
    }

    private func handleDismissOrBack() {
        if activeOverlay != nil {
            dismissOverlay()
        } else {
            NotificationCenter.default.post(name: .vibeArmoryToggleRequested, object: nil)
        }
    }

    private func copyItem(_ item: PromptItem, forceDismiss: Bool = false) {
        ClipboardManager.shared.copy(prompt: item, forceDismiss: forceDismiss)
        store.incrementUsage(id: item.id)
        showToast("已装填: \(item.title)")
    }

    private func deleteCustomItem(_ item: PromptItem) {
        guard !item.isPreset else { return }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
            store.delete(id: item.id)
            let count = store.filteredItems.count
            if selectedIndex >= count {
                selectedIndex = max(0, count - 1)
            }
        }
        showToast("已删除自定义武器: \(item.title)")
    }

    private func showToast(_ message: String) {
        pendingToastWorkItem?.cancel()
        toastMessage = message
        let workItem = DispatchWorkItem {
            withAnimation(.easeOut(duration: 0.22)) {
                toastMessage = nil
            }
        }
        pendingToastWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: workItem)
    }
}
