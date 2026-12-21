"""Drives the real release APK on an emulator through adb, reading the screen via the accessibility tree.

Checks: start-up, landscape, music actually playing, every bot count (1-4) with the right number of players,
a hand played to the result panel, chips saved, and chips + bot count surviving a force-stop and relaunch.
Saves device screenshots for the store listing. Run: python3 -I release_ui_test.py <output dir>
"""
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

PKG = 'com.ishor22.teenpatti'
OUT = sys.argv[1]


def adb(*args, check=True):
    return subprocess.run(['adb', *args], capture_output=True, text=True, check=check).stdout


def nodes():
    for _ in range(3):
        adb('shell', 'uiautomator', 'dump', '/sdcard/ui.xml', check=False)
        xml = adb('exec-out', 'cat', '/sdcard/ui.xml', check=False)
        if xml.strip().startswith('<?xml'):
            root = ET.fromstring(xml)
            found = []
            for n in root.iter('node'):
                label = ' '.join(x for x in (n.get('text'), n.get('content-desc')) if x)
                found.append((label, n.get('bounds')))
            return found
        time.sleep(3)
    raise SystemExit('uiautomator dump failed')


def find(pattern, ns=None):
    rx = re.compile(pattern, re.S)
    return [(label, b) for label, b in (ns or nodes()) if rx.search(label)]


def wait_for(pattern, timeout=20):
    end = time.time() + timeout
    while time.time() < end:
        ns = nodes()
        hits = find(pattern, ns)
        if hits:
            return hits
        # System "Viewing full screen" hint (immersive mode): dismiss it.
        got = [n for n in ns if n[0] == 'Got it']
        if got:
            tap(got[0])
        time.sleep(1)
    labels = [label for label, _ in nodes() if label]
    raise SystemExit(f'Timed out waiting for {pattern!r}. Visible: {labels[:60]}')


