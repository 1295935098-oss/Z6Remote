import SwiftUI
import CoreImage
import UniformTypeIdentifiers
import PhotosUI

struct Analysis {
    var picture: UIImage
    var histogram = [Int](repeating:0,count:128)
    var wave: UIImage?
}
final class Renderer: @unchecked Sendable {
    static let shared = Renderer()
    let ctx = CIContext(options:[.cacheIntermediates:false])
    func apply(_ img: UIImage, mode: Int, lut: Cube?, scope: Int, threshold: Int) -> Analysis {
        guard var ci = CIImage(image:img) else { return Analysis(picture:img) }
        let ratio = min(1, 1280 / max(ci.extent.width,ci.extent.height))
        ci = ci.transformed(by:CGAffineTransform(scaleX:ratio,y:ratio))
        if let lut {
            ci = ci.applyingFilter("CIColorCube",parameters:["inputCubeDimension":lut.size,"inputCubeData":lut.bytes])
        }
        let w = Int(ci.extent.width), h = Int(ci.extent.height)
        guard w > 2 && h > 2 else { return Analysis(picture:img) }
        let space = CGColorSpaceCreateDeviceRGB()
        var rgba = [UInt8](repeating:0,count:w*h*4)
        ctx.render(ci,toBitmap:&rgba,rowBytes:w*4,bounds:CGRect(x:0,y:0,width:w,height:h),format:.RGBA8,colorSpace:space)
        var a = Analysis(picture:img)
        var wave = [UInt8](repeating:0,count:256*128*4)
        var prior = [Int](repeating:0,count:w)
        for y in 0..<h {
            var left = 0
            for x in 0..<w {
                let i = (y*w+x)*4
                let l = (54*Int(rgba[i])+183*Int(rgba[i+1])+19*Int(rgba[i+2])) >> 8
                let edge = abs(l-left)+abs(l-prior[x])
                prior[x] = l; left = l
                if scope == 1 { a.histogram[l/2] += 1 }
                if scope == 2 {
                    let j = ((127-l/2)*256+x*256/w)*4
                    wave[j] = 62; wave[j+1] = 255; wave[j+2] = 202
                    wave[j+3] = UInt8(min(255,Int(wave[j+3])+26))
                }
                var rgb: (UInt8,UInt8,UInt8)?
                switch mode {
                case 1 where l >= threshold*255/100 && (x+y)%14 < 7: rgb = (255,40,75)
                case 2 where edge > 65 && x > 0 && y > 0: rgb = (40,255,120)
                case 3:
                    switch l {
                    case 0..<10: rgb = (103,35,178)
                    case 10..<40: rgb = (36,91,224)
                    case 100..<120: rgb = (70,190,105)
                    case 145..<165: rgb = (240,153,174)
                    case 220..<245: rgb = (252,213,30)
                    case 245...: rgb = (255,38,55)
                    default: rgb = (UInt8(l),UInt8(l),UInt8(l))
                    }
                case 4: rgb = (UInt8(l),UInt8(l),UInt8(l))
                default: break
                }
                if let rgb { (rgba[i],rgba[i+1],rgba[i+2]) = rgb }
            }
        }
        func render(_ bytes: [UInt8], _ width: Int, _ height: Int, _ alpha: CGImageAlphaInfo) -> UIImage? {
            guard let provider = CGDataProvider(data:Data(bytes) as CFData),
                let out = CGImage(width:width,height:height,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:width*4,space:space,bitmapInfo:CGBitmapInfo(rawValue:alpha.rawValue),provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent) else { return nil }
            return UIImage(cgImage:out)
        }
        if mode != 0 || lut != nil { a.picture = render(rgba,w,h,.premultipliedLast) ?? img }
        if scope == 2 { a.wave = render(wave,256,128,.last) }
        return a
    }
}

