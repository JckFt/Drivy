import AppKit

// Uso: swift make_menubar.swift <input> <output.png> <alturaPx>
// Carica l'immagine a contorno, la RITAGLIA al contenuto, ISPESSISCE il tratto
// (dilatazione) e la ricolora in NERO+alpha (immagine "template" per la barra dei
// menu, che il sistema mostra bianca su barra scura). Resta un contorno, senza sfondo.

let args = CommandLine.arguments
guard args.count >= 4, let targetH = Int(args[3]) else {
    FileHandle.standardError.write("Uso: make_menubar.swift input output.png altezzaPx\n".data(using: .utf8)!)
    exit(1)
}
let inPath = args[1], outPath = args[2]

guard let img = NSImage(contentsOfFile: inPath),
      let tiff = img.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let base = rep.bitmapData else {
    FileHandle.standardError.write("Impossibile leggere \(inPath)\n".data(using: .utf8)!); exit(2)
}

let w = rep.pixelsWide, h = rep.pixelsHigh
let spp = rep.samplesPerPixel
let bpr = rep.bytesPerRow
let aIdx = rep.bitmapFormat.contains(.alphaFirst) ? 0 : spp - 1

// Bounding box dell'alpha
var minX = w, minY = h, maxX = -1, maxY = -1
for y in 0..<h {
    let row = base + y * bpr
    for x in 0..<w {
        if (row + x * spp)[aIdx] > 12 {
            if x < minX { minX = x }; if x > maxX { maxX = x }
            if y < minY { minY = y }; if y > maxY { maxY = y }
        }
    }
}
if maxX < 0 { FileHandle.standardError.write("Immagine vuota\n".data(using: .utf8)!); exit(3) }

let bboxW = maxX - minX + 1, bboxH = maxY - minY + 1
guard let cg = rep.cgImage,
      let cropped = cg.cropping(to: CGRect(x: minX, y: minY, width: bboxW, height: bboxH)) else {
    FileHandle.standardError.write("Crop fallito\n".data(using: .utf8)!); exit(4)
}

// Dilatazione: ~2% del lato maggiore, per ispessire il tratto sottile
let dilate = max(2, Int((Double(max(bboxW, bboxH)) * 0.022).rounded()))
let padW = bboxW + 2 * dilate, padH = bboxH + 2 * dilate

guard let interRep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: padW, pixelsHigh: padH,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
      let ictx = NSGraphicsContext(bitmapImageRep: interRep) else {
    FileHandle.standardError.write("Contesto intermedio fallito\n".data(using: .utf8)!); exit(5)
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = ictx
let ic = ictx.cgContext
ic.interpolationQuality = .high
// Disegna la sagoma molte volte su un anello di raggio = dilate (dilatazione morfologica)
var offs: [(Int, Int)] = [(0, 0)]
let steps = 20
for i in 0..<steps {
    let a = Double(i) / Double(steps) * 2 * Double.pi
    offs.append((Int((Double(dilate) * cos(a)).rounded()), Int((Double(dilate) * sin(a)).rounded())))
}
for (dx, dy) in offs {
    ic.draw(cropped, in: CGRect(x: dilate + dx, y: dilate + dy, width: bboxW, height: bboxH))
}
// Ricolora in nero mantenendo l'alpha
ic.setBlendMode(.sourceAtop)
ic.setFillColor(CGColor(gray: 0, alpha: 1))
ic.fill(CGRect(x: 0, y: 0, width: padW, height: padH))
NSGraphicsContext.restoreGraphicsState()

// Downscale all'altezza finale
let targetW = max(1, Int((Double(padW) * Double(targetH) / Double(padH)).rounded()))
guard let interCG = interRep.cgImage,
      let outRep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: targetW, pixelsHigh: targetH,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
      let octx = NSGraphicsContext(bitmapImageRep: outRep) else {
    FileHandle.standardError.write("Contesto finale fallito\n".data(using: .utf8)!); exit(6)
}
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = octx
octx.cgContext.interpolationQuality = .high
octx.cgContext.draw(interCG, in: CGRect(x: 0, y: 0, width: targetW, height: targetH))
NSGraphicsContext.restoreGraphicsState()

guard let png = outRep.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write("PNG fallito\n".data(using: .utf8)!); exit(7)
}
try! png.write(to: URL(fileURLWithPath: outPath))
print("Menu bar: \(targetW)x\(targetH), dilate=\(dilate) -> \(outPath)")
