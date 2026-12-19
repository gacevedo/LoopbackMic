// Generates LoopbackMic's app icon, Resources/AppIcon.icon: the menu-bar icon (a ring around a
// red waveform) as an Icon Composer document with light and dark appearances. The Makefile
// compiles it with actool; macOS draws the tile and glass effects and picks the appearance.
//
//   swift Tools/make-icon.swift Resources/AppIcon.icon
//
// The waveform is drawn here rather than taken from SF Symbols, whose license doesn't allow
// them in app icons.
import AppKit

let canvas: CGFloat = 1024

/// A 1024 px transparent layer drawn by `body`.
func layer(_ body: () -> Void) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(canvas), pixelsHigh: Int(canvas),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    body()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let center = NSPoint(x: canvas / 2, y: canvas / 2)
let ringOuter: CGFloat = 700

/// Same proportions as the 20 pt menu-bar icon: 1.5 pt stroke on an 18 pt outer diameter.
func ring(color: NSColor) -> NSBitmapImageRep {
    layer {
        let stroke = ringOuter * 1.5 / 18
        let d = ringOuter - stroke
        let path = NSBezierPath(ovalIn: NSRect(x: center.x - d / 2, y: center.y - d / 2, width: d, height: d))
        path.lineWidth = stroke
        color.set()
        path.stroke()
    }
}

/// Rounded red bars, tallest in the middle.
func waveform() -> NSBitmapImageRep {
    layer {
        let heights: [CGFloat] = [0.22, 0.46, 0.74, 0.5, 1.0, 0.62, 0.84, 0.4, 0.2]
        let scale = ringOuter / 600
        let barWidth = 30 * scale
        let gap = 13 * scale
        let maxHeight = 300 * scale
        let total = CGFloat(heights.count) * barWidth + CGFloat(heights.count - 1) * gap
        NSColor(srgbRed: 1, green: 0.23, blue: 0.19, alpha: 1).set()   // systemRed
        for (i, h) in heights.enumerated() {
            let height = max(barWidth, maxHeight * h)
            let bar = NSRect(x: center.x - total / 2 + CGFloat(i) * (barWidth + gap),
                             y: center.y - height / 2, width: barWidth, height: height)
            NSBezierPath(roundedRect: bar, xRadius: barWidth / 2, yRadius: barWidth / 2).fill()
        }
    }
}

func writePNG(_ rep: NSBitmapImageRep, to url: URL) throws {
    try rep.representation(using: .png, properties: [:])!.write(to: url)
}

guard let out = CommandLine.arguments.dropFirst().first, out.hasSuffix(".icon") else {
    print("usage: make-icon.swift OUT.icon")
    exit(2)
}
let icon = URL(fileURLWithPath: out)
let assets = icon.appendingPathComponent("Assets")
let fm = FileManager.default
try? fm.removeItem(at: icon)
try fm.createDirectory(at: assets, withIntermediateDirectories: true)

try writePNG(ring(color: .white), to: assets.appendingPathComponent("ring.png"))   // colored by its fill
try writePNG(waveform(), to: assets.appendingPathComponent("waveform.png"))

// Light: white tile, near-black ring. Dark: charcoal tile, white ring. Red waveform in both.
let json = """
{
  "fill-specializations" : [
    { "value" : { "automatic-gradient" : "srgb:0.94000,0.94000,0.94000,1.00000" } },
    { "appearance" : "dark", "value" : { "automatic-gradient" : "srgb:0.17000,0.17000,0.18000,1.00000" } }
  ],
  "groups" : [
    {
      "layers" : [
        { "image-name" : "waveform.png", "name" : "waveform" },
        {
          "fill-specializations" : [
            { "value" : { "solid" : "srgb:0.12000,0.12000,0.12000,1.00000" } },
            { "appearance" : "dark", "value" : { "solid" : "srgb:1.00000,1.00000,1.00000,1.00000" } }
          ],
          "image-name" : "ring.png",
          "name" : "ring"
        }
      ],
      "shadow" : { "kind" : "neutral", "opacity" : 0.5 }
    }
  ],
  "supported-platforms" : { "squares" : [ "macOS" ] }
}

"""
try Data(json.utf8).write(to: icon.appendingPathComponent("icon.json"))
print("Wrote \(icon.path)")
