import Foundation
import SwiftUI

final class Finder: NSObject, ObservableObject, NetServiceBrowserDelegate, NetServiceDelegate {
    @Published var devices = [String:String]()
    @Published var hint = ""
    var browser = NetServiceBrowser()
    var services = [NetService]()
    var deadline: Task<Void,Never>?
    func search() {
        stop(); devices = [:]
        browser = NetServiceBrowser()
        browser.delegate = self
        hint = "正在查找局域网内的 PTP 服务…"
        browser.searchForServices(ofType:"_ptp._tcp.",inDomain:"local.")
        deadline = Task { @MainActor in
            try? await Task.sleep(for:.seconds(9))
            guard !Task.isCancelled else { return }
            self.stop()
            self.hint = self.devices.isEmpty ? "未发现广播。请手动输入机身 IP。" : "轻点设备填入地址"
        }
    }
    func stop() {
        deadline?.cancel()
        browser.stop()
        services.forEach { $0.stop() }
        services = []
        hint = ""
    }
    func netServiceBrowser(_ browser: NetServiceBrowser,didFind service: NetService,moreComing: Bool) {
        services.append(service)
        service.delegate = self
        service.resolve(withTimeout:6)
    }
    func netServiceDidResolveAddress(_ sender: NetService) {
        for data in sender.addresses ?? [] {
            guard data.count >= MemoryLayout<sockaddr_in>.size else { continue }
            var a = data.withUnsafeBytes { $0.loadUnaligned(as:sockaddr_in.self) }
            guard Int32(a.sin_family) == AF_INET else { continue }
            var host = [CChar](repeating:0,count:Int(INET_ADDRSTRLEN))
            if inet_ntop(AF_INET,&a.sin_addr,&host,socklen_t(INET_ADDRSTRLEN)) != nil {
                devices[String(cString:host)] = sender.name
            }
        }
    }
}

struct Scan: View {
    @EnvironmentObject var c: Camera
    @StateObject var f = Finder()
    var body: some View {
        Button("查找附近的相机") { f.search() }.onDisappear { f.stop() }
        if !f.hint.isEmpty { Text(f.hint).font(.caption) }
        ForEach(f.devices.keys.sorted(),id:\.self) { ip in
            Button((f.devices[ip] ?? "")+" · "+ip) { c.host = ip; f.stop() }
        }
    }
}

