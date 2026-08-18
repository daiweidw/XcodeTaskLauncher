import AppKit
import Foundation

private let canvasSize: CGFloat = 1024

private func color(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
    NSColor(
        calibratedRed: CGFloat((hex >> 16) & 0xff) / 255,
        green: CGFloat((hex >> 8) & 0xff) / 255,
        blue: CGFloat(hex & 0xff) / 255,
        alpha: alpha
    )
}

private func roundedPath(_ rect: NSRect, radius: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
}

private func fill(_ path: NSBezierPath, with fillColor: NSColor) {
    fillColor.setFill()
    path.fill()
}

private func stroke(
    _ path: NSBezierPath,
    with strokeColor: NSColor,
    width: CGFloat,
    lineCap: NSBezierPath.LineCapStyle = .round,
    lineJoin: NSBezierPath.LineJoinStyle = .round
) {
    strokeColor.setStroke()
    path.lineWidth = width
    path.lineCapStyle = lineCap
    path.lineJoinStyle = lineJoin
    path.stroke()
}

private func makeIcon() -> NSImage {
    let image = NSImage(size: NSSize(width: canvasSize, height: canvasSize))
    image.lockFocus()
    defer { image.unlockFocus() }

    guard let context = NSGraphicsContext.current else { return image }
    context.imageInterpolation = .high
    NSColor.clear.setFill()
    NSRect(x: 0, y: 0, width: canvasSize, height: canvasSize).fill()

    let baseRect = NSRect(x: 64, y: 64, width: 896, height: 896)
    let basePath = roundedPath(baseRect, radius: 205)

    NSGraphicsContext.saveGraphicsState()
    let baseShadow = NSShadow()
    baseShadow.shadowColor = color(0x071014, alpha: 0.46)
    baseShadow.shadowBlurRadius = 34
    baseShadow.shadowOffset = NSSize(width: 0, height: -20)
    baseShadow.set()
    fill(basePath, with: color(0x10191D))
    NSGraphicsContext.restoreGraphicsState()

    let baseGradient = NSGradient(colors: [
        color(0x2C4143),
        color(0x1B292E),
        color(0x10171B)
    ])!
    baseGradient.draw(in: basePath, angle: -75)

    let insetBorder = roundedPath(baseRect.insetBy(dx: 7, dy: 7), radius: 198)
    stroke(insetBorder, with: color(0xFFFFFF, alpha: 0.13), width: 9)

    // A soft upper highlight gives the icon depth without reducing small-size clarity.
    NSGraphicsContext.saveGraphicsState()
    basePath.addClip()
    let highlight = NSGradient(colors: [
        color(0xFFFFFF, alpha: 0.16),
        color(0xFFFFFF, alpha: 0)
    ])!
    highlight.draw(
        in: NSRect(x: 90, y: 545, width: 844, height: 360),
        angle: -90
    )
    NSGraphicsContext.restoreGraphicsState()

    let backPanelRect = NSRect(x: 255, y: 315, width: 480, height: 470)
    let backPanel = roundedPath(backPanelRect, radius: 92)
    NSGraphicsContext.saveGraphicsState()
    let panelShadow = NSShadow()
    panelShadow.shadowColor = color(0x071014, alpha: 0.32)
    panelShadow.shadowBlurRadius = 26
    panelShadow.shadowOffset = NSSize(width: 0, height: -13)
    panelShadow.set()
    fill(backPanel, with: color(0x52D6C1))
    NSGraphicsContext.restoreGraphicsState()

    let backGradient = NSGradient(colors: [color(0x7BE4D4), color(0x38BDAA)])!
    backGradient.draw(in: backPanel, angle: -65)

    let middlePanelRect = NSRect(x: 210, y: 272, width: 480, height: 480)
    let middlePanel = roundedPath(middlePanelRect, radius: 92)
    fill(middlePanel, with: color(0xA6E9E3))
    stroke(middlePanel, with: color(0xFFFFFF, alpha: 0.44), width: 7)

    let frontPanelRect = NSRect(x: 162, y: 222, width: 500, height: 510)
    let frontPanel = roundedPath(frontPanelRect, radius: 94)
    NSGraphicsContext.saveGraphicsState()
    let frontShadow = NSShadow()
    frontShadow.shadowColor = color(0x081114, alpha: 0.36)
    frontShadow.shadowBlurRadius = 28
    frontShadow.shadowOffset = NSSize(width: 0, height: -15)
    frontShadow.set()
    fill(frontPanel, with: color(0xF3F7F5))
    NSGraphicsContext.restoreGraphicsState()

    stroke(frontPanel, with: color(0xFFFFFF, alpha: 0.68), width: 8)

    NSGraphicsContext.saveGraphicsState()
    frontPanel.addClip()
    color(0xDDE9E7).setFill()
    NSRect(x: 162, y: 614, width: 500, height: 118).fill()
    NSGraphicsContext.restoreGraphicsState()

    for (index, dotColor) in [0xFFB44A, 0x52D6C1, 0x749DA8].enumerated() {
        let dot = NSBezierPath(ovalIn: NSRect(x: 218 + CGFloat(index) * 46, y: 652, width: 25, height: 25))
        fill(dot, with: color(UInt32(dotColor)))
    }

    // Compact code/project mark inside the foreground window.
    let leftBracket = NSBezierPath()
    leftBracket.move(to: NSPoint(x: 350, y: 534))
    leftBracket.line(to: NSPoint(x: 285, y: 477))
    leftBracket.line(to: NSPoint(x: 350, y: 420))
    stroke(leftBracket, with: color(0x25363B), width: 31)

    let rightBracket = NSBezierPath()
    rightBracket.move(to: NSPoint(x: 447, y: 534))
    rightBracket.line(to: NSPoint(x: 512, y: 477))
    rightBracket.line(to: NSPoint(x: 447, y: 420))
    stroke(rightBracket, with: color(0x25363B), width: 31)

    let slash = NSBezierPath()
    slash.move(to: NSPoint(x: 424, y: 558))
    slash.line(to: NSPoint(x: 374, y: 395))
    stroke(slash, with: color(0x38BDAA), width: 25)

    // External-open arrow: dark keyline for legibility, then warm command color.
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 535, y: 345))
    arrow.line(to: NSPoint(x: 795, y: 605))
    arrow.move(to: NSPoint(x: 652, y: 605))
    arrow.line(to: NSPoint(x: 795, y: 605))
    arrow.line(to: NSPoint(x: 795, y: 462))

    NSGraphicsContext.saveGraphicsState()
    let arrowShadow = NSShadow()
    arrowShadow.shadowColor = color(0x071014, alpha: 0.42)
    arrowShadow.shadowBlurRadius = 19
    arrowShadow.shadowOffset = NSSize(width: 0, height: -8)
    arrowShadow.set()
    stroke(arrow, with: color(0x182126), width: 99)
    NSGraphicsContext.restoreGraphicsState()
    stroke(arrow, with: color(0xFFB44A), width: 67)

    let arrowHighlight = NSBezierPath()
    arrowHighlight.move(to: NSPoint(x: 555, y: 369))
    arrowHighlight.line(to: NSPoint(x: 777, y: 591))
    stroke(arrowHighlight, with: color(0xFFD58D, alpha: 0.72), width: 12)

    return image
}

