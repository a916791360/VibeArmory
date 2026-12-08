import Foundation
import Combine

/// Lossy element wrapper so one malformed JSON record never wipes out the rest of the library.
private struct LossyPromptEntry: Decodable {
    let item: PromptItem?

    init(from decoder: Decoder) throws {
        do {
            let container = try decoder.singleValueContainer()
            self.item = try container.decode(PromptItem.self)
        } catch {
            self.item = nil
        }
    }
}

@MainActor
public class PromptStore: ObservableObject {
    public static let shared = PromptStore()

    @Published public private(set) var items: [PromptItem] = [] {
        didSet { recomputeCaches() }
    }
    @Published public var searchText: String = "" {
        didSet { recomputeFilteredItems() }
    }
    @Published public var selectedCategory: PromptCategory = .all {
        didSet { recomputeFilteredItems() }
    }

    @Published public private(set) var filteredItems: [PromptItem] = []
    private var categoryCounts: [PromptCategory: Int] = [:]

    public let storageURL: URL
    private let persistenceQueue = DispatchQueue(label: "com.vibearmory.promptstore.persistence", qos: .utility)

    public init(storageURL: URL? = nil) {
        if let customURL = storageURL {
            self.storageURL = customURL
            let parent = customURL.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        } else {
            let baseDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            let appDir = baseDir.appendingPathComponent("VibeArmory", isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: appDir, withIntermediateDirectories: true)
            } catch {
                print("VibeArmory: Failed to create storage directory: \(error)")
            }
            self.storageURL = appDir.appendingPathComponent("prompts.json")
        }

        load()
    }

    public func load() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: storageURL.path) else {
            self.items = PresetPrompts.items
            save()
            return
        }

        do {
            let data = try Data(contentsOf: storageURL)
            let lossyEntries = try JSONDecoder().decode([LossyPromptEntry].self, from: data)
            let decoded = lossyEntries.compactMap(\.item)

            if decoded.isEmpty && !data.isEmpty {
                backupCorruptedFile()
                self.items = PresetPrompts.items
                save()
                return
            }

            // Preserve usage counts for official presets across launches & upgrades
            var presetUsageMap: [UUID: Int] = [:]
            for oldItem in decoded where oldItem.isPreset {
                presetUsageMap[oldItem.id] = max(presetUsageMap[oldItem.id] ?? 0, oldItem.usageCount)
            }

            let mergedPresets = PresetPrompts.items.map { preset -> PromptItem in
                var copy = preset
                if let savedCount = presetUsageMap[preset.id] {
                    copy.usageCount = savedCount
                }
                return copy
            }

            let customItems = decoded.filter { !$0.isPreset }
            self.items = mergedPresets + customItems
            save()
        } catch {
            print("VibeArmory: Failed to decode prompts.json (\(error)). Backing up corrupted file before resetting.")
            backupCorruptedFile()
            self.items = PresetPrompts.items
            save()
        }
    }

    private func backupCorruptedFile() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: storageURL.path) else { return }
        let timestamp = Int(Date().timeIntervalSince1970)
        let backupURL = storageURL
            .deletingLastPathComponent()
            .appendingPathComponent("prompts.corrupted.\(timestamp).json")
        do {
            if fm.fileExists(atPath: backupURL.path) {
                try fm.removeItem(at: backupURL)
            }
            try fm.copyItem(at: storageURL, to: backupURL)
        } catch {
            print("VibeArmory: Failed to backup corrupted prompts file: \(error)")
        }
    }

    public func save() {
        let snapshot = self.items
        let targetURL = self.storageURL
        persistenceQueue.async {
            Self.writeSnapshot(snapshot, to: targetURL)
        }
    }

    /// Waits for all queued writes to finish (used on app termination and in unit tests).
    public func flushSync() {
        persistenceQueue.sync {}
    }

    private nonisolated static func writeSnapshot(_ snapshot: [PromptItem], to url: URL) {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .prettyPrinted
            let data = try encoder.encode(snapshot)
            try data.write(to: url, options: [.atomic])
        } catch {
            print("VibeArmory: Failed to save prompts: \(error)")
        }
    }

    public func add(
        title: String,
        symptom: String,
        category: PromptCategory,
        promptContent: String,
        icon: String = "star.fill"
    ) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSymptom = symptom.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanContent = promptContent.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty, !cleanContent.isEmpty else { return }

        let newItem = PromptItem(
            title: String(cleanTitle.prefix(120)),
            symptom: String(cleanSymptom.prefix(240)),
            category: category == .all ? .custom : category,
            promptContent: String(cleanContent.prefix(50_000)),
            icon: icon,
            isPreset: false
        )
        items.append(newItem)
        save()
    }

    public func update(_ item: PromptItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id }),
              !items[index].isPreset else { return }
        let cleanTitle = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanContent = item.promptContent.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty, !cleanContent.isEmpty else { return }

        var updated = item
        updated.title = String(cleanTitle.prefix(120))
        updated.symptom = String(item.symptom.trimmingCharacters(in: .whitespacesAndNewlines).prefix(240))
        updated.promptContent = String(cleanContent.prefix(50_000))
        updated.category = item.category == .all ? .custom : item.category
        updated.updatedAt = Date()
        items[index] = updated
        save()
    }

    public func delete(id: UUID) {
        items.removeAll(where: { $0.id == id && !$0.isPreset })
        save()
    }

    public func resetToPresets() {
        self.items = PresetPrompts.items
        save()
    }

    public func incrementUsage(id: UUID) {
        if let index = items.firstIndex(where: { $0.id == id }) {
            items[index].usageCount += 1
            save()
        }
    }

    public func count(for category: PromptCategory) -> Int {
        if category == .all {
            return items.count
        }
        return categoryCounts[category] ?? 0
    }

    private func recomputeCaches() {
        var counts: [PromptCategory: Int] = [:]
        for item in items {
            counts[item.category, default: 0] += 1
        }
        self.categoryCounts = counts
        recomputeFilteredItems()
    }

    private func recomputeFilteredItems() {
        let trimmedQuery = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let activeCategory = selectedCategory

        filteredItems = items.filter { item in
            let matchesCategory = (activeCategory == .all) || (item.category == activeCategory)
            if !matchesCategory { return false }
            if trimmedQuery.isEmpty { return true }

            return item.title.lowercased().contains(trimmedQuery) ||
                   item.symptom.lowercased().contains(trimmedQuery) ||
                   item.promptContent.lowercased().contains(trimmedQuery)
        }
    }
}
