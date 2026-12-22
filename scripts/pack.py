"""Pack the executable and data into a device IPA. No code signing or provisioning."""
from pathlib import Path
import plistlib,sys,zipfile,struct,hashlib
exe,res,out=map(Path,sys.argv[1:])
b=exe.read_bytes()
assert struct.unpack_from('<II',b)==(0xfeedfacf,0x100000c)
assert struct.unpack_from('<I',b,12)[0]==2
i=32;platform=None
for _ in range(struct.unpack_from('<I',b,16)[0]):
    c,n=struct.unpack_from('<II',b,i)
    if c==50:platform=struct.unpack_from('<II',b,i+8)
    i+=n
assert platform and platform[0]==2 and platform[1]<=0x100400
info=dict(CFBundleIdentifier='app.neva.voice.manager',CFBundleDisplayName='НЕВА',CFBundleName='NEVA',CFBundleExecutable='NEVA',
 CFBundlePackageType='APPL',CFBundleDevelopmentRegion='ru',CFBundleLocalizations=['ru'],CFBundleInfoDictionaryVersion='6.0',
 CFBundleShortVersionString='3.0.0',CFBundleVersion='1',CFBundleSupportedPlatforms=['iPhoneOS'],MinimumOSVersion='16.4',
 LSRequiresIPhoneOS=True,UIDeviceFamily=[1],UIRequiredDeviceCapabilities=['arm64'],UILaunchScreen={},
 CFBundleIcons={'CFBundlePrimaryIcon':{'CFBundleIconFiles':['Icon60'],'UIPrerenderedIcon':True}},
 UISupportedInterfaceOrientations=['UIInterfaceOrientationPortrait'],
 NSMicrophoneUsageDescription='Микрофон нужен для тренажёра и записи ваших реплик.',
 NSLocalNetworkUsageDescription='Доступ нужен для соединения с локальной IP-телефонией.',
 NSAppTransportSecurity={'NSAllowsLocalNetworking':True},ITSAppUsesNonExemptEncryption=False)
prefix='Payload/NEVA.app/'
with zipfile.ZipFile(out,'w',zipfile.ZIP_DEFLATED,compresslevel=5) as z:
    z.writestr(prefix+'Info.plist',plistlib.dumps(info))
    z.write(exe,prefix+'NEVA')
    for f in ['Icon60@2x.png','Icon60@3x.png']:z.write(Path('ios')/f,prefix+f)
    for f in sorted(Path('Notices').rglob('*')):
        if f.is_file():z.write(f,prefix+str(f))
    for f in ['converter.onnx','ref_encoder.onnx','model.onnx','vocab.txt']:z.write(res/f,prefix+f)
    for f in sorted((res/'ru').rglob('*')):
        if f.is_file():z.write(f,prefix+str(f.relative_to(res)))
with zipfile.ZipFile(out) as z:
    assert z.testzip() is None
    assert z.getinfo(prefix+'NEVA').external_attr >> 16 & 0o111
    assert z.getinfo(prefix+'ru/am/final.mdl').file_size>1000000
    assert len(set(z.namelist()))==len(z.namelist())
    print(len(z.namelist()),'files',out.stat().st_size, 'bytes')
with out.open('rb') as f:
    h=hashlib.sha256()
    for chunk in iter(lambda:f.read(1024*1024),b''):h.update(chunk)
    print(h.hexdigest(),out.name)
