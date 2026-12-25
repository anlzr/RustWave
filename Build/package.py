import plistlib, zipfile, stat, struct, pathlib, sys, hashlib
P=pathlib.Path
binary=P(sys.argv[1]).read_bytes()
metadata=plistlib.loads(P('Info.plist').read_bytes())
metadata.update(CFBundleName='Wave',CFBundleExecutable='Wave',CFBundleIdentifier='ru.Wave.fieldkit.e92d6b',
    CFBundlePackageType='APPL',CFBundleInfoDictionaryVersion='6.0',CFBundleSupportedPlatforms=['iPhoneOS'],
    LSRequiresIPhoneOS=True,MinimumOSVersion='18.0',UIDeviceFamily=[1],UIRequiredDeviceCapabilities=['arm64'],
    DTPlatformName='iphoneos',DTSDKName='iphoneos27.1',DTPlatformVersion='27.1',
    CFBundleIcons={'CFBundlePrimaryIcon':{'CFBundleIconFiles':['AppIcon60x60']}},
    UISupportedInterfaceOrientations=['UIInterfaceOrientationPortrait','UIInterfaceOrientationLandscapeLeft','UIInterfaceOrientationLandscapeRight'])
files={'Wave':binary,'LICENSE.txt':P('LICENSE').read_bytes(),'COPYRIGHT.txt':P('COPYRIGHT').read_bytes(),'Info.plist':plistlib.dumps(metadata,fmt=plistlib.FMT_BINARY),
    'AppIcon60x60@2x.png':P('Resources/Icon120.png').read_bytes(),
    'WaveLight.png':P('Resources/WaveLight.png').read_bytes(),
    'WaveCover.png':P('Resources/Icon180.png').read_bytes(),'AppIcon60x60@3x.png':P('Resources/Icon180.png').read_bytes()}
magic,cpu,sub,kind,count=struct.unpack_from('<5I',binary)
assert (magic,cpu,sub,kind)==(0xfeedfacf,0x100000c,0,2)
offset=32
commands=[]
for i in range(count):
    cmd,size=struct.unpack_from('<II',binary,offset)
    commands.append(cmd)
    if cmd==0x32:
        assert struct.unpack_from('<III',binary,offset+8)==(2,18<<16,(27<<16)+256)
    if cmd in (12,0x80000018):
        path=binary[offset+24:offset+size].split(b'\0')[0]
        assert path.startswith((b'/System/Library/Frameworks/',b'/usr/lib/')),path
    offset+=size
assert 0x1d not in commands and 0x80000028 in commands and 0x32 in commands
ipa=P('../RustWave-1.9-unsigned.ipa')
base='Payload/Wave.app/'
with zipfile.ZipFile(ipa,'w') as archive:
    for name,data in files.items():
        item=zipfile.ZipInfo(base+name)
        item.create_system=3
        item.external_attr=(stat.S_IFREG | (0o755 if name=='Wave' else 0o644))<<16
        archive.writestr(item,data,compress_type=zipfile.ZIP_DEFLATED)
with zipfile.ZipFile(ipa) as z:
    assert z.testzip() is None
    assert all(z.read(base+name)==data for name,data in files.items())
    assert plistlib.loads(z.read(base+'Info.plist'))==metadata
    assert z.getinfo(base+'Wave').external_attr >> 16 & 0o111
print(ipa,ipa.stat().st_size,hashlib.sha256(ipa.read_bytes()).hexdigest())