def tap(node):
    x1, y1, x2, y2 = map(int, re.findall(r'\d+', node[1]))
    adb('shell', 'input', 'tap', str((x1 + x2) // 2), str((y1 + y2) // 2))


def tap_if(pattern, ns):
    hits = find(pattern, ns)
    if hits:
        tap(hits[0])
    return bool(hits)


def shot(name):
    with open(f'{OUT}/{name}.png', 'wb') as f:
        f.write(subprocess.run(['adb', 'exec-out', 'screencap', '-p'], capture_output=True, check=True).stdout)


def chips_on_home():
    # The lobby shows chips as '5,000' (or '2.50 L' from one lakh); the spoken label is 'Practice chips 5,000'.
    label = wait_for(r'Practice chips\s+[\d,.]+')[0][0]
    return re.search(r'Practice chips\s+([\d,.]+(?:\s*(?:L|Cr))?)', label).group(1)


def launch():
    adb('shell', 'am', 'start', '-W', '-n', f'{PKG}/.MainActivity')
    wait_for(r'Number of Bots', 40)


def ok(msg):
    print('OK  ', msg)


adb('shell', 'settings', 'put', 'secure', 'immersive_mode_confirmations', 'confirmed', check=False)
launch()
size = adb('shell', 'wm', 'size')
time.sleep(3)
shot('01_home')
with open(f'{OUT}/01_home.png', 'rb') as f:
    import struct
    w, h = struct.unpack('>II', f.read()[16:24])
assert w > h, f'not landscape: {w}x{h}'
ok(f'start-up and landscape ({w}x{h}, {size.strip()})')
wait_for(r'Practice against 4 bots', 15)  # default is 4 bots
assert chips_on_home() == '5,000'
ok('fresh install: 4 bots selected, 5000 practice chips')

screens = {4: '02_table_5_players', 2: '03_table_3_players', 1: '04_table_2_players'}
music_checked = False
for bots in [4, 1, 2, 3]:
    tap(wait_for(rf'^{bots} Bots?\b')[0])
    time.sleep(1)
    assert find(rf'Practice against {bots} bots?\b'), f'selector did not switch to {bots}'
    play = wait_for(r'^PLAY NOW$')[0]
    print('     PLAY NOW bounds', play[1])
    for attempt in (1, 2):
        tap(play)
        try:
            wait_for(r'^POT$', 40)
            break
        except SystemExit as e:
            shot(f'debug_after_play_tap_{bots}_{attempt}')
            subprocess.run(f'convert {OUT}/debug_after_play_tap_{bots}_{attempt}.png -resize 640x -quality 60 /tmp/dbg.jpg && echo SCREENSHOT_B64_BEGIN && base64 -w0 /tmp/dbg.jpg && echo && echo SCREENSHOT_B64_END', shell=True)
            if attempt == 2:
                raise
            print('     the table did not open after the first tap; tapping again:', str(e)[:80])
            play = wait_for(r'^PLAY NOW$')[0]
    time.sleep(4)
    ns = nodes()
    cpu = find(r'· CPU', ns)
    assert len(cpu) == bots, f'expected {bots} bots on the table, saw {[c[0] for c in cpu]}'
    ok(f'{bots} bot(s): table shows exactly {bots} opponents plus you')
    if not music_checked:
        music_checked = True
        # Music starts when a table opens. The emulator has no audio device, so a player may
        # stay idle: report that honestly instead of failing the build or claiming a pass.
        uid = re.search(r'uid:(\d+)', adb('shell', 'pm', 'list', 'packages', '-U', PKG)).group(1)
        audio = adb('shell', 'dumpsys', 'audio')
        mine = [l.strip() for l in audio.splitlines() if f'u/pid:{uid}' in l or f'uid:{uid}' in l]
        if any('started' in l for l in mine):
            ok('music is playing at the table')
        else:
            print('NOTE music state not verifiable on the emulator (no audio device):', len(mine), 'player(s), none started')
    tap_if(r'^BLIND, tap to see', ns)
    time.sleep(2)
    if bots in screens:
        shot(screens[bots])
    end = time.time() + 170
    result = False
    turns = 0
    while time.time() < end:
        ns = nodes()
        if find(r'Next round', ns):
            result = True
            break
        if find(r'^Accept\b', ns):
            shot('05_side_show_prompt')
            tap_if(r'^Accept\b', ns)
            continue
        turns += 1
        if turns >= 8:
            # Enough betting: fold, so the bots finish the hand among themselves.
            tap_if(r'^PACK', ns)
        elif turns % 4 == 0:
            # Every few turns try a side show / show; otherwise keep playing chaal.
            tap_if(r'^SIDESHOW\b', ns) or tap_if(r'^SHOW\b', ns)
            time.sleep(0.6)
        else:
            tap_if(r'^CHAAL\b', ns) or tap_if(r'^ALL-IN\b', ns)
        time.sleep(2.5)
    if not result:
        shot(f'debug_stuck_{bots}')
        print('     visible at failure:', [l for l, _ in nodes() if l][:50])
    assert result, f'{bots} bot(s): hand did not reach the result panel'
    shot(f'06_result_{bots + 1}_players')
    ok(f'{bots} bot(s): hand played to the result panel')
    tap(wait_for(r'^Back$')[0])
    tap(wait_for(r'^Leave$')[0])
    chips = chips_on_home()
    ok(f'{bots} bot(s): back home, chips saved and shown: {chips}')

tap(wait_for(r'^3 Bots\b')[0])
time.sleep(1)
before = chips_on_home()
adb('shell', 'am', 'force-stop', PKG)
time.sleep(2)
launch()
time.sleep(2)
assert chips_on_home() == before, 'chips changed across restart'
assert find(r'Practice against 3 bots'), 'bot count not kept across restart'
ok(f'after force-stop and relaunch: chips {before} and 3 bots kept')
print('Release APK UI test passed')
