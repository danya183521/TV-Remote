// Draws the installer window's background: swift scripts/dmg/make-background.swift <out.png> <scale>
import AppKit

let out = CommandLine.arguments[1]
let scale = CGFloat(Double(CommandLine.arguments[2]) ?? 1)
let size = CGSize(width: 640, height: 400)
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = size
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

// A mid tone: Finder writes the icon names in black in light mode and in white in dark mode.
NSGradient(colors: [NSColor(red: 0.40, green: 0.43, blue: 0.48, alpha: 1), NSColor(red: 0.47, green: 0.49, blue: 0.53, alpha: 1)])!
    .draw(in: NSRect(origin: .zero, size: size), angle: -90)

// A soft arrow from the app to the Applications folder.
let arrow = NSBezierPath()
arrow.lineWidth = 5
arrow.lineCapStyle = .round
arrow.lineJoinStyle = .round
arrow.move(to: NSPoint(x: 272, y: 215))
arrow.line(to: NSPoint(x: 366, y: 215))
arrow.move(to: NSPoint(x: 346, y: 235))
arrow.line(to: NSPoint(x: 368, y: 215))
arrow.line(to: NSPoint(x: 346, y: 195))
NSColor(white: 1, alpha: 0.6).setStroke()
arrow.stroke()

let paragraph = NSMutableParagraphStyle()
paragraph.alignment = .center
let title = NSAttributedString(string: "Drag TV Remote to Applications", attributes: [
    .font: NSFont.systemFont(ofSize: 17, weight: .semibold),
    .foregroundColor: NSColor.white,
    .paragraphStyle: paragraph,
])
title.draw(in: NSRect(x: 0, y: 330, width: size.width, height: 26))
let note = NSAttributedString(string: "Then open it from Applications and choose your Apple TV in the menu bar", attributes: [
    .font: NSFont.systemFont(ofSize: 12, weight: .regular),
    .foregroundColor: NSColor(white: 1, alpha: 0.85),
    .paragraphStyle: paragraph,
])
note.draw(in: NSRect(x: 0, y: 44, width: size.width, height: 18))

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
