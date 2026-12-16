import AVFoundation
import SwiftUI
import CoreImage

final class ExternalFeed: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureFileOutputRecordingDelegate, @unchecked Sendable {
    private let capture = AVCaptureSession()
    private let writer = AVCaptureMovieFileOutput()
    private let queue = DispatchQueue(label:"z6.video")
    private let frames = DispatchQueue(label:"z6.preview")
    private let context = CIContext(options:[.cacheIntermediates:false])
    private var last = 0.0
    @Published var image: UIImage?
    @Published var active = false
    @Published var saving = false
    @Published var status = ""
    @Published var mic = false
    @Published var hevc = false
    @Published var paired = false
    @Published var hd = true
    func update(_ info: String) { DispatchQueue.main.async { self.status = info } }
    @MainActor func start() async {
        guard await AVCaptureDevice.requestAccess(for:.video) else { status = "请允许相机访问"; return }
        if mic {
            guard await AVCaptureDevice.requestAccess(for:.audio) else { status = "未允许麦克风"; return }
        }
        let sound = mic, high = hd
        queue.async { [self] in
            guard !capture.isRunning else { return }
            guard let input = AVCaptureDevice.DiscoverySession(deviceTypes:[.external],mediaType:.video,position:.unspecified).devices.first else { update("找不到 UVC 设备，请检查 iPad 采集卡"); return }
            do {
                capture.beginConfiguration()
                for item in capture.inputs { capture.removeInput(item) }
                for item in capture.outputs { capture.removeOutput(item) }
                let video = try AVCaptureDeviceInput(device:input)
                guard capture.canAddInput(video) else { throw Problem("无法使用视频输入") }
                capture.addInput(video)
                if sound {
                    guard let audio = AVCaptureDevice.default(for:.audio) else { throw Problem("找不到音频输入") }
                    let audioIn = try AVCaptureDeviceInput(device:audio)
                    guard capture.canAddInput(audioIn) else { throw Problem("无法加入音轨") }
                    capture.addInput(audioIn)
                }
                let preset: AVCaptureSession.Preset = high ? .hd1920x1080 : .hd1280x720
                if capture.canSetSessionPreset(preset) { capture.sessionPreset = preset }
                let data = AVCaptureVideoDataOutput()
                data.alwaysDiscardsLateVideoFrames = true
                data.setSampleBufferDelegate(self,queue:frames)
                guard capture.canAddOutput(data) else { throw Problem("设备不支持视频预览") }
                capture.addOutput(data)
                let canRecord = capture.canAddOutput(writer)
                if canRecord { capture.addOutput(writer) }
                capture.commitConfiguration()
                capture.startRunning()
                let ok = capture.isRunning
                DispatchQueue.main.async {
                    self.active = ok
                    self.status = ok ? input.localizedName+(canRecord ? "" : " · 仅预览") : "无法启动采集卡"
                }
            } catch {
                capture.commitConfiguration()
                update(error.localizedDescription)
            }
        }
    }
    func captureOutput(_ output: AVCaptureOutput,didOutput buffer: CMSampleBuffer,from connection: AVCaptureConnection) {
        let time = ProcessInfo.processInfo.systemUptime
        guard time-last > 1/25.0, let pixels = CMSampleBufferGetImageBuffer(buffer) else { return }
        last = time
        let ci = CIImage(cvPixelBuffer:pixels)
        let scale = min(1,1440/ci.extent.width)
        let scaled = ci.transformed(by:CGAffineTransform(scaleX:scale,y:scale))
        if let cg = context.createCGImage(scaled,from:scaled.extent) {
            DispatchQueue.main.async { if self.active { self.image = UIImage(cgImage:cg) } }
        }
    }
    func stop() {
        queue.async { [self] in
            if writer.isRecording { writer.stopRecording() }
            capture.stopRunning()
            for item in capture.inputs { capture.removeInput(item) }
            DispatchQueue.main.async { self.active = false; self.image = nil; self.paired = false }
        }
    }
    func record(_ on: Bool) {
        let codec: AVVideoCodecType = hevc ? .hevc : .h264
        queue.async { [self] in
            if !on { if writer.isRecording { writer.stopRecording() }; return }
            guard !writer.isRecording, capture.isRunning, let connection = writer.connection(with:.video) else { update("采集卡未就绪或不支持录像"); return }
            if writer.availableVideoCodecTypes.contains(codec) {
                writer.setOutputSettings([AVVideoCodecKey:codec],for:connection)
            } else { update("当前设备不支持所选编码"); return }
            let url = folder.appendingPathComponent("\(Int(Date().timeIntervalSince1970))-VIDEO-UVC.mov")
            writer.startRecording(to:url,recordingDelegate:self)
        }
    }
    func fileOutput(_ output: AVCaptureFileOutput,didStartRecordingTo fileURL: URL,from connections:[AVCaptureConnection]) {
        DispatchQueue.main.async { self.saving = true; self.status = "本机录制中" }
    }
    func fileOutput(_ output: AVCaptureFileOutput,didFinishRecordingTo url: URL,from connections:[AVCaptureConnection],error:Error?) {
        DispatchQueue.main.async {
            self.saving = false
            self.status = error?.localizedDescription ?? "录像已保存至本地图库"
        }
    }
}

