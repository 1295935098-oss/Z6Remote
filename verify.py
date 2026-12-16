import plistlib,pathlib,sys,subprocess
root=pathlib.Path("Payload/Runner.app")
info=plistlib.loads((root/"Info.plist").read_bytes())
assert info["CFBundleDisplayName"]=="OpenZCine 中文"
assert info["CFBundleIdentifier"]=="org.z6remote.openzcine.zh"
assert sorted(info["UIDeviceFamily"]) == [1,2]
assert not (root/"Watch").exists()
print("Target:",info["MinimumOSVersion"],"Version:",info["CFBundleShortVersionString"])
catalogs=[p for p in root.rglob("Localizable.strings") if p.parent.name=="zh-Hans.lproj"]
assert len(catalogs)>=5,catalogs
known={}
for p in catalogs:
    table=plistlib.loads(subprocess.check_output(['plutil','-convert','xml1','-o','-',str(p)]))
    print(p,len(table))
    known.update(table)
for key,val in {"Camera settings":"相机设置","Aperture":"光圈","Pair":"配对","Take photo":"拍照","Multiview":"多画面","White balance":"白平衡","Focus pull needs a connected camera.":"拉焦前请先连接相机。"}.items():
    assert known.get(key)==val, (key,known.get(key))
print("Verified Simplified Chinese resources.")

