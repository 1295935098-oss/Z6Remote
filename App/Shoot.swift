import SwiftUI
import PhotosUI
import QuickLook
import OpenCineNikon

struct Shoot: View {
    @EnvironmentObject var c: Camera
    @EnvironmentObject var feed: ExternalFeed
    @State var sample: UIImage?
    @State var photo: PhotosPickerItem?
    @State var pulses = 50
    @State var video = false
    @State var clean = false
    @State var timer = 0
    @State var review: URL?
    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height*1.18
            let layout = wide ? AnyLayout(HStackLayout(spacing:10)) : AnyLayout(VStackLayout(spacing:10))
            layout {
                VStack(spacing:6) {
                    if !clean { telemetry }
                    if let img = feed.image ?? c.frame ?? sample {
                        Monitor(source:img,interactive:c.frame != nil && feed.image == nil)
                    } else {
                        Spacer()
                        Image(systemName:"viewfinder").font(.system(size:48,weight:.ultraLight)).foregroundStyle(.mint)
                        Text(c.session == nil ? "等待视频源":"取景待机").font(.title3.bold())
                        if c.session != nil { Button("开启即时取景") { c.toggleLive() }.buttonStyle(.borderedProminent).disabled(c.busy) }
                        PhotosPicker("选择照片试用监看工具",selection:$photo,matching:.images)
                        Spacer()
                    }
                    if sample != nil && feed.image == nil && c.frame == nil {
                        Button("本地照片 · 退出预览") { sample = nil }
                    }
                    if !c.sequence.isEmpty { Button("停止 · "+c.sequence) { c.batch?.cancel() }.tint(.orange) }
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
                if !clean && (c.session != nil || feed.active) {
                    ScrollView {
                        VStack(spacing:12) {
                            if feed.active {
                                Button(feed.saving ? "结束本机 MOV":"录制采集卡 MOV") { feed.record(!feed.saving) }.tint(.orange)
                                Text(feed.status).font(.caption)
                            }
                            if let s = c.session {
                                HStack {
                                    Button(c.live ? "关闭取景":"开启取景") { c.toggleLive() }.disabled(c.recording || c.busy)
                                    Spacer()
                                    Menu(timer == 0 ? "即时":"延迟 \(timer)s") {
                                        ForEach([0,2,5,10],id:\.self) { n in Button("\(n) 秒") { timer = n } }
                                    }
                                    if let url = c.lastShot { Button { review = url } label: { Image(systemName:"photo.stack") } }
                                }.font(.subheadline)
                                shutter
                                Picker("快捷参数",selection:$video) {
                                    Text("照片参数").tag(false)
                                    Text("视频参数").tag(true)
                                }.pickerStyle(.segmented)
                                exposure
                                HStack {
                                    ForEach([true,false],id:\.self) { near in
                                        Button(near ? "近":"远") {
                                            c.run { let r = await s.mfDrive(towardNear:near,pulses:UInt32(pulses)); c.note(String(describing:r)) }
                                        }
                                    }
                                    Stepper("MF \(pulses)",value:$pulses,in:5...1000,step:5)
                                }.buttonStyle(.bordered).disabled(c.busy)
                            }
                        }.padding(12)
                    }.frame(width:wide ? min(335,geo.size.width*0.42) : nil,height:wide ? nil:min(320,geo.size.height*0.48))
                     .background(Color(white:0.085),in:RoundedRectangle(cornerRadius:20))
                }
            }.padding(6)
        }.overlay(alignment:.topTrailing) {
            Button { clean.toggle() } label: { Image(systemName:clean ? "arrow.down.right.and.arrow.up.left":"arrow.up.left.and.arrow.down.right").padding(8).background(.black.opacity(0.65),in:Circle()) }
        }
        .toolbar(clean ? .hidden : .visible,for:.tabBar)
        .onChange(of:photo) { _,p in Task {
            if let bytes = try? await p?.loadTransferable(type:Data.self), let img = UIImage(data:bytes) {
                sample = await img.byPreparingThumbnail(ofSize:CGSize(width:1920,height:1920)) ?? img
            }
            photo = nil
        } }.quickLookPreview($review)
    }
    var telemetry: some View {
        HStack {
            Text(feed.active ? "UVC" : c.session?.identity.model ?? "LOCAL")
                .foregroundStyle(.mint)
            if let battery = c.settings[0x5001] { Text(battery.label(battery.current)) }
            Text(c.meters).lineLimit(1).minimumScaleFactor(0.6)
            Spacer()
            if c.recording { Text("● REC").foregroundStyle(.red) }
        }.font(.caption.monospacedDigit()).padding(.leading,6).padding(.trailing,36)
    }
    var shutter: some View {
        HStack {
            Button("AF") { c.focus() }.font(.headline).frame(width:55,height:48).background(.thinMaterial,in:Capsule())
            Spacer()
            Button { c.shoot(delay:timer) } label: {
                Circle().fill(.white).padding(5).overlay(Circle().stroke(.white,lineWidth:2)).frame(width:64,height:64)
            }.accessibilityLabel("拍照").disabled(c.recording || !c.sequence.isEmpty)
            Spacer()
            Button { c.movie() } label: {
                RoundedRectangle(cornerRadius:c.recording ? 4:22).fill(.red).frame(width:c.recording ? 24:40,height:c.recording ? 24:40).frame(width:50,height:50).overlay(Circle().stroke(.secondary,lineWidth:1))
            }.accessibilityLabel(c.recording ? "停录":"录像").disabled(!c.sequence.isEmpty)
        }.disabled(c.busy)
    }
    var exposure: some View {
        let ids: [UInt32] = video ? [0xd1a8,0xd1a9,0xd1aa,0xd1ab,0xd23a,0xd1fa] : [c.settings[0xd100] == nil ? 0x500d:0xd100,0x5007,0x500f,0x5010,0x5005,0x500a]
        return LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:6),count:3),spacing:6) {
            ForEach(ids,id:\.self) { id in
                Menu {
                    if let x = c.settings[id], x.writable {
                        ForEach(x.options,id:\.self) { v in
                            Button(x.label(v)+(v == x.current ? " ✓":"")) { c.write(x,v) }
                        }
                    }
                    Button("重新读取") { if let s = c.session { c.run { await c.read(s,[id]) } } }
                } label: {
                    VStack(spacing:2) {
                        Text(titleFor(id)).font(.caption2).foregroundStyle(.secondary)
                        Text(c.settings[id].map { $0.label($0.current) } ?? "—").font(.subheadline.monospacedDigit().bold())
                    }.lineLimit(1).minimumScaleFactor(0.55).frame(maxWidth:.infinity).padding(.vertical,6).background(.black.opacity(0.48),in:RoundedRectangle(cornerRadius:9))
                }.disabled(c.busy)
            }
        }
    }
}

