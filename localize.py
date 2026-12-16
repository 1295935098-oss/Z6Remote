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
