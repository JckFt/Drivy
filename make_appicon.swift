import AppKit

// Uso: swift make_appicon.swift <input> <output.png> <sizePx> <hexRRGGBB>
// Icona app in stile macOS: quadrato trasparente con un rettangolo arrotondato
// (margini ~10%) riempito di colore <hex>, e sopra il disco luminoso in blend "screen".

let args = CommandLine.arguments
guard args.count >= 5, let size = Int(args[3]) else {
    FileHandle.standardError.write("Uso: make_appicon.swift input output.png sizePx hexRRGGBB\n".data(using: .utf8)!)
    exit(1)
}
let inPath = args[1], outPath = args[2], hex = args[4]

func comp(_ s: Substring) -> CGFloat { CGFloat(Int(s, radix: 16) ?? 0) / 255.0 }
let hx = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
guard hx.count == 6 else { FileHandle.standardError.write("hex non valido\n".data(using: .utf8)!); exit(2) }
let r = comp(hx.prefix(2)), g = comp(hx.dropFirst(2).prefix(2)), b = comp(hx.dropFirst(4).prefix(2))

guard let img = NSImage(contentsOfFile: inPath),
      let tiff = img.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let cg = rep.cgImage else {
    FileHandle.standardError.write("Impossibile leggere \(inPath)\n".data(using: .utf8)!); exit(3)
}
let srcW = CGFloat(rep.pixelsWide), srcH = CGFloat(rep.pixelsHigh)

guard let outRep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
      let ctx = NSGraphicsContext(bitmapImageRep: outRep) else {
    FileHandle.standardError.write("Contesto fallito\n".data(using: .utf8)!); exit(4)
}

let S = CGFloat(size)
let margin = S * 0.10                    // ~10% di margine trasparente
let content = CGRect(x: margin, y: margin, width: S - 2*margin, height: S - 2*margin)
let radius = content.width * 0.2237      // raggio in stile icona macOS

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = ctx
let c = ctx.cgContext
// Ritaglia alla forma arrotondata
c.addPath(CGPath(roundedRect: content, cornerWidth: radius, cornerHeight: radius, transform: nil))
c.clip()
// Sfondo blu notte
c.setFillColor(CGColor(red: r, green: g, blue: b, alpha: 1))
c.fill(content)
// Disco luminoso in "screen", aspect-fill centrato (ritagliato dagli angoli)
let scale = max(content.width / srcW, content.height / srcH)
let dw = srcW * scale, dh = srcH * scale
let dst = CGRect(x: (S - dw) / 2, y: (S - dh) / 2, width: dw, height: dh)
c.setBlendMode(.screen)
c.interpolationQuality = .high
c.draw(cg, in: dst)
NSGraphicsContext.restoreGraphicsState()

guard let png = outRep.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write("PNG fallito\n".data(using: .utf8)!); exit(5)
}
try! png.write(to: URL(fileURLWithPath: outPath))
print("App icon (squircle): \(size)x\(size) bg #\(hx) -> \(outPath)")
