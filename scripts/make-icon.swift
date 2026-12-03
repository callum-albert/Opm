import AppKit
let size = 1024
let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()
let rect = NSRect(x: 56, y: 56, width: 912, height: 912)
let tile = NSBezierPath(roundedRect: rect, xRadius: 204, yRadius: 204)
tile.addClip()
NSGradient(colors: [NSColor(red: 0.20, green: 0.25, blue: 0.34, alpha: 1), NSColor(red: 0.065, green: 0.08, blue: 0.12, alpha: 1)])!.draw(in: rect, angle: -80)
NSColor.white.withAlphaComponent(0.12).setStroke(); tile.lineWidth = 3; tile.stroke()
let symbol = NSImage(systemSymbolName: "option", accessibilityDescription: nil)!.withSymbolConfiguration(.init(pointSize: 540, weight: .medium).applying(.init(paletteColors: [.white])))!
let symbolRect = NSRect(x: 242, y: 240, width: 540, height: 540)
symbol.draw(in: symbolRect)
image.unlockFocus()
let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
