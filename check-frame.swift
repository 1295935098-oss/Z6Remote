// Simulator checks only. Do not add this file to the application.
import CoreGraphics
import Foundation
import ImageIO

let url = URL(fileURLWithPath: CommandLine.arguments[1])
guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let frame = CGImageSourceCreateImageAtIndex(source, 0, nil) else { exit(1) }
let width = 300, height = 500
let data = UnsafeMutablePointer<UInt8>.allocate(capacity: width * height)
defer { data.deallocate() }
guard let canvas = CGContext(data: data, width: width, height: height,
    bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
    bitmapInfo: CGImageAlphaInfo.none.rawValue) else { exit(1) }
canvas.draw(frame, in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
var light = 0, dark = 0
for i in (width * 28)..<(width * (height - 28)) {
    if data[i] > 76 { light += 1 }
    if data[i] < 50 { dark += 1 }
}
print("Frame \(url.lastPathComponent) light=\(light) dark=\(dark)")
// Empty launch screens and bright SpringBoard wallpaper do not qualify.
exit(light > 75 && dark > 32000 ? 0 : 1)
