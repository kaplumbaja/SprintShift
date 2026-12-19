import AppKit
import CoreText

/// Inter, SprintShift's own font, bundled with the helper (SIL Open Font License, Resources/Fonts/OFL.txt).
enum Fonts {
    static let family = "Inter"
    // Set once at start-up, before any view is drawn
    nonisolated(unsafe) private(set) static var interLoaded = false

    /// Registers the bundled Inter for this process. Inside the app it is in Contents/Resources/Fonts;
    /// run from the build folder (`--render`), it is found in the package's Resources/Fonts.
    static func load() {
        guard !interLoaded, let url = fontURL() else { return }
        var error: Unmanaged<CFError>?
        if CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) || NSFont(name: family, size: 12) != nil {
            interLoaded = true
        }
    }

    private static func fontURL() -> URL? {
        let name = "Fonts/Inter-Variable.ttf"
        if let r = Bundle.main.resourceURL?.appendingPathComponent(name), FileManager.default.fileExists(atPath: r.path) { return r }
        var dir = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()
        for _ in 0..<6 {
            let candidate = dir.appendingPathComponent("Resources").appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
            dir = dir.deletingLastPathComponent()
        }
        return nil
    }
}