struct Monitor: View {
    @EnvironmentObject var c: Camera
    let source: UIImage
    let interactive: Bool
    @AppStorage("monitorMode") var mode = 0
    @AppStorage("grid") var grid = 1
    @AppStorage("scope") var scope = 0
    @AppStorage("threshold") var threshold = 95
    @State var zoom = 1.0
    @State var mirror = false
    @State var lut: Cube?
    @State var loading = false
    @State var output: Analysis?
    @State var processing = false
    @State var offset = CGSize.zero
    @State var anchor = CGSize.zero
    @State var hide = false
    func refresh() {
        if processing { return }
        if mode == 0 && lut == nil && scope == 0 { output = nil; return }
        let img = source, m = mode, t = threshold, s = scope, cube = lut
        processing = true
        Task {
            output = await Task.detached(priority:.userInitiated) {
                Renderer.shared.apply(img,mode:m,lut:cube,scope:s,threshold:t)
            }.value
            processing = false
            if source !== img || mode != m || threshold != t || scope != s || lut?.id != cube?.id { refresh() }
        }
    }
    var body: some View {
        VStack(spacing:4) {
            ZStack(alignment:.bottomTrailing) {
                Image(uiImage:output?.picture ?? source).resizable().scaledToFit()
                    .overlay { guides }
                    .scaleEffect(x:mirror ? -zoom:zoom,y:zoom)
                    .offset(offset)
                    .gesture(DragGesture(minimumDistance:8).onChanged { v in
                        if zoom > 1 { offset = CGSize(width:anchor.width+v.translation.width,height:anchor.height+v.translation.height) }
                    }.onEnded { _ in anchor = offset })
                if scope != 0, let out = output {
                    Group {
                        if scope == 2, let wave = out.wave { Image(uiImage:wave).resizable() }
                        else {
                            Canvas { ctx,size in
                                let peak = Double(out.histogram.max() ?? 1)
                                for (i,n) in out.histogram.enumerated() {
                                    let h = size.height*sqrt(Double(n)/max(1,peak))
                                    ctx.fill(Path(CGRect(x:Double(i)*size.width/128,y:size.height-h,width:size.width/128+0.3,height:h)),with:.color(.mint))
                                }
                            }
                        }
                    }.frame(width:140,height:70).background(.black.opacity(0.68)).allowsHitTesting(false)
                }
            }.clipped()
            ScrollView(.horizontal,showsIndicators:false) {
                HStack {
                    Menu(["原色","斑马","峰值","伪色","黑白"][mode]) {
                        ForEach(0..<5,id:\.self) { i in Button(["原色","斑马","峰值","伪色","黑白"][i]) { mode = i } }
                        ForEach([80,90,95,100],id:\.self) { i in Button("斑马线 \(i)%") { threshold = i; mode = 1 } }
                    }
                    Button(["无网格","九宫格","16:9","2.39:1","1:1","9:16"][grid]) { grid = (grid+1)%6 }
                    Button(["示波器","直方图","波形"][scope]) { scope = (scope+1)%3 }
                    Button("\(Int(zoom))×") { zoom = zoom == 4 ? 1 : zoom*2; offset = .zero; anchor = .zero }
                    Button("镜像") { mirror.toggle() }
                    Button(lut == nil ? "导入 LUT":"移除 LUT") { if lut == nil { loading = true } else { lut = nil } }
                }.buttonStyle(.bordered).font(.caption)
            }
        }.onAppear { refresh() }
        .onChange(of:ObjectIdentifier(source)) { refresh() }
        .onChange(of:[mode,scope,threshold]) { refresh() }
        .onChange(of:lut?.id) { refresh() }
        .fileImporter(isPresented:$loading,allowedContentTypes:[.data]) { result in
            do {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let size = try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
                guard size < 16000000 else { throw Problem("LUT 文件过大") }
                lut = try Cube(String(contentsOf:url,encoding:.utf8))
            } catch { c.note(error.localizedDescription) }
        }
    }
    var guides: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            Canvas { ctx,size in
                var lines = Path()
                if grid == 1 {
                    for n in [1.0/3,2.0/3] {
                        lines.move(to:CGPoint(x:w*n,y:0)); lines.addLine(to:CGPoint(x:w*n,y:h))
                        lines.move(to:CGPoint(x:0,y:h*n)); lines.addLine(to:CGPoint(x:w,y:h*n))
                    }
                } else if grid > 1 {
                    let r = [1,1,16.0/9,2.39,1,9.0/16][grid]
                    let a = min(w,h*r), b = min(h,w/r)
                    lines.addRect(CGRect(x:(w-a)/2,y:(h-b)/2,width:a,height:b))
                }
                ctx.stroke(lines,with:.color(.white.opacity(0.64)),lineWidth:0.8)
                if interactive {
                    for b in c.boxes {
                        ctx.stroke(Path(b.applying(CGAffineTransform(scaleX:w,y:h))),with:.color(.mint),lineWidth:1.4)
                    }
                }
            }.contentShape(Rectangle()).onTapGesture { p in
                if interactive && w > 0 && h > 0 { c.focus(CGPoint(x:p.x/w,y:p.y/h)) }
            }
        }
    }
}

