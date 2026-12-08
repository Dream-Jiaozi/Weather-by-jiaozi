"""Check Android 15 immersive gestures and protected three-button scrolling."""
import re
from pathlib import Path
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
screenshot_dir = Path('android-15-screenshots')
screenshot_dir.mkdir(exist_ok=True)
adb('shell', 'cmd', 'uimode', 'night', 'yes')

def ui_tree():
    adb('shell', 'rm', '-f', '/sdcard/qingyu-welcome.xml')
    adb('shell', 'uiautomator', 'dump', '/sdcard/qingyu-welcome.xml')
    return ET.fromstring(adb('shell', 'cat', '/sdcard/qingyu-welcome.xml'))


def wait_for_text(text):
    for _ in range(12):
        try:
            for node in ui_tree().iter('node'):
                if node.get('package') == PKG and text in (node.get('text'), node.get('content-desc')):
                    return node
        except (subprocess.SubprocessError, ET.ParseError):
            pass
        time.sleep(1)
    raise AssertionError(f'Text not visible: {text}')


def tap(node):
    l, t, r, b = map(int, re.findall(r'\d+', node.attrib['bounds']))
    adb('shell', 'input', 'tap', str((l+r)//2), str((t+b)//2))


def capture(name):
    (screenshot_dir / name).write_bytes(
        subprocess.check_output(['adb', 'exec-out', 'screencap', '-p'], timeout=15)
    )


# Clean install/clear must enter the welcome view, without a weather request.
adb('shell', 'pm', 'clear', PKG)
adb('shell', 'am', 'start', '-W', '-n', f'{PKG}/.MainActivity')
wait_for_text('欢迎使用晴屿天气')
wait_for_text('Weather-by-jiaozi · MIT 许可证')
browser_button = wait_for_text('在浏览器打开 API 平台')
capture('first-launch-dark.png')
portal = 'https://platform.weathercn.com/'
browser = adb('shell', 'cmd', 'package', 'resolve-activity', '--brief', '-a',
              'android.intent.action.VIEW', '-c', 'android.intent.category.BROWSABLE', '-d', portal)
if browser and '/' in browser.splitlines()[-1]:
    tap(browser_button)
    for _ in range(8):
        task_log = adb('logcat', '-d', '-s', 'ActivityTaskManager:I')
        if any('START' in x and 'platform.weathercn.com' in x for x in task_log.splitlines()):
            break
        time.sleep(1)
    else:
        raise AssertionError('The welcome link did not dispatch an external browser intent')
    adb('shell', 'am', 'start', '-W', '-n', f'{PKG}/.MainActivity')
    wait_for_text('欢迎使用晴屿天气')
    print('PASS Android 15 welcome link: browser handoff and returning without dismissing')
else:
    print('SKIP Android 15 browser handoff: emulator has no browser handler')
adb('shell', 'input', 'swipe', str(width//2), str(height*4//5), str(width//2), str(height//3), '350')
tap(wait_for_text('开始使用'))
wait_for_text('搜索城市')
adb('shell', 'am', 'force-stop', PKG)
adb('shell', 'am', 'start', '-W', '-n', f'{PKG}/.MainActivity')
wait_for_text('搜索城市')
print('PASS Android 15 welcome: visible on first launch, skippable without API Key, stays dismissed')

for navigation in ('gestural', 'threebutton'):
    overlay = f'com.android.internal.systemui.navbar.{navigation}'
    adb('shell', 'cmd', 'overlay', 'enable-exclusive', '--category', overlay)
    listing = adb('shell', 'cmd', 'overlay', 'list')
    assert f'[x] {overlay}' in listing, listing
    time.sleep(1.5)
    adb('shell', 'am', 'force-stop', PKG)
    adb('shell', 'am', 'start', '-W', '-n', f'{PKG}/.MainActivity')
    x, y, r, b = viewport()
    assert r > x and b > y
    if navigation == 'gestural':
        assert b >= height - 2, ("gesture viewport should extend behind the bar", b, height)
    else:
        assert b <= height - safe_pixels + 2, ("three-button controls must stay clear", b, height)
    for _ in range(5):
        adb('shell', 'input', 'swipe', str(width // 2), str(b - safe_pixels - 30), str(width // 2), str(y + 55), '290')
    time.sleep(1.5)
    adb('shell', 'uiautomator', 'dump', '/sdcard/qingyu-a15.xml')
    tree = ET.fromstring(adb('shell', 'cat', '/sdcard/qingyu-a15.xml'))
    footer = next((n for n in tree.iter('node') if n.get('package') == PKG and n.get('text', '').startswith('数据：')), None)
    assert footer is not None, 'weather list footer must remain reachable after scrolling'
    (screenshot_dir / f'{navigation}-dark-end.png').write_bytes(
        subprocess.check_output(['adb', 'exec-out', 'screencap', '-p'], timeout=15)
    )
    foot = tuple(map(int, re.findall(r'\d+', footer.attrib['bounds'])))
    assert foot[-1] <= height - safe_pixels + 2, (navigation, foot, height, safe_pixels)
    mode = "edge-to-edge viewport" if navigation == "gestural" else "safe viewport"
    print(f"PASS Android 15 {navigation}: {mode}, reachable footer clear of controls")
