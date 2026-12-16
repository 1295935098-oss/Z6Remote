import SwiftUI
import PhotosUI
import OpenCineNikon

@main struct RemoteApp: App {
    @StateObject var sound = Sound()
    @StateObject var feed = ExternalFeed()
    @StateObject var camera = Camera()
    var body: some Scene {
        WindowGroup {
            Root().environmentObject(camera).environmentObject(feed).environmentObject(sound).preferredColorScheme(.dark).tint(Color(red:0.32,green:0.89,blue:0.77))
        }
    }
}
struct Root: View {
    @EnvironmentObject var c: Camera
    @Environment(\.scenePhase) var phase
    @EnvironmentObject var sound: Sound
    @EnvironmentObject var feed: ExternalFeed
    @State var tab = 0
    var body: some View {
        VStack(spacing:0) {
            HStack {
                Circle().fill(c.session == nil ? Color.gray : .mint).frame(width:8)
                Text(c.progress.isEmpty ? c.message : c.progress).font(.caption).lineLimit(2)
                Spacer()
                if feed.saving { Button("MOV ■") { feed.record(false) }.tint(.orange) }
                if sound.active { Button("WAV ■") { sound.stop() }.tint(.orange) }
                if c.busy { ProgressView(); Button("取消") { c.cancel() } }
                if c.recording { Button("● 停录") { c.movie() }.foregroundStyle(.red) }
            }.padding(12)
            TabView(selection:$tab) {
                Connect().tabItem { Label("连接",systemImage:"cable.connector") }.tag(0)
                Shoot().tabItem { Label("取景",systemImage:"viewfinder") }.tag(1)
                Parameters().tabItem { Label("参数",systemImage:"slider.horizontal.3") }.tag(2)
                Plan().tabItem { Label("计划",systemImage:"timer") }.tag(3)
                Library().tabItem { Label("图库",systemImage:"photo.stack") }.tag(4)
            }
        }
        .onAppear {
            #if targetEnvironment(simulator)
            tab = UserDefaults.standard.integer(forKey:"previewTab")
            #endif
        }
        .onChange(of:c.session != nil) { _,ok in tab = ok ? 1 : 0; UIApplication.shared.isIdleTimerDisabled = ok }
        .onChange(of:feed.active) { _,ok in
            if ok { tab = 1 }
            UIApplication.shared.isIdleTimerDisabled = ok || c.session != nil
        }
        .onChange(of:c.recording) { _,rec in
            if feed.active && feed.paired { feed.record(rec) }
            if sound.follows && rec != sound.active {
                if rec { Task { await sound.start(c) } } else { sound.stop() }
            }
        }
        .onChange(of:phase) { _,p in c.foreground = p != .background
            if p == .background {
                c.cancel()
                if sound.active { sound.stop() }
                if feed.active { feed.stop() }
            } }
        .alert("核对机身配对码",isPresented:Binding(get:{ c.pin != nil },set:{ _ in })) {
            Button("一致") { c.confirm(true) }; Button("取消",role:.cancel) { c.confirm(false) }
        } message: { Text(c.pin ?? "") }
    }
}
struct Connect: View {
    @EnvironmentObject var c: Camera
    var body: some View {
        NavigationStack {
            Form {
                if let s = c.session {
                    Section(s.identity.model) {
                        Text(s.identity.deviceVersion+" · "+s.transportKind.savedRecordLabel)
                        Toggle("空闲断线时自动重连",isOn:$c.reconnect)
                        Text("仅尝试恢复同一台机身。拍摄、录像或传输中断时请手动确认。").font(.caption)
                        Text("已报告 "+String(c.keys.count)+" 项属性").font(.caption)
                        ShareLink(item:c.report) { Label("导出兼容性报告",systemImage:"doc.text.magnifyingglass") }
                        Button("取得远程控制权") { c.run { try await s.holdRemoteMode() } }
                        Button("交还机身控制权") { c.run { try await s.changeCameraMode(remote:false) } }
                        Button("断开连接",role:.destructive) { c.disconnect() }.disabled(c.recording)
                    }
                } else {
                    Section("无线 · PTP/IP") {
                        Text("退出其他遥控软件。在机身网络菜单打开「连接到计算机 → 网络设定 → 创建配置文件 → 直接连接到计算机」。在系统 Wi-Fi 中加入机身热点，回到这里核对配对码。已有配置请关闭首次配对。")
                        Scan()
                        TextField("相机 IP",text:$c.host).keyboardType(.numbersAndPunctuation).textInputAutocapitalization(.never).autocorrectionDisabled()
                        Toggle("首次配对",isOn:$c.pairing)
                        Button("连接 Wi-Fi 相机") { c.connect(false) }
                    }.disabled(c.busy)
                    Section("有线 · USB") {
                        Text("相机选择 MTP/PTP，解锁设备，使用支持数据的线缆直连。")
                        Button("查找并连接 USB 相机") { c.connect(true) }
                    }.disabled(c.busy)
                }
                SourcesPanel()
                Section("本次操作记录") {
                    ShareLink(item:c.history.joined(separator:"\n")) { Label("导出记录",systemImage:"square.and.arrow.up") }
                    ForEach(Array(c.history.enumerated()),id:\.offset) { e in Text(e.element).font(.caption.monospaced()) }
                }
                Section("开源许可") {
                    ForEach(["OpenCine-LICENSE","OpenCine-NOTICE","THIRD-PARTY-NOTICES"],id:\.self) { file in
                        if let url = Bundle.main.url(forResource:file,withExtension:"txt") {
                            NavigationLink(file) { ScrollView { Text((try? String(contentsOf:url,encoding:.utf8)) ?? "").font(.caption).padding() } }
                        }
                    }
                }
            }.navigationTitle("Z6Remote")
        }
    }
}
struct Plan: View {
    @EnvironmentObject var c: Camera
    @State var count = 10
    @State var delay = 3
    @State var gap = 5
    @State var lock = false
    @State var shift = 0
    @State var bracket = 3
    var body: some View {
        Form {
            if let s = c.session, s.operationPolicy.supportsOpenCapture {
                Section("在机身运行") {
                    Text("请先在机身设定张数、间隔、步长等。断开连接后，机身计划可能继续。").font(.caption)
                    if c.nativeRun.isEmpty {
                        Button("启动机身间隔拍摄") { c.native(.intervalTimer) }
                        Button("启动机身焦距变化拍摄") { c.native(.focusShift) }
                    } else { Button("停止"+c.nativeRun,role:.destructive) { c.native(nil) } }
                }.disabled(c.busy || !c.sequence.isEmpty || c.recording)
            }
            Section("定时与间隔 · 保持应用在前台") {
                Stepper("拍摄 \(count) 张",value:$count,in:1...9999)
                Stepper("倒计时 \(delay) 秒",value:$delay,in:0...600)
                Stepper("每次请求后等待 \(gap) 秒",value:$gap,in:1...3600)
                Toggle("保持当前焦点",isOn:$lock)
                Stepper("每张移动 \(shift) 脉冲",value:$shift,in:-1000...1000,step:5)
                Text("0 不移动，负数向近处。焦点堆栈请先在机身切到手动对焦。").font(.caption)
            }.disabled(!c.sequence.isEmpty)
            if c.sequence.isEmpty {
                Button("开始拍摄") { c.shoot(count,delay:delay,interval:gap,locked:lock,shift:shift) }.disabled(c.session == nil || c.busy || c.recording || !c.nativeRun.isEmpty)
            } else { Button("停止 · "+c.sequence,role:.destructive) { c.batch?.cancel() } }
            Section("三张包围曝光") {
                Stepper("上下各 \(bracket) 个机身档位",value:$bracket,in:1...9)
                Text("使用当前倒计时和等待时间，拍摄后尝试恢复补偿。建议 A 模式。若断线请手动确认补偿。").font(.caption)
                Button("开始包围拍摄") { c.shoot(3,delay:delay,interval:gap,locked:lock,bracket:bracket) }
            }.disabled(c.session == nil || c.busy || c.recording || !c.sequence.isEmpty || !c.nativeRun.isEmpty)
            Toggle("自动接收新照片原件",isOn:$c.autoCopy).disabled(c.session == nil || c.busy)
                .onChange(of:c.autoCopy) { _,on in c.known = nil; if on, let s = c.session { c.sync(s) } }
            Text("等待自动接收就绪提示后再拍摄。传输期间取景可能暂停。").font(.caption)
        }
    }
}
