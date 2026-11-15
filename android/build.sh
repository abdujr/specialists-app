#!/bin/bash
set -e
cd /home/claude/work/apk
AJ=/home/claude/sdk/plat/android-34/android.jar; R8=/home/claude/sdk/r8b/r8.jar
export JAVA_TOOL_OPTIONS=
rm -rf build && mkdir -p build/cls build/dex assets
cp ../web/index.html assets/index.html
aapt2 compile --dir res -o build/res.zip
aapt2 link -o build/base.apk -I $AJ --manifest AndroidManifest.xml -A assets build/res.zip --min-sdk-version 23 --target-sdk-version 34 --version-code 1 --version-name 1.0
javac -source 8 -target 8 -bootclasspath $AJ -d build/cls src/com/specialists/app/*.java 2>&1 | grep -v "warning\|^Note\|Picked" || true
java -cp $R8 com.android.tools.r8.D8 --release --min-api 23 --no-desugaring --output build/dex $(find build/cls -name '*.class')
cd build && cp base.apk unsigned.apk && zip -q -j unsigned.apk dex/classes.dex && cd ..
if [ ! -f release.p12 ]; then
  openssl rand -hex 12 > keystore-password.txt
  keytool -genkeypair -keystore release.p12 -storetype PKCS12 -storepass "$(cat keystore-password.txt)" -alias specialists -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Specialists App, O=Specialists, C=EG" 2>/dev/null
fi
PW=$(cat keystore-password.txt)
jarsigner -keystore release.p12 -storetype PKCS12 -storepass "$PW" -sigalg SHA256withRSA -digestalg SHA-256 build/unsigned.apk specialists >/dev/null 2>&1
python3 sign_v2.py build/unsigned.apk build/Specialists.apk release.p12 "$PW"
