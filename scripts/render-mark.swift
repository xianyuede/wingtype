import AppKit

// Render the supplied SVG once at build time. SwiftUI's named-image loader
// can resolve loose SVG files but show an empty image on macOS.
guard CommandLine.arguments.count == 4,
      let source=NSImage(contentsOfFile:CommandLine.arguments[1]),
      let data=source.tiffRepresentation,
      let rep=NSBitmapImageRep(data:data),rep.pixelsWide>=128,
      let png=rep.representation(using:.png,properties:[:]) else {
    fatalError("Cannot render the WingType sidebar mark")
}
try png.write(to:URL(fileURLWithPath:CommandLine.arguments[2]))

// Reject an opaque white canvas before signing the application.
guard let icon=NSImage(contentsOfFile:CommandLine.arguments[3]), !icon.representations.isEmpty else {
    fatalError("Missing application icon")
}
for case let image as NSBitmapImageRep in icon.representations {
    let mid=image.pixelsHigh/2
    guard image.hasAlpha,let edge=image.colorAt(x:0,y:mid),edge.alphaComponent < 0.25,
          let center=image.colorAt(x:image.pixelsWide/2,y:mid),center.alphaComponent > 0.95
    else {fatalError("Invalid app icon transparency at \(image.pixelsWide) px")}
}