private func writePNG(_ image: NSImage, pixels: Int, to url: URL) throws {
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        throw CocoaError(.fileWriteUnknown)
    }

    bitmap.size = NSSize(width: pixels, height: pixels)
    guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
        throw CocoaError(.fileWriteUnknown)
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    image.draw(
        in: NSRect(x: 0, y: 0, width: pixels, height: pixels),
        from: NSRect(x: 0, y: 0, width: canvasSize, height: canvasSize),
        operation: .copy,
        fraction: 1
    )
    context.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()

    guard let data = bitmap.representation(using: .png, properties: [:]) else {
        throw CocoaError(.fileWriteUnknown)
    }
    try data.write(to: url, options: .atomic)
}

let projectRoot = URL(
    fileURLWithPath: CommandLine.arguments.dropFirst().first ?? FileManager.default.currentDirectoryPath,
    isDirectory: true
)
let masterIcon = makeIcon()
let masterURL = projectRoot.appendingPathComponent("Design/AppIcon-1024.png")
try writePNG(masterIcon, pixels: 1024, to: masterURL)

let appIconDirectory = projectRoot.appendingPathComponent(
    "XcodeTaskLauncher/Resources/Assets.xcassets/AppIcon.appiconset",
    isDirectory: true
)
let outputs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (filename, pixels) in outputs {
    try writePNG(
        masterIcon,
        pixels: pixels,
        to: appIconDirectory.appendingPathComponent(filename)
    )
}

print("Generated app icon master and \(outputs.count) asset sizes.")
