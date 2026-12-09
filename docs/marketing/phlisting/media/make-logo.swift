// Draws the Product Hunt logo: the app icon's own gradient and sparkles mark (same values as
// scripts/make-icon.swift), on a full-bleed opaque square, since Product Hunt rounds the corners.
//   swift make-logo.swift <out.png> [size=240]
import AppKit

let args = CommandLine.arguments
let out = URL(fileURLWithPath: args[1])
let size = CGFloat(args.count > 2 ? Double(args[2])! : 240)

// Opaque 24-bit: an RGB context with no alpha channel.
let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
let rect = NSRect(x: 0, y: 0, width: size, height: size)
NSGradient(colors: [NSColor(srgbRed: 0.10, green: 0.78, blue: 0.72, alpha: 1),
                    NSColor(srgbRed: 0.13, green: 0.40, blue: 0.92, alpha: 1)])!
    .draw(in: NSBezierPath(rect: rect), angle: -60)
// In the icon the mark is 430 pt on an 824 pt tile; keep that ratio (about 15% padding each side).
let cfg = NSImage.SymbolConfiguration(pointSize: size * 430 / 824, weight: .semibold)
    .applying(.init(paletteColors: [.white]))
let sym = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)!.withSymbolConfiguration(cfg)!
sym.draw(in: NSRect(x: (size - sym.size.width) / 2, y: (size - sym.size.height) / 2,
                    width: sym.size.width, height: sym.size.height))
NSGraphicsContext.restoreGraphicsState()
let dest = CGImageDestinationCreateWithURL(out as CFURL, "public.png" as CFString, 1, nil)!
CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
precondition(CGImageDestinationFinalize(dest), "could not write \(out.path)")
