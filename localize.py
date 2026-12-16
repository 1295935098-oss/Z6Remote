# Unofficial localization. Modifies upstream catalogs, permission text and project packaging.
import json,plistlib,pathlib,sys,re
P=pathlib.Path
app=P('OpenZCine/ios')
paths=[app/'Runner/Localizable.xcstrings']+sorted(P('OpenCine/Sources').glob('*/Resources/Localizable.xcstrings'))
keys=json.loads(P('keys.json').read_text())
translations=P('zh.txt').read_text().splitlines()
assert len(translations)==len(keys)==1782
table=dict(zip(keys,translations))
for p in paths:
    catalog=json.loads(p.read_text())
    for k,item in catalog['strings'].items():
        assert k in keys,k
        if k not in table: continue
        v=table[k] if table[k]!='=' else k
        if not k: continue
        v=v.replace('\\n','\n')
        spec=r'%(?:\d+\$)?[+-]?(?:\d+)?(?:\.\d+)?(?:ll|l|z)?[diuoxXfFeEgGs@%]'
        assert re.findall(spec,k)==re.findall(spec,v),(k,v)
        for lang in ['zh-Hans','en']:
            item.setdefault('localizations',{})[lang]={'stringUnit':{'state':'translated','value':v}}
    p.write_text(json.dumps(catalog,ensure_ascii=False,indent=2))
    print(p,len(catalog['strings']))
print("Translations:",len(table),"/",len(keys))
p=app/'Runner/Info.plist'
info=plistlib.loads(p.read_bytes())
info.update(CFBundleDisplayName="OpenZCine 中文",NSMotionUsageDescription="记录设备运动数据，用于 Gyroflow 防抖。",NSMicrophoneUsageDescription="为你启动的直播采集声音。",NSCameraUsageDescription="扫描尼康相机上的无线网络信息，或在 iPad 上预览外接采集设备。",NSLocalNetworkUsageDescription="连接局域网中的尼康相机，接收画面并遥控拍摄。",NSLocationWhenInUseUsageDescription="识别当前无线网络，以便连接相机并在上传后恢复连接。",NSPhotoLibraryAddUsageDescription="将你导出的媒体保存到系统照片图库。")
info.pop('CFBundleURLTypes',None)
info['SentryDSN']=''
p.write_bytes(plistlib.dumps(info))
p=app/'Runner.xcodeproj/project.pbxproj'
s=p.read_text()
s=s.replace('PRODUCT_BUNDLE_IDENTIFIER = com.opencapture.openzcine;', 'PRODUCT_BUNDLE_IDENTIFIER = org.z6remote.openzcine.zh;')
s=re.sub(r'^\s*WTCH0+?(?:80 /\* Embed Watch Content \*/|92 /\* PBXTargetDependency \*/),\s*$', '', s, flags=re.M)
p.write_text(s)


# Additional display copy that does not go through String Catalogs.
hints=json.loads(P("hints.json").read_text())
for name,items in json.loads(P("short.json").read_text()).items():
    hints.setdefault(name,{}).update(items)
hints.update(json.loads(P("panels.json").read_text()))
hints["PairingWizard.swift"].update({"Find your camera":"查找相机","Join camera Wi-Fi":"加入相机 Wi-Fi"})
hints["NativeAppRoot.swift"]["Not connected"]="未连接"
hints["MonitorPanels.swift"]={
    "When a saved USB-C camera is plugged in and it is the only one, the app connects to it while it is waiting on the cameras page. Off, a plugged-in camera is listed and you tap to connect.":"在“我的相机”页，如果只插入一台已经配对的 USB-C 相机，应用会自动连接。关闭后，请在列表中轻点相机进行连接。",
    "Chosen device (not connected)":"已选设备（未连接）"
}
hints["MonitorReferenceCopy.swift"].pop("REF",None)
hints['NativeAppRoot.swift'].pop(') nearby. Pair a new camera to add another.')
hints['NativeAppRoot.swift'].pop('). Tap one to connect.')
targets=[*app.joinpath("Runner").rglob("*.swift"),*P("OpenCine/Sources").rglob("*.swift")]
for name,items in hints.items():
    paths=[p for p in targets if p.name==name]
    assert len(paths)==1,name
    path=paths[0]
    source=path.read_text()
    for key,value in items.items():
        assert '"'+key+'"' in source, (path,key)
        assert re.findall(r'\\\([^()]*\)',key)==re.findall(r'\\\([^()]*\)',value),key
        source=source.replace('"'+key+'"','"'+value+'"')
    path.write_text('// Modified by Z6Remote: Simplified Chinese display text.\n'+source)
    print(name,len(items))

