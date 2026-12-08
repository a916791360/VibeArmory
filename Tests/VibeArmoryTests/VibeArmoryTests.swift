import XCTest
import AppKit
@testable import VibeArmory

final class VibeArmoryTests: XCTestCase {

    func testPresetPromptsIntegrityAndQualityGate() {
        let presets = PresetPrompts.items
        XCTAssertEqual(presets.count, 29, "Expected 29 curated official presets")

        let uniqueIDs = Set(presets.map(\.id))
        XCTAssertEqual(uniqueIDs.count, presets.count, "Preset UUIDs must be unique")

        let uniqueTitles = Set(presets.map(\.title))
        XCTAssertEqual(uniqueTitles.count, presets.count, "Preset titles must be unique")

        let bannedBuzzwords = [
            "一线大厂", "10 年大厂", "世界级", "顶级", "毒舌", "扒层皮",
            "高维", "工业级", "原子事实", "心理表征", "无缝内化", "[XX]"
        ]

        for item in presets {
            XCTAssertTrue(item.isPreset)
            XCTAssertFalse(item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            XCTAssertFalse(item.symptom.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            XCTAssertFalse(item.promptContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            XCTAssertNotEqual(item.category, .all)

            // Title hygiene: no parenthetical subtitles
            XCTAssertFalse(item.title.contains("(") || item.title.contains("（"),
                           "Title should not contain parentheses: \(item.title)")

            // Conciseness & high signal-to-noise check
            XCTAssertGreaterThanOrEqual(item.promptContent.count, 100, "Prompt too short: \(item.title)")
            XCTAssertLessThanOrEqual(item.promptContent.count, 650, "Prompt too bloated: \(item.title) (\(item.promptContent.count) chars)")

            // Anti-fluff / anti-roleplay gate
            for word in bannedBuzzwords {
                XCTAssertFalse(item.promptContent.contains(word),
                               "Banned buzzword '\(word)' found in prompt: \(item.title)")
            }

            XCTAssertNotNil(
                NSImage(systemSymbolName: item.icon, accessibilityDescription: nil),
                "Missing SF Symbol: \(item.icon) for preset \(item.title)"
            )
        }
    }

    @MainActor
    func testPromptStorePreservesPresetUsageAndCustomItems() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("VibeArmoryTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let storageURL = tempDir.appendingPathComponent("prompts.json")
        let store1 = PromptStore(storageURL: storageURL)

        let firstPreset = try XCTUnwrap(PresetPrompts.items.first)
        store1.incrementUsage(id: firstPreset.id)
        store1.incrementUsage(id: firstPreset.id)
        store1.add(
            title: "  自定义测试武器  ",
            symptom: "  测试症状  ",
            category: .custom,
            promptContent: "  测试提示词正文  "
        )
        // Whitespace/newline-only items must be rejected
        store1.add(title: "\n  \t", symptom: "s", category: .custom, promptContent: "body")
        store1.add(title: "valid", symptom: "s", category: .custom, promptContent: "\n\n   ")
        store1.flushSync()

        // Reload in a fresh store instance
        let store2 = PromptStore(storageURL: storageURL)
        XCTAssertEqual(store2.items.count, PresetPrompts.items.count + 1)

        let reloadedPreset = try XCTUnwrap(store2.items.first(where: { $0.id == firstPreset.id }))
        XCTAssertEqual(reloadedPreset.usageCount, 2, "Preset usageCount must survive restart")

        let custom = try XCTUnwrap(store2.items.first(where: { !$0.isPreset }))
        XCTAssertEqual(custom.title, "自定义测试武器")
        XCTAssertEqual(custom.symptom, "测试症状")
        XCTAssertEqual(custom.promptContent, "测试提示词正文")

        // Presets cannot be deleted
        store2.delete(id: firstPreset.id)
        XCTAssertEqual(store2.items.count, PresetPrompts.items.count + 1)

        // Custom item can be deleted
        store2.delete(id: custom.id)
        store2.flushSync()
        XCTAssertEqual(store2.items.count, PresetPrompts.items.count)
    }

    @MainActor
    func testPromptStoreBacksUpCorruptedJSONWithoutCrashing() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("VibeArmoryCorrupt-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let storageURL = tempDir.appendingPathComponent("prompts.json")
        try Data("{ broken json !!!".utf8).write(to: storageURL)

        let store = PromptStore(storageURL: storageURL)
        store.flushSync()

        XCTAssertEqual(store.items.count, PresetPrompts.items.count)
        let files = try FileManager.default.contentsOfDirectory(atPath: tempDir.path)
        XCTAssertTrue(
            files.contains(where: { $0.hasPrefix("prompts.corrupted.") && $0.hasSuffix(".json") }),
            "Corrupted prompts.json must be backed up before reset"
        )
    }

    func testHotKeyOptionCodableRoundTrip() throws {
        for preset in HotKeyOption.allPresets {
            let encoded = try JSONEncoder().encode(preset)
            let decoded = try JSONDecoder().decode(HotKeyOption.self, from: encoded)
            XCTAssertEqual(decoded, preset)
        }
    }

    func testUpdateCheckerVersionComparison() {
        XCTAssertTrue(UpdateChecker.isVersion("V0.1.7", greaterThan: "0.1.6"))
        XCTAssertTrue(UpdateChecker.isVersion("v0.1.10", greaterThan: "0.1.9"))
        XCTAssertTrue(UpdateChecker.isVersion("v0.2.0", greaterThan: "0.1.99"))
        XCTAssertTrue(UpdateChecker.isVersion("1.0.0", greaterThan: "0.9.9"))
        XCTAssertFalse(UpdateChecker.isVersion("V0.1.6", greaterThan: "0.1.6"))
        XCTAssertFalse(UpdateChecker.isVersion("v0.1.5", greaterThan: "0.1.6"))
        XCTAssertFalse(UpdateChecker.isVersion("1.0", greaterThan: "1.0.0"))
        XCTAssertTrue(UpdateChecker.isVersion("v0.1.7-beta.1", greaterThan: "0.1.6"))
    }

    func testGitHubReleaseInfoDecoding() throws {
        let json = """
        {
            "tag_name": "V0.1.6",
            "html_url": "https://github.com/a916791360/VibeArmory/releases/tag/V0.1.6",
            "name": "V0.1.6",
            "body": "Updated prompts and check for updates.",
            "published_at": "2026-12-08T03:00:00Z"
        }
        """
        let release = try JSONDecoder().decode(GitHubReleaseInfo.self, from: Data(json.utf8))
        XCTAssertEqual(release.tagName, "V0.1.6")
        XCTAssertEqual(release.htmlUrl, "https://github.com/a916791360/VibeArmory/releases/tag/V0.1.6")
        XCTAssertEqual(release.body, "Updated prompts and check for updates.")
    }
}
