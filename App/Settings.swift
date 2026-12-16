import SwiftUI
import OpenCineNikon

let preferred: [UInt32] = [0x5001,0x5007,0x500f,0xd100,0x500d,0x5010,0x5005,0x500a,0xd1a8,0xd1a9,0xd1aa,0xd23a,0xd1ab,0xd0a0,0xd0af,0x5004,0x5013,0xd054,0xd1fa,0xd1f8,0xd061,0xd05d,0x1d005,0x1d006]
let names: [UInt32:String] = [
0x5001:"电池",0x5003:"照片尺寸",0x5004:"画质",0x5005:"白平衡",0x5007:"光圈",0x5008:"焦距",0x500a:"对焦模式",0x500b:"测光",0x500c:"闪光",0x500d:"曝光时间",0x500e:"曝光模式",0x500f:"ISO",0x5010:"曝光补偿",0x5013:"释放模式",0x5018:"连拍张数",0x501c:"对焦区域",0xd100:"快门",0xd054:"自动 ISO",0xd016:"RAW 压缩",0xd061:"照片对焦",0xd05d:"照片 AF 区域",0xd1a8:"视频快门",0xd1a9:"视频光圈",0xd1aa:"视频 ISO",0xd1ab:"视频补偿",0xd23a:"视频白平衡",0xd21a:"视频色温",0xd0a0:"分辨率 / 帧率",0xd0af:"视频格式",0xd0ad:"视频自动 ISO",0xd1fa:"视频对焦",0xd1f8:"视频 AF 区域",0xd17c:"AF 速度",0xd17e:"跟踪灵敏度",0x1d005:"照片对象侦测",0x1d006:"视频对象侦测",0xd1f9:"视频减震",0xd0a2:"麦克风",0xd0a8:"录音电平",0xd0aa:"降低风噪",0xd1fb:"记录时间码",0xd1a6:"取景模式",0xd1ac:"取景尺寸",0xd1bc:"取景压缩",0xd1f1:"剩余张数"]
func titleFor(_ k: UInt32) -> String {
    names[k] ?? PTPPropertyCode(rawValue:k).map { String(describing:$0) } ?? String(format:"属性 %04X", k)
}
extension Setting {
    func label(_ v: Int64) -> String {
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