@MainActor final class Sound: ObservableObject {
    @Published var active = false
    @Published var db: Float = -80
    @Published var devices = [AVAudioSessionPortDescription]()
    @Published var input = ""
    @Published var follows = false
    var recorder: AVAudioRecorder?
    var task: Task<Void,Never>?
    let audio = AVAudioSession.sharedInstance()
    func configure() throws {
        try audio.setCategory(.playAndRecord,mode:.measurement,options:[.defaultToSpeaker])
        try audio.setActive(true)
        devices = audio.availableInputs ?? []
    }
    func start(_ c: Camera) async {
        guard !active, await AVCaptureDevice.requestAccess(for:.audio) else { c.note("未获得麦克风权限"); return }
        do {
            try configure()
            try audio.setPreferredInput(devices.first { $0.uid == input })
            let url = folder.appendingPathComponent("\(Int(Date().timeIntervalSince1970))-AUDIO-Mic.wav")
            let rec = try AVAudioRecorder(url:url,settings:[AVFormatIDKey:kAudioFormatLinearPCM,AVSampleRateKey:48000,AVNumberOfChannelsKey:1,AVLinearPCMBitDepthKey:16])
            rec.isMeteringEnabled = true
            guard rec.record() else { throw Problem("无法开始录音") }
            recorder = rec; active = true
            task = Task {
                while rec.isRecording && !Task.isCancelled {
                    rec.updateMeters(); db = rec.averagePower(forChannel:0)
                    try? await Task.sleep(for:.milliseconds(150))
                }
                if !Task.isCancelled { stop(); c.note("录音中断") }
            }
        } catch { c.note(error.localizedDescription) }
    }
    func stop() {
        task?.cancel(); recorder?.stop(); active = false; db = -80
        try? audio.setActive(false,options:.notifyOthersOnDeactivation)
    }
}
struct SourcesPanel: View {
    @EnvironmentObject var camera: Camera
    @EnvironmentObject var feed: ExternalFeed
    @EnvironmentObject var sound: Sound
    var body: some View {
        if UIDevice.current.userInterfaceIdiom == .pad {
            Section("iPad · HDMI 采集卡 / UVC") {
                if !feed.active {
                    Toggle("优先 1080p，关闭优先 720p",isOn:$feed.hd)
                    Toggle("采集麦克风声音",isOn:$feed.mic).disabled(sound.active || sound.follows)
                    Button("打开外接视频源") { Task { await feed.start() } }
                } else {
                    Toggle("HEVC 编码，关闭为 H.264",isOn:$feed.hevc).disabled(feed.saving)
                    Toggle("跟随机身录像状态录制 MOV",isOn:$feed.paired)
                    Button(feed.saving ? "结束本机录像":"录制本机 MOV") { feed.record(!feed.saving) }
                    Button("关闭采集卡") { feed.stop() }.disabled(feed.saving)
                }
                Text(feed.status).font(.caption)
            }
        }
        Section("独立录音 · WAV 48 kHz") {
            Button("读取音频输入") { do { try sound.configure() } catch { camera.note(error.localizedDescription) } }
            Picker("输入",selection:$sound.input) {
                Text("系统默认").tag("")
                ForEach(sound.devices,id:\.uid) { d in Text(d.portName).tag(d.uid) }
            }.disabled(sound.active)
            Toggle("跟随机身录像",isOn:$sound.follows)
            if sound.active { ProgressView(value:max(0,min(60,60+sound.db)),total:60); Text("\(Int(sound.db)) dBFS") }
            Button(sound.active ? "停止录音":"开始录音") {
                if sound.active { sound.stop() } else { Task { await sound.start(camera) } }
            }
        }.disabled(feed.mic && feed.active)
    }
}