# Keep raw values used by storage and command routing unchanged.
def change(p, before, after):
    s=p.read_text()
    assert before in s,(p,before)
    s=s.replace(before,after)
    if not s.startswith('// Modified by Z6Remote:'):
        s='// Modified by Z6Remote: Simplified Chinese display text.\n'+s
    p.write_text(s)
base=P("OpenCine/Sources")
tool=base/"MonitorPresentation/MonitorAssistTool.swift"
for en,zh in {"Peaking":"峰值对焦","False Color":"伪色","Zebra":"斑马纹","Waveform":"波形图","RGB Parade":"RGB 分量示波图","Histogram":"直方图","Vectorscope":"矢量示波器","Traffic Lights":"警示灯","ND Suggestion":"ND 建议","EV Meter":"曝光表","Audio Levels":"音频电平","Guides":"构图辅助","Grid":"网格","Crosshair":"中心十字线","Level":"水平仪","Anamorphic Desqueeze":"变形宽银幕校正","Mirror":"镜像","Parade":"分量示波图"}.items():
    change(tool,': "'+en+'"',': "'+zh+'"')
labels='["PEAK":"峰值","FALSE":"伪色","ZEBRA":"斑马纹","WAVE":"波形","PARADE":"分量","HISTO":"直方图","VECTOR":"矢量","LIGHTS":"警示","AUDIO":"音频","GUIDES":"构图","GRID":"网格","CROSS":"十字","LEVEL":"水平","DE-SQ":"还原","MIRROR":"镜像","PROMPT":"提词","REF":"参考"]'
change(next(base.rglob("MonitorAssistChip.swift")),'Text(id).font','Text('+labels+'[id] ?? id).font')
settings=next(base.rglob("MonitorSettingsPage.swift"))
tabnames='["Link":"连接","Sharing":"共享","View Assist":"监看辅助","Controls":"控制","Display":"显示","Storage":"存储","System":"系统"]'
change(settings,'tab.rawValue, subtitle:', tabnames+'[tab.rawValue] ?? tab.rawValue, subtitle:')
change(settings,'Text(selection.rawValue)', 'Text('+tabnames+'[selection.rawValue] ?? selection.rawValue)')

# Translate the segment caption, leaving Nikon settings, preference IDs, and
# the original binding values untouched. Device names must remain verbatim.
props=next(base.rglob("MonitorSettingsSourceProperties.swift"))
before='public struct MonitorSettingsSourceGroups: View {'
after=before+"""
    nonisolated private static func displayTitle(_ raw: String, for propertyID: String) -> String {
        switch propertyID {
        case "picture.stream", "picture.quality", "processing.upscaler":
            return ["Fast":"快速","Balanced":"均衡","Quality":"高画质","Off":"关闭"][raw] ?? raw
        default:
            return raw
        }
    }
"""
change(props,before,after)
change(props,'compact: property.compact, title: { $0 },','compact: property.compact, title: { Self.displayTitle($0, for: property.id) },')


# Xcode 26.3 times out type-checking the upstream root's long modifier chain.
# Split only at existing modifier boundaries and preserve the execution order.
root=app/'Runner/LinkExperience.swift'
s=root.read_text()
lines=s.splitlines(keepends=True)
assert lines[17].strip()=='var body: some View {'
assert lines[127].strip()=='}'
chunks=[('zhShell',19,35),('zhOverlays',36,62),('zhLifecycle',63,84),('zhPairing',85,94),('zhWifi',95,111),('body',112,127)]
parts=[]
for i,(name,first,last) in enumerate(chunks):
    title=('private ' if i<5 else '')+'var '+name+': some View {'
    lineset=''.join(lines[first-1:last])
    if not i:
        assert '        AppShell(' in lineset
        lineset=lineset.replace('        AppShell(', '        return AppShell(',1)
    if i:
        lineset='        '+chunks[i-1][0]+'\n'+lineset
    parts.append('    '+title+'\n'+lineset+'    }\n')
s=''.join(lines[:17])+'\n'.join(parts)+''.join(lines[128:])
s=s.replace("Join the same regular Wi-Fi as the sharing device. Leave the camera's own Wi-Fi before watching; it may block traffic between devices.","请与分享设备加入同一常规 Wi-Fi。观看前先离开相机热点，以免热点阻止设备间传输。")
root.write_text('// Modified by Z6Remote: divide long SwiftUI expression and translate viewer instructions.\n'+s)


native=app/'Runner/NativeAppRoot.swift'
change(native,r'Found \(cameras.count) saved camera\(cameras.count == 1 ? "" : "s") nearby. Pair a new camera to add another.',r'附近发现 \(cameras.count) 台已保存的相机。可配对新相机以继续添加。')
change(native,r'Found \(count) camera\(count == 1 ? "" : "s"). Tap one to connect.',r'发现 \(count) 台相机。轻点即可连接。')
