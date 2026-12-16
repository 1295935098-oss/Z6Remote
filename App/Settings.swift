import SwiftUI
import OpenCineNikon

let preferred: [UInt32] = [0x5001,0x5007,0x500f,0xd100,0x500d,0x5010,0x5005,0x500a,0xd1a8,0xd1a9,0xd1aa,0xd23a,0xd1ab,0xd0a0,0xd0af,0x5004,0x5013,0xd054,0xd1fa,0xd1f8,0xd061,0xd05d,0x1d005,0x1d006]
let names: [UInt32:String] = [
0xd200:"照片优化校准",0xd237:"视频优化校准",0xd01e:"照片色温",0xd030:"影像区域",0xd0a3:"视频目标卡",0xd156:"主插槽",0xd1f2:"当前卡槽",0xd056:"曝光步长",0xd16e:"扩展快门",0xd1fc:"时间码计数",0xd1fe:"丢帧",0xd23d:"衰减器",0xd17d:"AF 速度应用",0x1d01c:"照片色调",0x1d001:"H.265 色调",0x1d028:"N-RAW 色调",0xd20d:"电子前帘",0xd0b4:"感光度扩展",0xd0b5:"ISO 控制",0xd0e3:"最短焦距",0xd0e4:"最长焦距",0xd0fc:"用户模式",0xd101:"外接电源",0xd102:"警告状态",0xd1a4:"取景限制",0xd0a4:"录制限制",0xd0be:"剩余曝光时间",0x5001:"电池",0x5003:"照片尺寸",0x5004:"画质",0x5005:"白平衡",0x5007:"光圈",0x5008:"焦距",0x500a:"对焦模式",0x500b:"测光",0x500c:"闪光",0x500d:"曝光时间",0x500e:"曝光模式",0x500f:"ISO",0x5010:"曝光补偿",0x5013:"释放模式",0x5018:"连拍张数",0x501c:"对焦区域",0xd100:"快门",0xd054:"自动 ISO",0xd016:"RAW 压缩",0xd061:"照片对焦",0xd05d:"照片 AF 区域",0xd1a8:"视频快门",0xd1a9:"视频光圈",0xd1aa:"视频 ISO",0xd1ab:"视频补偿",0xd23a:"视频白平衡",0xd21a:"视频色温",0xd0a0:"分辨率 / 帧率",0xd0af:"视频格式",0xd0ad:"视频自动 ISO",0xd1fa:"视频对焦",0xd1f8:"视频 AF 区域",0xd17c:"AF 速度",0xd17e:"跟踪灵敏度",0x1d005:"照片对象侦测",0x1d006:"视频对象侦测",0xd1f9:"视频减震",0xd0a2:"麦克风",0xd0a8:"录音电平",0xd0aa:"降低风噪",0xd1fb:"记录时间码",0xd1a6:"取景模式",0xd1ac:"取景尺寸",0xd1bc:"取景压缩",0xd1f1:"剩余张数"]
func titleFor(_ k: UInt32) -> String {
    names[k] ?? PTPPropertyCode(rawValue:k).map { String(describing:$0) } ?? String(format:"属性 %04X", k)
}
extension Setting {
    func label(_ v: Int64) -> String {
        if width == 0 && v >= 0 && v < Int64(strings.count) { return strings[Int(v)] }
        switch id {
        case 0x5001: return "\(v)%"
        case 0x5007,0xd1a9: return String(format:"ƒ/%.1f",Double(v)/100)
        case 0x5010,0xd1ab: return String(format:"%+.2f EV",Double(v)/1000)
        case 0x5008: return "\(Double(v)/100) mm"
        case 0x500d where v > 0: return v < 10000 ? "1/\(Int((10000/Double(v)).rounded()))s" : "\(Double(v)/10000)s"
        case 0xd100,0xd1a8: if v >> 16 > 0 && v & 65535 > 0 { return "\(v >> 16)/\(v & 65535)s" }
        case 0x5005,0xd23a: return [2:"自动",4:"晴天",5:"荧光灯",6:"白炽灯",7:"闪光灯"][v] ?? "\(v)"
        case 0x500e: return [1:"M",2:"P",3:"A",4:"S"][v] ?? "\(v)"
        default: break
        }
        return "\(v)"
    }
}
struct Parameters: View {
    @EnvironmentObject var c: Camera
    @State var search = ""
    @State var more = false
    @State var chosen: Setting?
    @State var raw = ""
    var ids: [UInt32] {
        var all = preferred
        for k in c.keys where !all.contains(k) && (more || names[k] != nil) { all.append(k) }
        return all.filter { search.isEmpty || titleFor($0).localizedCaseInsensitiveContains(search) || String(format:"%04X",$0).contains(search.uppercased()) }
    }
    var body: some View {
        NavigationStack {
            if let s = c.session {
                List {
                    Presets()
                    Toggle("显示所有机身属性编号",isOn:$more)
                    Button("读取列表中的 \(ids.count) 项") { let list = ids; c.run { await c.read(s,list) } }.disabled(c.busy)
                    ForEach(ids,id:\.self) { k in
                        Button {
                            if let x = c.settings[k], x.writable { chosen = x; raw = String(x.current) }
                            else { c.run { await c.read(s,[k]) } }
                        } label: {
                            HStack {
                                VStack(alignment:.leading) {
                                    Text(titleFor(k)).foregroundStyle(.white)
                                    Text(String(format:"%04X",k)).font(.caption2.monospaced()).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if let x = c.settings[k] {
                                    Text(x.label(x.current))
                                    Image(systemName:x.writable ? "chevron.right" : "lock")
                                } else { Text(c.failed[k] ?? "读取").font(.caption).lineLimit(2) }
                            }
                        }.disabled(c.busy)
                    }
                }.navigationTitle("机身参数").searchable(text:$search,prompt:"名称或十六进制编号")
            } else { ContentUnavailableView("连接后读取机身参数",systemImage:"slider.horizontal.3") }
        }.sheet(item:$chosen) { x in
            NavigationStack {
                List {
                    Text("当前  "+x.label(x.current))
                    if names[x.id] == nil { Text("厂商属性，请确认编号与含义后再修改。").foregroundStyle(.orange) }
                    if x.options.isEmpty, let (a,b,s) = x.range {
                        Text("原始值 \(a)…\(b) · 步长 \(s)")
                        TextField("数值",text:$raw)
                        Button("应用") { if let v = Int64(raw) { c.write(x,v); chosen = nil } }.disabled(Int64(raw) == nil)
                    } else {
                        ForEach(x.options,id:\.self) { v in
                            Button(x.label(v)+(v == x.current ? "  ✓":"")) { c.write(x,v); chosen = nil }
                        }
                    }
                }.navigationTitle(titleFor(x.id)).toolbar { Button("取消") { chosen = nil } }
            }
        }
    }
}


struct Presets: View {
    @EnvironmentObject var c: Camera
    @AppStorage("bank") var bank = 1
    @State var confirm = false
    var key: String { "bank-\(bank)-"+(c.session?.identity.model ?? "") }
    var saved: [UInt32:Int64] {
        guard let d = UserDefaults.standard.data(forKey:key) else { return [:] }
        return (try? JSONDecoder().decode([UInt32:Int64].self,from:d)) ?? [:]
    }
    var body: some View {
        DisclosureGroup("常用参数预设") {
            Picker("预设",selection:$bank) { ForEach(1...3,id:\.self) { i in Text("C\(i)").tag(i) } }.pickerStyle(.segmented)
            Text("仅保存已读取的常用可写项。切换拍摄模式后可用选项可能变化。").font(.caption)
            Button("保存当前参数到 C\(bank)") {
                let values = c.settings.filter { preferred.contains($0.key) && $0.value.writable }.mapValues(\.current)
                guard !values.isEmpty else { c.note("请先读取可写参数"); return }
                UserDefaults.standard.set(try? JSONEncoder().encode(values),forKey:key)
                c.note("已保存 \(values.count) 项")
            }
            Button("应用 C\(bank) · \(saved.count) 项") { confirm = true }.disabled(saved.isEmpty)
            ForEach(saved.keys.sorted(),id:\.self) { k in
                if let v = saved[k] { LabeledContent(titleFor(k),value:c.settings[k]?.label(v) ?? String(v)) }
            }
        }.disabled(c.busy || c.recording || !c.sequence.isEmpty)
        .confirmationDialog("按顺序应用所列设置，遇到机身拒绝时已成功的项目会保留。",isPresented:$confirm,titleVisibility:.visible) {
            Button("确认应用") {
                guard let s = c.session else { return }
                let values = saved
                c.run {
                    var count = 0
                    for k in preferred {
                        try Task.checkCancellation()
                        guard let value = values[k] else { continue }
                        do {
                            let p = try Setting(k,try await s.z6Descriptor(k))
                            if p.current != value { try await s.z6Set(k,bytes:p.encode(value)) }
                            await c.read(s,[k])
                            if c.settings[k]?.current == value { count += 1 }
                        } catch { c.note(titleFor(k)+" · "+error.localizedDescription) }
                    }
                    c.note("预设已确认 \(count)/\(values.count) 项")
                }
            }
        }
    }
}
