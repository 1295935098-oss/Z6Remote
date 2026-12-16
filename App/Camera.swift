import SwiftUI
import OpenCineNikon
import ImageCaptureCore

@MainActor final class Camera: ObservableObject {
    @Published var reconnect = true
    @Published var recovering = false
    @Published var foreground = true
    private var recovery: Task<Void,Never>?
    private var gate = ReleaseGate()
    private var generation = UUID()
    private var pinTimeout: Task<Void,Never>?
    @Published var host = UserDefaults.standard.string(forKey:"host") ?? "192.168.1.1"
    @Published var pairing = !UserDefaults.standard.bool(forKey:"paired")
    @Published var pin: String?
    private var confirmation: CheckedContinuation<Bool,Never>?
    @Published var session: NativeCameraSession?
    @Published var busy = false
    @Published var message = "请连接相机"
    @Published var history = [String]()
    @Published var frame: UIImage?
    @Published var live = false
    @Published var recording = false
    @Published var meters = ""
    @Published var settings = [UInt32:Setting]()
    @Published var keys = [UInt32]()
    @Published var failed = [UInt32:String]()
    @Published var nativeRun = ""
    @Published var bulb = false
    @Published var boxes = [CGRect]()
    @Published var sequence = ""
    @Published var autoCopy = false
    @Published var cards = [CardFile]()
    @Published var progress = ""
    @Published var files = [URL]()
    @Published var lastShot: URL?
    var known: Set<UInt32>?
    var sensor: (Int,Int)?
    var pump: Task<Void,Never>?
    var job: Task<Void,Never>?
    var batch: Task<Void,Never>?
    var event: Task<Void,Never>?
    var usb = USBCameraDeviceBrowser.shared
    func note(_ s: String) {
        message = s
        history.insert(Date().formatted(date:.omitted,time:.standard)+"  "+s,at:0)
        history = Array(history.prefix(80))
    }
    func confirm(_ ok: Bool) {
        pinTimeout?.cancel()
        pin = nil
        confirmation?.resume(returning:ok)
        confirmation = nil
    }
    func ask(_ code: String?) async -> Bool {
        guard !Task.isCancelled, foreground else { return false }
        return await withCheckedContinuation { c in
            pinTimeout = Task { [weak self] in
                try? await Task.sleep(for:.seconds(45))
                if !Task.isCancelled { self?.confirm(false) }
            }
            confirmation = c
            pin = code ?? "请查看机身配对提示"
        }
    }
    func run(_ body: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        let token = generation
        job = Task {
            defer { if token == generation { busy = false; progress = "" } }
            do { try Task.checkCancellation(); try await body() }
            catch is CancellationError { note("操作已取消") }
            catch { note(explain(error)) }
        }
    }
    func connect(_ wired: Bool) {
        guard session == nil, !recovering else { return }
        run { [self] in try await open(wired,expected:nil) }
    }
    private func open(_ wired: Bool, expected: String?) async throws {
            let link: NativeCameraSession
            if wired {
                note("正在寻找 USB 相机，请允许访问")
                usb.start()
                for _ in 0..<100 {
                    if !usb.attachedCameras().isEmpty || usb.isControlAuthorizationDenied { break }
                    try await Task.sleep(for:.milliseconds(200))
                }
                guard let cam = usb.attachedCameras().first, let d = usb.device(forHostKey:cam.ip) else {
                    throw Problem(usb.isControlAuthorizationDenied ? "请在系统设置中允许相机控制" : "未发现相机。检查数据线及 USB 的 MTP/PTP 模式")
                }
                let t = USBCameraTransport(device:d)
                do {
                    try await t.open()
                    link = try await NativeCameraSession.establish(transport:t,host:cam.ip,cameraName:cam.name,requestPairing:false)
                } catch { t.close(); throw error }
            } else {
                note("正在连接 "+host)
                let defaults = UserDefaults.standard
                var uuid = UUID().uuid
                let guid = defaults.data(forKey:"guid") ?? withUnsafeBytes(of:&uuid) { Data($0) }
                defaults.set(guid,forKey:"guid")
                link = try await NativeCameraSession.establish(host:host,guid:guid,friendlyName:"Z6Remote",requestPairing:pairing,onPairingChallenge:{ [weak self] c in
                    await self?.ask(c.pin) ?? false
                })
                defaults.set(host,forKey:"host")
                defaults.set(true,forKey:"paired")
                pairing = false
            }
            guard !Task.isCancelled else { link.close(); return }
            if let expected, !LinkPolicy.matches(expected:expected,actual:link.identity.serialNumber) {
                link.close()
                throw Problem("机身与上次不一致，已拒绝恢复")
            }
            session = link
            keys = Array(Set(link.propertiesSupported.map { UInt32($0) }).union(link.vendorPropertiesSupported)).sorted()
            note(link.identity.model+"  "+link.identity.deviceVersion+" · 已连接")
            event = Task {
                do {
                    while !Task.isCancelled {
                        do {
                            let e = try await link.nextEvent()
                            if session === link { receive(e) }
                        } catch NativeCameraSessionError.timeout(_) { continue }
                    }
                }
                catch { if session === link && !Task.isCancelled { note("事件通道中断，请检查连接") } }
            }
            startPump(link)
            await read(link,Array(preferred.prefix(14)))
    }
    func cancel() {
        confirm(false); job?.cancel(); batch?.cancel()
        recovery?.cancel()
    }
    func lost(_ s: NativeCameraSession) {
        guard session === s else { return }
        let serial = s.identity.serialNumber
        let wired = s.transportKind == .usb
        let allowed = LinkPolicy.recoverable(enabled:reconnect,serial:serial,recording:recording,sequence:!sequence.isEmpty || !nativeRun.isEmpty || busy,background:!foreground)
        disconnect(broken:true)
        guard allowed else { note("连接中断，请在机身确认状态并手动重连"); return }
        recovering = true; busy = true
        let token = generation
        recovery = Task {
            defer { if token == generation { busy = false; recovering = false } }
            for delay in LinkPolicy.delays {
                note("连接中断，"+String(delay)+" 秒后尝试重连")
                do {
                    try await Task.sleep(for:.seconds(delay))
                    guard foreground, token == generation, reconnect else { return }
                    try await open(wired,expected:serial)
                    guard !Task.isCancelled, session != nil else { return }
                    note("已重连，请手动开启取景。之前的操作未重发")
                    return
                } catch {
                    if Task.isCancelled { note("已取消重连"); return }
                    note(explain(error))
                }
            }
            note("未能恢复连接，请检查相机")
        }
    }
    func disconnect(broken: Bool = false) {
        guard let s = session else { return }
        generation = UUID()
        busy = false; recovering = false; progress = ""
        nativeRun = ""
        dirty = []
        cancel()
        pump?.cancel(); event?.cancel()
        session = nil
        frame = nil; live = false; recording = false
        sensor = nil; settings = [:]; keys = []; failed = [:]; cards = []; known = nil
        meters = ""; autoCopy = false
        if broken { s.close(); return }
        Task { if s.holdsRemoteMode { try? await s.changeCameraMode(remote:false) }; await s.shutdown() }
        note("连接已结束，请在机身确认录制状态")
    }
    private var dirty = Set<UInt32>()
    func receive(_ e: PTPEvent) {
        if let finish = e.openCaptureCompletion {
            nativeRun = ""
            switch finish.endFactor {
            case .finished: note("机身计划完成")
            case .cardFull: note("机身计划停止 · 存储卡已满")
            case .bufferFull: note("机身计划停止 · 缓存已满")
            default: note("机身计划已结束，请检查相机")
            }
        }
        switch e.eventCode {
        case .movieRecordStarted: recording = true
        case .movieRecordComplete: recording = false
        case .movieRecordInterrupted: recording = false; note("机身中断了视频录制")
        case .devicePropChanged:
            if let k = e.parameters.first, settings[k] != nil { dirty.insert(k) }
        default: break
        }
    }
    func startPump(_ s: NativeCameraSession) {
        pump = Task {
            var errors = 0
            var check = Date(), copy = Date()
            while !Task.isCancelled && session === s {
                do {
                    if !busy && live {
                        let f = try await s.liveViewFrame(deadline:.seconds(4))
                        guard session === s, live else { continue }
                        frame = UIImage(data:f.jpeg)
                        sensor = nil; boxes = []
                        if let af = f.focus, af.coordinateWidth > 0, af.coordinateHeight > 0 {
                            sensor = (af.coordinateWidth,af.coordinateHeight)
                            let w = CGFloat(af.coordinateWidth), h = CGFloat(af.coordinateHeight)
                            boxes = af.boxes.prefix(12).map { b in
                                CGRect(x:CGFloat(b.centerX-b.width/2)/w,y:CGFloat(b.centerY-b.height/2)/h,width:CGFloat(b.width)/w,height:CGFloat(b.height)/h)
                            }
                        }
                        if let rec = f.isRecording { recording = rec }
                        meters = [f.level.map { String(format:"倾角 %.1f°",$0.roll) }, f.sound.map { "L \($0.currentLeft)  R \($0.currentRight)" }, f.remainingRecordTime.map { "剩余 \($0.components.seconds)s" }].compactMap { $0 }.joined(separator:"   ")
                        errors = 0
                    }
                    if !busy && Date() >= check {
                        check = Date().addingTimeInterval(1.5)
                        let events = await s.pollDeviceEvents()
                        guard session === s else { return }
                        for e in events { receive(e) }
                        if !dirty.isEmpty && !busy {
                            let list = Array(dirty.prefix(4)); dirty.subtract(list)
                            await read(s,list)
                        }
                        if autoCopy && !busy && !recording && session === s && Date() >= copy && !bulb {
                            copy = Date().addingTimeInterval(3)
                            sync(s)
                        }
                        if !live { try await s.sendKeepAlive(); errors = 0 }
                    }
                } catch {
                    errors += 1
                    if errors >= 5 && session === s {
                        live = false; frame = nil
                        note("取景或连接中断 · "+explain(error))
                        if NativeCameraSessionError.isLinkFailure(error) { lost(s); return }
                        errors = 0
                    }
                }
                try? await Task.sleep(for:.milliseconds(live && !busy && errors == 0 ? 25 : 180))
            }
        }
    }
    func toggleLive() {
        guard let s = session else { return }
        run { [self] in
            if live { live = false; await s.stopLiveView(); frame = nil; meters = "" }
            else { try await s.startLiveView(); live = true; note("即时取景") }
        }
    }
    func native(_ mode: NikonOpenCaptureSort?) {
        guard let s = session else { return }
        run { [self] in
            if let mode {
                _ = try await s.startOpenCapture(mode)
                nativeRun = mode == .focusShift ? "机身焦距变化" : "机身间隔"
                note(nativeRun+"已启动")
            } else {
                try await s.stopOpenCapture()
                nativeRun = ""
                note("已请求机身停止")
            }
        }
    }
    func movie() {
        guard let s = session, gate.admit(ProcessInfo.processInfo.systemUptime,busy:busy || !sequence.isEmpty || !nativeRun.isEmpty) else { return }
        run { [self] in
            if recording { try await s.stopRecording(); recording = false; note("已请求停止录像") }
            else { try await s.startRecording(); recording = true; note("已请求开始录像") }
        }
    }
    func focus(_ p: CGPoint? = nil) {
        guard let s = session else { return }
        run { [self] in
            if let p {
                guard let (w,h) = sensor, w > 0, h > 0 else { throw Problem("当前帧没有对焦坐标，请使用 AF") }
                try await s.changeAfArea(x:UInt32(max(0,min(w-1,Int(p.x*CGFloat(w))))),y:UInt32(max(0,min(h-1,Int(p.y*CGFloat(h))))))
            }
            try await s.afDrive()
        }
    }
    func shoot(_ count: Int = 1, delay: Int = 0, interval: Int = 3, locked: Bool = false, shift: Int = 0, bracket: Int = 0) {
        guard let s = session, gate.admit(ProcessInfo.processInfo.systemUptime,busy:busy || recording || !sequence.isEmpty || !nativeRun.isEmpty) else { return }
        sequence = "准备拍摄"
        batch = Task {
            defer { sequence = ""; bulb = false }
            var initial: Setting?
            var values = [Int64]()
            do {
                if bracket > 0 {
                    let x = try Setting(0x5010,try await s.z6Descriptor(0x5010))
                    values = try x.bracket(bracket)
                    initial = x
                }
                for i in 0..<count {
                    for t in (0..<(i == 0 ? delay : interval)).reversed() {
                        sequence = "\(i+1)/\(count) · \(t+1)s"
                        try await Task.sleep(for:.seconds(1))
                    }
                    while busy { try await Task.sleep(for:.milliseconds(150)) }
                    try Task.checkCancellation()
                    guard session === s, !recording else { throw Problem("拍摄中断") }
                    sequence = "曝光 \(i+1)/\(count)"
                    if i > 0 && shift != 0 {
                        let result = await s.mfDrive(towardNear:shift < 0,pulses:UInt32(abs(shift)))
                        guard result == .complete else { throw Problem("对焦移动停止 · "+focusResult(result)) }
                        try await Task.sleep(for:.milliseconds(400))
                    }
                    if let ev = initial {
                        let target = values[i]
                        try await s.z6Set(ev.id,bytes:ev.encode(target))
                        try await Task.sleep(for:.milliseconds(200))
                        let check = try Setting(ev.id,try await s.z6Descriptor(ev.id))
                        guard check.current == target else { throw Problem("包围曝光数值未生效") }
                    }
                    try Task.checkCancellation()
                    try await s.initiateStillCapture(preserveFocus:locked || shift != 0)
                    var done = false
                    while !done {
                        try await Task.sleep(for:.milliseconds(220))
                        switch try await s.pollStillReleaseReadiness() {
                        case .complete: done = true; bulb = false
                        case .inProgress: break
                        case .openShutterInProgress: bulb = true; sequence = "长曝光中"
                        case .failed(let e): throw Problem("机身拒绝拍照 · "+refusal(e))
                        @unknown default: throw Problem("未知快门状态")
                        }
                    }
                    note("拍摄完成 \(i+1)/\(count)")
                }
            } catch is CancellationError { if bulb { Task { try? await s.terminateStillCapture() } }; note("已停止计划，请确认机身快门状态") }
            catch { note(explain(error)) }
            if let ev = initial, session === s {
                let reset = Task { @MainActor in
                    do {
                        try await s.z6Set(ev.id,bytes:ev.encode(ev.current))
                        await self.read(s,[ev.id])
                        guard self.settings[ev.id]?.current == ev.current else { throw Problem("未确认复原") }
                    } catch { self.note("请在机身恢复曝光补偿至 "+ev.label(ev.current)) }
                }
                await reset.value
            }
        }
    }
    func read(_ s: NativeCameraSession, _ ids: [UInt32]) async {
        for k in ids {
            guard session === s, !Task.isCancelled else { return }
            do {
                let x = try await s.z6Descriptor(k)
                guard session === s else { return }
                settings[k] = try Setting(k,x)
                failed[k] = nil
            } catch { failed[k] = explain(error); settings[k] = nil }
        }
    }
    func write(_ item: Setting, _ value: Int64) {
        guard let s = session else { return }
        run { [self] in
            let fresh = try Setting(item.id,try await s.z6Descriptor(item.id))
            guard item.strings == fresh.strings else { throw Problem("候选值已变化，请重新读取") }
            try await s.z6Set(item.id,bytes:fresh.encode(value))
            try await Task.sleep(for:.milliseconds(180))
            await read(s,[item.id])
            note(settings[item.id]?.current == value ? "机身已确认修改" : "读回值不一致，请检查机身")
        }
    }
}


extension Camera {
    var report: String {
        guard let s = session else { return "" }
        let ids = Set(keys).union(settings.keys).union(failed.keys)
        var lines = ["Z6Remote 0.1 · "+s.identity.model+" · "+s.identity.deviceVersion+" · "+s.transportKind.savedRecordLabel, "ID\t项目\t读取状态\t候选数"]
        for k in ids.sorted() {
            let code = String(format:"%04X",k)
            let x = settings[k]
            let status = x.map { $0.writable ? "可写":"只读" } ?? (failed[k] == nil ? "未读取":"读取失败")
            lines.append([code,titleFor(k),status,String(x?.options.count ?? 0)].joined(separator:"\t"))
        }
        return lines.joined(separator:"\n")
    }
}
