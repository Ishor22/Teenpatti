"""Release checks for the Play bundle: manifest facts, permissions and 16 KB native-library alignment.

Usage: python3 -I check_bundle.py <manifest.xml from bundletool> <app.aab> <expected versionCode>
Exits non-zero on any failure, so CI stops before a bad bundle is published.
"""
import struct
import sys
import xml.etree.ElementTree as ET
import zipfile

A = '{http://schemas.android.com/apk/res/android}'
EXPECTED_PACKAGE = 'com.ishor22.teenpatti'
MIN_TARGET_SDK = 36
# The only permission allowed: AndroidX adds this signature-level permission to every app targeting Android 13+.
ALLOWED_PERMISSIONS = {EXPECTED_PACKAGE + '.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION'}

failures = []


def check(ok, msg):
    print(('OK   ' if ok else 'FAIL ') + msg)
    if not ok:
        failures.append(msg)


def manifest_checks(path, version_code):
    root = ET.parse(path).getroot()
    check(root.get('package') == EXPECTED_PACKAGE, f"package is {root.get('package')}")
    check(root.get(A + 'versionCode') == version_code, f"versionCode is {root.get(A + 'versionCode')} (expected {version_code})")
    print('     versionName', root.get(A + 'versionName'))
    sdk = root.find('uses-sdk')
    target = int(sdk.get(A + 'targetSdkVersion'))
    check(target >= MIN_TARGET_SDK, f'targetSdkVersion {target} >= {MIN_TARGET_SDK}')
    print('     minSdkVersion', sdk.get(A + 'minSdkVersion'))
    perms = sorted(p.get(A + 'name') for p in root.iter('uses-permission'))
    print('     permissions:', perms or 'none')
    unexpected = [p for p in perms if p not in ALLOWED_PERMISSIONS]
    check(not unexpected, f'no unexpected permissions {unexpected}')
    app = root.find('application')
    check(app.get(A + 'debuggable') in (None, 'false'), 'not debuggable')
    for act in app.iter('activity'):
        if act.get(A + 'name', '').endswith('MainActivity'):
            # bundletool prints the enum value: 6 is sensorLandscape.
            check(act.get(A + 'screenOrientation') in ('sensorLandscape', '6'), f"landscape ({act.get(A + 'screenOrientation')})")


def elf_load_alignments(data):
    if data[:4] != b'\x7fELF':
        return None
    is64 = data[4] == 2
    endian = '<' if data[5] == 1 else '>'
    if is64:
        phoff = struct.unpack_from(endian + 'Q', data, 0x20)[0]
        phentsize, phnum = struct.unpack_from(endian + 'HH', data, 0x36)
    else:
        phoff = struct.unpack_from(endian + 'I', data, 0x1C)[0]
        phentsize, phnum = struct.unpack_from(endian + 'HH', data, 0x2A)
    aligns = []
    for i in range(phnum):
        off = phoff + i * phentsize
        p_type = struct.unpack_from(endian + 'I', data, off)[0]
        if p_type != 1:  # PT_LOAD
            continue
        align = struct.unpack_from(endian + 'Q', data, off + 0x30)[0] if is64 else struct.unpack_from(endian + 'I', data, off + 0x1C)[0]
        aligns.append(align)
    return aligns


def native_checks(aab):
    with zipfile.ZipFile(aab) as z:
        libs = [n for n in z.namelist() if n.endswith('.so')]
        abis = sorted({n.split('/')[2] for n in libs if n.startswith('base/lib/')})
        print('     ABIs:', abis)
        check('arm64-v8a' in abis, '64-bit ARM libraries present')
        for name in libs:
            aligns = elf_load_alignments(z.read(name))
            abi = name.split('/')[2] if name.count('/') >= 3 else '?'
            if aligns is None:
                continue
            ok = min(aligns) >= 16384
            if abi in ('arm64-v8a', 'x86_64'):
                check(ok, f'16 KB page alignment {name} (LOAD align {sorted(set(aligns))})')
            else:
                print(f"     info {name}: LOAD align {sorted(set(aligns))} (32-bit, not required)")


if __name__ == '__main__':
    manifest_checks(sys.argv[1], sys.argv[3])
    native_checks(sys.argv[2])
    if failures:
        print(f'{len(failures)} check(s) failed')
        sys.exit(1)
    print('All bundle checks passed')
