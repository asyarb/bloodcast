import AppKit

let args = CommandLine.arguments
guard args.count == 4, let canvas = Int(args[2]) else { fatalError("usage: compose <in.png> <canvas px> <out.png>") }
let (fullBleedRender, centredWithIcnsShadow) = (args[1], args[3])
let rep = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: fullBleedRender)))!
let body = rep.pixelsWide
let ctx = CGContext(data: nil, width: canvas, height: canvas, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let unit = CGFloat(canvas) / 1024
ctx.setShadow(offset: CGSize(width: 0, height: -10 * unit), blur: 24 * unit,
              color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.3))
let inset = (canvas - body) / 2
ctx.draw(rep.cgImage!, in: CGRect(x: inset, y: inset, width: body, height: body))
let out = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! out.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: centredWithIcnsShadow))
