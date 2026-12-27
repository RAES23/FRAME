import AppKit
let img = NSImage(size: NSSize(width: 1024, height: 1024), flipped: false) { _ in
    let bg = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGradient(starting: NSColor(white: 0.08, alpha: 1), ending: NSColor(white: 0.17, alpha: 1))!.draw(in: bg, angle: 90)
    func ring(_ p: NSBezierPath, _ c: NSColor, _ w: CGFloat) { c.setStroke(); p.lineWidth = w; p.stroke() }
    ring(NSBezierPath(roundedRect: NSRect(x: 230, y: 230, width: 564, height: 564), xRadius: 90, yRadius: 90), .systemBlue, 36)
    let dots = NSBezierPath(ovalIn: NSRect(x: 322, y: 322, width: 380, height: 380)); dots.setLineDash([8, 30], count: 2, phase: 0)
    ring(dots, .systemPurple, 16)
    ring(NSBezierPath(ovalIn: NSRect(x: 372, y: 372, width: 280, height: 280)), .systemPurple, 24)
    let play = NSBezierPath(); play.move(to: NSPoint(x: 465, y: 430)); play.line(to: NSPoint(x: 465, y: 594)); play.line(to: NSPoint(x: 605, y: 512)); play.close()
    NSColor.white.setFill(); play.fill(); return true
}
try! NSBitmapImageRep(data: img.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "icon.png"))
