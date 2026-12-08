import AppKit
import Foundation
import Combine

public struct GitHubReleaseInfo: Codable, Sendable, Equatable {
    public let tagName: String
    public let htmlUrl: String
    public let name: String?
    public let body: String?
    public let publishedAt: String?

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlUrl = "html_url"
        case name
        case body
        case publishedAt = "published_at"
    }
}

@MainActor
public final class UpdateChecker: ObservableObject {
    public static let shared = UpdateChecker()

    private static let repoAPIURLString = "https://api.github.com/repos/a916791360/VibeArmory/releases/latest"
    private static let trustedReleasePrefix = "https://github.com/a916791360/VibeArmory"
    private static let autoCheckKey = "VibeArmory_AutoCheckUpdate"
    private static let lastCheckKey = "VibeArmory_LastUpdateCheckTime"
    private static let checkIntervalSeconds: TimeInterval = 86_400 // 24 hours

    @Published public private(set) var isChecking: Bool = false
    @Published public var isAutoCheckEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isAutoCheckEnabled, forKey: Self.autoCheckKey)
        }
    }

    private init() {
        self.isAutoCheckEnabled = UserDefaults.standard.object(forKey: Self.autoCheckKey) as? Bool ?? true
    }

    public var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.6"
    }

    public var currentBuild: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "6"
    }

    public func checkAutomaticallyIfNeeded() {
        guard isAutoCheckEnabled else { return }

        if let lastCheck = UserDefaults.standard.object(forKey: Self.lastCheckKey) as? Date,
           Date().timeIntervalSince(lastCheck) < Self.checkIntervalSeconds {
            return
        }

        checkForUpdates(isUserInitiated: false)
    }

    public func checkForUpdates(isUserInitiated: Bool) {
        guard !isChecking else { return }
        guard let url = URL(string: Self.repoAPIURLString) else { return }

        isChecking = true

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12.0)
        request.setValue("VibeArmory-macOS-App/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")

        Task { [weak self] in
            guard let self = self else { return }
            defer {
                self.isChecking = false
            }

            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                UserDefaults.standard.set(Date(), forKey: Self.lastCheckKey)

                guard let httpResponse = response as? HTTPURLResponse else {
                    if isUserInitiated {
                        self.showErrorAlert(message: "无法连接到 GitHub 检查更新，请检查网络连接后重试。")
                    }
                    return
                }

                switch httpResponse.statusCode {
                case 200:
                    let release = try JSONDecoder().decode(GitHubReleaseInfo.self, from: data)
                    self.handleRelease(release, isUserInitiated: isUserInitiated)
                case 403:
                    if isUserInitiated {
                        self.showErrorAlert(message: "GitHub API 访问频率受限，请稍后再试，或直接前往 GitHub 仓库查看最新版本。")
                    }
                case 404:
                    if isUserInitiated {
                        self.showUpToDateAlert()
                    }
                default:
                    if isUserInitiated {
                        self.showErrorAlert(message: "检查更新失败（HTTP \(httpResponse.statusCode)），请稍后重试。")
                    }
                }
            } catch let decodingError as DecodingError {
                print("VibeArmory: Release parse error: \(decodingError)")
                if isUserInitiated {
                    self.showErrorAlert(message: "解析 GitHub 版本信息失败，请稍后重试。")
                }
            } catch {
                if isUserInitiated {
                    self.showErrorAlert(message: "无法连接到 GitHub 检查更新：\(error.localizedDescription)")
                }
            }
        }
    }

    private func handleRelease(_ release: GitHubReleaseInfo, isUserInitiated: Bool) {
        if Self.isVersion(release.tagName, greaterThan: currentVersion) {
            showNewVersionAlert(release: release)
        } else if isUserInitiated {
            showUpToDateAlert()
        }
    }

    /// Semantic version comparator supporting leading `v`/`V`, arbitrary segment counts, and `-prerelease` suffixes.
    public nonisolated static func isVersion(_ v1: String, greaterThan v2: String) -> Bool {
        let parts1 = numericComponents(from: v1)
        let parts2 = numericComponents(from: v2)

        let maxCount = max(parts1.count, parts2.count)
        for i in 0..<maxCount {
            let p1 = i < parts1.count ? parts1[i] : 0
            let p2 = i < parts2.count ? parts2[i] : 0
            if p1 > p2 { return true }
            if p1 < p2 { return false }
        }
        return false
    }

    private nonisolated static func numericComponents(from raw: String) -> [Int] {
        let trimmed = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        let core = trimmed.split(separator: "-", maxSplits: 1).first.map(String.init) ?? trimmed
        return core.split(separator: ".").map { segment in
            let digits = segment.prefix { $0.isNumber }
            return Int(digits) ?? 0
        }
    }

    private func presentAlert(_ alert: NSAlert) -> NSApplication.ModalResponse {
        if let icon = AppAssets.logoImage ?? NSApp.applicationIconImage {
            alert.icon = icon
        }
        alert.window.level = .modalPanel
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal()
    }

    private func showNewVersionAlert(release: GitHubReleaseInfo) {
        let alert = NSAlert()
        alert.messageText = "发现新版本 \(release.tagName)"

        let rawNotes = (release.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let notes: String
        if rawNotes.isEmpty {
            notes = "前往 GitHub Release 页面查看完整更新说明。"
        } else if rawNotes.count > 600 {
            notes = String(rawNotes.prefix(600)) + "\n..."
        } else {
            notes = rawNotes
        }

        alert.informativeText = "VibeArmory 有新版本（\(release.tagName)）可用，当前版本为 v\(currentVersion)。\n\n更新内容：\n\(notes)"
        alert.addButton(withTitle: "前往下载")
        alert.addButton(withTitle: "稍后提醒")
        alert.alertStyle = .informational

        let response = presentAlert(alert)
        if response == .alertFirstButtonReturn {
            let targetString = release.htmlUrl.hasPrefix(Self.trustedReleasePrefix)
                ? release.htmlUrl
                : "\(Self.trustedReleasePrefix)/releases/latest"
            if let url = URL(string: targetString) {
                NSWorkspace.shared.open(url)
            }
        }
    }

    private func showUpToDateAlert() {
        let alert = NSAlert()
        alert.messageText = "当前已是最新版本"
        alert.informativeText = "VibeArmory v\(currentVersion) (Build \(currentBuild)) 目前已经是最新版本。"
        alert.addButton(withTitle: "好")
        alert.alertStyle = .informational
        _ = presentAlert(alert)
    }

    private func showErrorAlert(message: String) {
        let alert = NSAlert()
        alert.messageText = "检查更新失败"
        alert.informativeText = message
        alert.addButton(withTitle: "好")
        alert.alertStyle = .warning
        _ = presentAlert(alert)
    }
}
