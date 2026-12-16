import SwiftUI
import OpenCineNikon
import Photos
import AVKit
import QuickLook

struct CardFile: Identifiable {
    let id: UInt32
    let info: PTPObjectInfo
    var thumb: UIImage?
}
let folder = FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0]
let images = ["jpg","jpeg","heic","heif","nef","nrw","tif","tiff","png","dng","hif"]
extension Camera {
    func scan() {
        files = ((try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)) ?? []).sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
    func list(_ s: NativeCameraSession) async throws -> [UInt32] {
        let ids = await s.readAllStorageInfo()
        guard !ids.isEmpty else { throw Problem("没有可读取的存储卡") }
        var all = [UInt32]()
        for slot in ids { all += try await s.getObjectHandles(storageID:slot.id) }
        try Task.checkCancellation()
        return all
    }
    func browse(_ limit: Int) {
        guard let s = session else { return }
        run { [self] in
            let ids = try await list(s)
            cards = []
            for id in ids.reversed().prefix(limit) {
                try Task.checkCancellation()
                guard let info = try? await s.getObjectInfo(handle:id), info.objectFormat != 0x3001 else { continue }
                let data = try? await s.getThumb(handle:id)
                cards.append(CardFile(id:id,info:info,thumb:data.flatMap { UIImage(data:$0) }))
            }
            note("已读取 \(cards.count) 个文件")
        }
    }
    func sync(_ s: NativeCameraSession) {
        run { [self] in
            do {
                let ids = Set(try await list(s))
                guard let old = known else { known = ids; note("将自动接收之后拍摄的照片"); return }
                for id in ids.subtracting(old).sorted() {
                    guard autoCopy else { return }
                    let info = try await s.getObjectInfo(handle:id)
                    if images.contains((info.filename as NSString).pathExtension.lowercased()) {
                        try await save(s,CardFile(id:id,info:info))
                    }
                    known?.insert(id)
                }
                known = ids
            } catch { autoCopy = false; known = nil; throw error }
        }
    }
    func save(_ s: NativeCameraSession,_ file: CardFile) async throws {
        let name = (file.info.filename as NSString).lastPathComponent
        let ext = (name as NSString).pathExtension.lowercased()
        guard (images+["mov","mp4","nev","avi","wav"]).contains(ext) else { throw Problem("未识别的媒体类型") }
        let info = try await s.getObjectInfo(handle:file.id)
        guard info.filename == file.info.filename, info.captureDate == file.info.captureDate else { throw Problem("文件已变化，请刷新") }
        let total = try await s.resolvedObjectSize(handle:file.id,reportedSize:UInt64(info.compressedSize))
        guard total > 0 else { throw Problem("机身尚未完成写入") }
        let dest = folder.appendingPathComponent("\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(5))-"+name)
        let tmp = folder.appendingPathComponent("."+UUID().uuidString)
        let fm = FileManager.default
        guard fm.createFile(atPath:tmp.path,contents:nil) else { throw Problem("无法新建文件") }
        defer { try? fm.removeItem(at:tmp) }
        let handle = try FileHandle(forWritingTo:tmp)
        defer { try? handle.close() }
        var offset: UInt64 = 0
        while offset < total {
            try Task.checkCancellation()
            let req = try PTPPartialObjectRequest(objectHandle:file.id,offset:offset,maximumBytes:1024*1024,totalBytes:total,supportsExtendedReads:true)
            let bytes = try await s.getPartialObject(req)
            try Task.checkCancellation()
            let next = try LinkPolicy.advance(bytes.count,offset:offset,total:total)
            try handle.write(contentsOf:bytes)
            offset = next
            progress = name+"  \(Int(Double(offset)/Double(total)*100))%"
        }
        try handle.close()
        try Task.checkCancellation()
        let actual = try fm.attributesOfItem(atPath:tmp.path)[.size] as? NSNumber
        guard actual?.uint64Value == total else { throw Problem("落盘长度不一致") }
        try fm.moveItem(at:tmp,to:dest)
        scan(); lastShot = dest
        note("已保存 "+name)
    }
    func export(_ url: URL) {
        run { [self] in
            let status = await PHPhotoLibrary.requestAuthorization(for:.addOnly)
            guard status == .authorized || status == .limited else { throw Problem("请允许添加照片") }
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with:images.contains(url.pathExtension.lowercased()) ? .photo : .video,fileURL:url,options:nil)
            }
            note("已写入系统相册")
        }
    }
}

struct Library: View {
    @EnvironmentObject var c: Camera
    @State var limit = 40
    @State var selection = Set<UInt32>()
    @State var preview: URL?
    @State var editing = false
    @State var clip = folder
    @State var local = false
    @State var favorites = false
    @AppStorage("stars") var stars = ""
    var body: some View {
        VStack {
            Picker("位置",selection:$local) { Text("机身").tag(false); Text("本地 · \(c.files.count)").tag(true) }.pickerStyle(.segmented).padding(.horizontal)
            if local {
                Toggle("仅收藏",isOn:$favorites).padding(.horizontal)
                List(c.files.filter { !favorites || stars.contains("|"+$0.lastPathComponent+"|") },id:\.self) { url in
                    let key = "|"+url.lastPathComponent+"|"
                    HStack {
                        Button {
                            preview = url
                        } label: {
                            VStack(alignment:.leading) {
                                Text(String(url.lastPathComponent.dropFirst(17)))
                                Text(String(url.lastPathComponent.prefix(16))).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button { stars = stars.contains(key) ? stars.replacingOccurrences(of:key,with:"") : stars+key } label: { Image(systemName:stars.contains(key) ? "star.fill":"star") }
                        ShareLink(item:url)
                        if url.pathExtension.lowercased() != "wav" {
                            Button { c.export(url) } label: { Image(systemName:"photo.badge.plus") }
                        }
                        if ["mov","mp4"].contains(url.pathExtension.lowercased()) {
                            Button { clip = url; editing = true } label: { Image(systemName:"waveform.badge.plus") }
                        }
                    }.buttonStyle(.borderless)
                }.quickLookPreview($preview).sheet(isPresented:$editing) { ClipExport(video:clip) }
            } else if let s = c.session {
                HStack {
                    Button("刷新") { selection = []; c.browse(limit) }
                    Button("更多") { limit += 60; c.browse(limit) }
                    Button("下载 \(selection.count)") {
                        let items = c.cards.filter { selection.contains($0.id) }
                        c.run { for item in items { try await c.save(s,item) }; selection = [] }
                    }.disabled(selection.isEmpty)
                }.buttonStyle(.bordered).disabled(c.busy || c.recording)
                List(c.cards) { item in
                    HStack {
                        if let thumb = item.thumb { Image(uiImage:thumb).resizable().scaledToFit().frame(width:94,height:70) }
                        VStack(alignment:.leading) {
                            Text(item.info.filename)
                            Text(item.info.captureDate).font(.caption2)
                            Text("\(item.info.imagePixWidth) × \(item.info.imagePixHeight)").font(.caption)
                        }
                        Spacer()
                        Button { if !selection.insert(item.id).inserted { selection.remove(item.id) } } label: { Image(systemName:selection.contains(item.id) ? "checkmark.circle.fill":"circle") }
                    }
                }
            } else { ContentUnavailableView("请连接相机",systemImage:"sdcard") }
        }.onAppear { c.scan() }
    }
}

