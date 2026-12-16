import SwiftUI
import AVFoundation

struct ClipExport: View {
    @EnvironmentObject var c: Camera
    @Environment(\.dismiss) var dismiss
    let video: URL
    @State private var sound: URL?
    @State private var offset = 0
    @State private var mp4 = true
    @State private var task: Task<Void,Never>?
    @State private var exporter: AVAssetExportSession?
    @State private var info = ""
    var body: some View {
        NavigationStack {
            Form {
                Section("生成新副本") {
                    Text(video.lastPathComponent)
                    Picker("封装",selection:$mp4) { Text("MP4").tag(true); Text("MOV").tag(false) }
                    Picker("音轨",selection:$sound) {
                        Text("保留原声").tag(nil as URL?)
                        ForEach(c.files.filter { $0.pathExtension.lowercased() == "wav" },id:\.self) { url in
                            Text(url.lastPathComponent).tag(Optional(url))
                        }
                    }
                    if sound != nil {
                        Stepper("音频偏移 \(offset) ms",value:$offset,in:-30000...30000,step:10)
                        Slider(value:Binding(get:{Double(offset)},set:{offset = Int($0)}),in:-30000...30000,step:10)
                        Text("负数剪掉录音开头，正数延迟开始。将替换原音轨。").font(.caption)
                    }
                    Text("使用系统导出器重新编码，原文件保留。HDR、色彩、码率与元数据可能变化。").font(.caption)
                }.disabled(task != nil)
                if task == nil {
                    Button("导出到本地图库") {
                        task = Task {
                            defer { task = nil; exporter = nil }
                            do { try await render(); c.scan(); c.note("已导出视频副本"); dismiss() }
                            catch { info = error.localizedDescription }
                        }
                    }
                } else {
                    ProgressView()
                    Button("取消导出",role:.destructive) { task?.cancel(); exporter?.cancelExport() }
                }
                Text(info)
            }.navigationTitle("视频副本").toolbar { Button("关闭") { dismiss() }.disabled(task != nil) }
        }.interactiveDismissDisabled(task != nil)
    }
    func render() async throws {
        let source = AVURLAsset(url:video)
        let comp = AVMutableComposition()
        let end = try await source.load(.duration)
        guard let vt = try await source.loadTracks(withMediaType:.video).first,
              let v = comp.addMutableTrack(withMediaType:.video,preferredTrackID:kCMPersistentTrackID_Invalid) else { throw Problem("没有可读取的视频轨") }
        let range = try await vt.load(.timeRange)
        try v.insertTimeRange(range,of:vt,at:range.start)
        v.preferredTransform = try await vt.load(.preferredTransform)
        let music = sound.map { AVURLAsset(url:$0) } ?? source
        if let at = try await music.loadTracks(withMediaType:.audio).first,
           let a = comp.addMutableTrack(withMediaType:.audio,preferredTrackID:kCMPersistentTrackID_Invalid) {
            let audioRange = try await at.load(.timeRange)
            let delta = sound == nil ? 0 : offset
            let start = audioRange.start + CMTime(value:Int64(max(0,-delta)),timescale:1000)
            let insert = sound == nil ? audioRange.start : CMTime(value:Int64(max(0,delta)),timescale:1000)
            let duration = CMTimeMinimum(audioRange.end-start,end-insert)
            guard duration > .zero else { throw Problem("两段素材没有重合部分") }
            try a.insertTimeRange(CMTimeRange(start:start,duration:duration),of:at,at:insert)
        } else if sound != nil { throw Problem("无法读取指定录音") }
        try Task.checkCancellation()
        guard let out = AVAssetExportSession(asset:comp,presetName:AVAssetExportPresetHighestQuality) else { throw Problem("当前格式不支持导出") }
        let type: AVFileType = mp4 ? .mp4 : .mov
        guard out.supportedFileTypes.contains(type) else { throw Problem("请切换封装格式") }
        let suffix = mp4 ? ".mp4":".mov"
        let url = folder.appendingPathComponent("\(Int(Date().timeIntervalSince1970))-EXPORT-"+String(UUID().uuidString.prefix(6))+suffix)
        let tmp = folder.appendingPathComponent("."+UUID().uuidString+suffix)
        defer { try? FileManager.default.removeItem(at:tmp) }
        exporter = out
        out.outputURL = tmp; out.outputFileType = type
        await out.export()
        guard out.status == .completed else { throw Problem(out.error?.localizedDescription ?? "未完成导出") }
        try FileManager.default.moveItem(at:tmp,to:url)
    }
}

