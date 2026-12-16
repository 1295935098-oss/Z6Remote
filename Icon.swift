import AppKit
import CoreGraphics

let size = 1024
let ctx = CGContext(data:nil,width:size,height:size,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
let bg = CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:[CGColor(red:0.07,green:0.18,blue:0.21,alpha:1),CGColor(red:0.015,green:0.035,blue:0.07,alpha:1)] as CFArray,locations:nil)!
ctx.drawLinearGradient(bg,start:CGPoint(x:60,y:1024),end:CGPoint(x:840,y:0),options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
ctx.translateBy(x:512,y:512)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
for i in 0..<6 {
    let p = CGFloat(i)/5
    ctx.setStrokeColor(red:0.28+0.54*p,green:0.92,blue:0.78+0.18*p,alpha:1)
    ctx.setLineWidth(64)
    ctx.move(to:CGPoint(x:0,y:336))
    ctx.addArc(center:.zero,radius:336,startAngle:.pi/2,endAngle:0.83,clockwise:true)
    ctx.addLine(to:CGPoint(x:98,y:-58))
    ctx.strokePath()
    ctx.rotate(by:.pi/3)
}
ctx.setFillColor(red:0.99,green:0.46,blue:0.22,alpha:1)
ctx.fillEllipse(in:CGRect(x:-49,y:-49,width:98,height:98))
let png = NSBitmapImageRep(cgImage:ctx.makeImage()!).representation(using:.png,properties:[:])!
try png.write(to:URL(fileURLWithPath:"App/Assets.xcassets/AppIcon.appiconset/Icon.png"))

