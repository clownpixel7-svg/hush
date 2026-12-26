import re, pathlib
p = pathlib.Path('android/app/src/main/AndroidManifest.xml'); s = p.read_text()
perms = ['INTERNET','RECORD_AUDIO','CAMERA','MODIFY_AUDIO_SETTINGS','ACCESS_NETWORK_STATE','CHANGE_NETWORK_STATE','BLUETOOTH_CONNECT','WAKE_LOCK','FOREGROUND_SERVICE','FOREGROUND_SERVICE_MEDIA_PROJECTION','POST_NOTIFICATIONS']
if 'xmlns:tools' not in s: s = s.replace('<manifest ', '<manifest xmlns:tools="http://schemas.android.com/tools" ', 1)
extra = ''.join(f'<uses-permission android:name="android.permission.{x}"/>\n' for x in perms)
extra += '<uses-feature android:name="android.hardware.camera" android:required="false"/>\n'
extra += '<queries><intent><action android:name="android.intent.action.VIEW"/><data android:scheme="https"/></intent></queries>\n'
s = s.replace('<application', extra + '<application', 1)
s = re.sub(r'android:label="[^"]*"', 'android:label="BOND"', s, 1)
s = s.replace('</application>', '<service android:name="de.julianassmann.flutter_background.IsolateHolderService" android:foregroundServiceType="mediaProjection" android:exported="false" tools:node="merge"/>\n</application>', 1)
p.write_text(s)
