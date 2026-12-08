import AppKit

public enum AppAssets {
    public static let logoImage: NSImage? = {
        if let appIcon = NSImage(named: "AppIcon") {
            return appIcon
        }

        var possiblePaths = [
            Bundle.main.bundlePath + "/Contents/Resources/AppLogo.png",
            Bundle.main.bundlePath + "/Contents/Resources/AppIcon.icns"
        ]

        #if DEBUG
        let cwd = FileManager.default.currentDirectoryPath
        possiblePaths.append(contentsOf: [
            cwd + "/Sources/VibeArmory/Resources/AppLogo.png",
            cwd + "/dist/VibeArmory.app/Contents/Resources/AppLogo.png",
            cwd + "/design-demos/AppLogo.png"
        ])
        #endif

        for path in possiblePaths {
            if FileManager.default.fileExists(atPath: path),
               let img = NSImage(contentsOfFile: path) {
                return img
            }
        }
        return nil
    }()
}
