import AppKit

/// The app cloud center, status item and panel share the drive/check symbol.
enum AppBrand {
    static var name: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Codex Storage"
    }

    static func symbolImage(size: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size))
        let resources = size <= 18 ? ["MenuBarTemplate", "MenuBarTemplate@2x"] : ["BrandSymbol"]
        for resource in resources {
            guard let url = Bundle.main.url(forResource: resource, withExtension: "png"),
                  let data = try? Data(contentsOf: url),
                  let representation = NSBitmapImageRep(data: data) else { continue }
            representation.size = image.size
            image.addRepresentation(representation)
        }
        image.isTemplate = true
        image.accessibilityDescription = name
        return image
    }
}
