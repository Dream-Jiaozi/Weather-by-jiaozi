from pathlib import Path
import hashlib, io, sys, struct, zipfile, plistlib
download, output, expected_build=Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]
with zipfile.ZipFile(download) as outer:
    files=[f for f in outer.infolist() if not f.is_dir() and f.filename.endswith(".ipa")]
    if files:
        assert len(files)==1 and files[0].file_size<20_000_000
        ipa=outer.read(files[0])
    else:
        ipa=download.read_bytes()
with zipfile.ZipFile(io.BytesIO(ipa)) as local:
    assert local.testzip() is None
    parents=[n.rsplit("/",1)[0] for n in local.namelist() if n.startswith("Payload/") and n.count("/")==2 and n.endswith(".app/Info.plist")]
    assert len(parents)==1
    app=parents[0]
    for target,bundle in [(app,"com.dreamjiaozi.qingyu"),(f"{app}/PlugIns/QingyuWidget.appex","com.dreamjiaozi.qingyu.widget")]:
        info=plistlib.loads(local.read(f"{target}/Info.plist"))
        assert info["CFBundleIdentifier"]==bundle
        assert info["CFBundleShortVersionString"]=="1.5.0"
        assert str(info["CFBundleVersion"])==expected_build
        raw=local.read(f"{target}/{info['CFBundleExecutable']}")
        magic,cpu,_,filetype,ncmd,sz,_,_=struct.unpack_from("<8I", raw)
        assert magic==0xfeedfacf and cpu==0x0100000c and filetype==2
        p=32
        platform=[]
        for _ in range(ncmd):
            cmd,size=struct.unpack_from("<2I",raw,p)
            assert size>=8 and p+size<=32+sz<=len(raw)
            if cmd==0x32:
                platform.append(struct.unpack_from("<I",raw,p+8)[0])
            p+=size
        assert 2 in platform
        if target!=app: assert info["NSExtension"]["NSExtensionPointIdentifier"]=="com.apple.widgetkit-extension"
    assert f"{app}/PrivacyInfo.xcprivacy" in local.namelist()
    assert not any("/_CodeSignature/" in path or path.endswith("embedded.mobileprovision") for path in local.namelist())
tmp=output.with_suffix(".ipa.tmp")
tmp.write_bytes(ipa)
tmp.replace(output)
print(hashlib.sha256(ipa).hexdigest(),len(ipa))
