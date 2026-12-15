// Generates the 1024pt TAER icon as a PNG. Run by scripts/make-icon.sh.
import AppKit

let canvas: CGFloat = 1024

let image = NSImage(size: NSSize(width: canvas, height: canvas), flipped: false) { _ in
    let tile = NSRect(x: 96, y: 96, width: 832, height: 832)
    let tilePath = NSBezierPath(roundedRect: tile, xRadius: 190, yRadius: 190)

    let gradient = NSGradient(colors: [
        NSColor(calibratedRed: 0.71, green: 0.90, blue: 0.98, alpha: 1),
        NSColor(calibratedRed: 0.16, green: 0.46, blue: 0.70, alpha: 1),
    ])
    gradient?.draw(in: tilePath, angle: -90)

    // A quiet "clear water" reflection strip under the cloud.
    let reflection = NSBezierPath(
        roundedRect: NSRect(x: tile.minX + 130, y: tile.minY + 150, width: tile.width - 260, height: 80),
        xRadius: 40,
        yRadius: 40
    )
    NSColor.white.withAlphaComponent(0.14).setFill()
    reflection.fill()

    let palette = NSImage.SymbolConfiguration(paletteColors: [NSColor.white])
    let base = NSImage.SymbolConfiguration(pointSize: 470, weight: .semibold)
    let configuration = base.applying(palette)
    let candidates = ["icloud.and.arrow.up", "icloud.fill"]
    let symbol = candidates
        .compactMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
        .first?
        .withSymbolConfiguration(configuration)

    if let symbol {
        let target = NSRect(
            x: (canvas - symbol.size.width) / 2,
            y: (canvas - symbol.size.height) / 2 - 10,
            width: symbol.size.width,
            height: symbol.size.height
        )
        symbol.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1)
    }
    return true
}

guard let tiff = image.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff),
      let png = bitmap.representation(using: .png, properties: [:])
else {
    FileHandle.standardError.write(Data("could not render icon\n".utf8))
    exit(1)
}

let output = CommandLine.arguments.dropFirst().first ?? "AppIcon-1024.png"
try png.write(to: URL(fileURLWithPath: output))
