"""Check the actual clip viewport on an Android 15 emulator in both nav modes."""
import re
import subprocess
import time
import xml.etree.ElementTree as ET

PKG = 'com.dreamjiaozi.weather'
TAG = 'qingyu-weather-viewport'


def adb(*args, timeout=25):
    return subprocess.check_output(['adb', *args], timeout=timeout, text=True).strip()


def size_and_density():
    sizes = re.findall(r'([0-9]+)x([0-9]+)', adb('shell', 'wm', 'size'))
    densities = re.findall(r'(\d+)', adb('shell', 'wm', 'density'))
    return tuple(map(int, sizes[-1])), int(densities[-1])


def viewport():
    for _ in range(10):
        try:
            adb('shell', 'uiautomator', 'dump', '/sdcard/qingyu-a15.xml')
            xml = ET.fromstring(adb('shell', 'cat', '/sdcard/qingyu-a15.xml'))
            for n in xml.iter('node'):
                if n.get('package') == PKG and n.get('resource-id', '').endswith(TAG):
                    return tuple(map(int, re.findall(r'\d+', n.attrib['bounds'])))
        except (subprocess.SubprocessError, ET.ParseError):
            pass
        time.sleep(2)
    raise AssertionError('Could not find the actual weather viewport')


assert adb('shell', 'getprop', 'ro.build.version.sdk') == '35'
adb('install', '-r', 'android/app/build/outputs/apk/debug/app-debug.apk')
(width, height), density = size_and_density()
assert height > width
safe_pixels = round(28 * density / 160)
for navigation in ('gestural', 'threebutton'):
    overlay = f'com.android.internal.systemui.navbar.{navigation}'
    adb('shell', 'cmd', 'overlay', 'enable-exclusive', '--category', overlay)
    listing = adb('shell', 'cmd', 'overlay', 'list')
    assert f'[x] {overlay}' in listing, listing
    time.sleep(1.5)
    adb('shell', 'am', 'force-stop', PKG)
    adb('shell', 'am', 'start', '-W', '-n', f'{PKG}/.MainActivity')
    x, y, r, b = viewport()
    assert r > x and b > y and b <= height - safe_pixels + 2, (navigation, b, height, safe_pixels)
    adb('shell', 'input', 'swipe', str(width // 2), str(b - 50), str(width // 2), str(y + 50), '450')
    x, y, r, b = viewport()
    assert b <= height - safe_pixels + 2, (navigation, b, height, safe_pixels)
    print(f'PASS Android 15 {navigation}, including scroll: viewport ends {height - b}px above display edge')
