# Building the Android APK

The project includes an Android export preset, **"Android"** in
`export_presets.cfg`. Its settings:

* Package `id.openroad.nusantara`, name "Indonesian Open Road".
* arm64-v8a only. This covers practically every phone from 2017 onward; tick
  armeabi-v7a too if you need very old devices.
* Landscape (sensor) orientation and immersive full screen.
* Compatibility renderer (OpenGL ES 3.0).
* Output: `build/android/IndonesianOpenRoad.apk`.

> The APK was **not** built in the development container. Google's download
> servers (Android SDK, Godot Android templates) were not reachable there.
> Everything else is ready. Follow the steps below on your own machine.

## One-time setup

1. **Godot 4.5.x** editor (the same minor version the project uses).
2. **Export templates.** In the editor: *Editor → Manage Export Templates →
   Download and Install*. Or install `Godot_v4.5.x-stable_export_templates.tpz`
   by hand.
3. **JDK 17** (e.g. Eclipse Temurin 17).
4. **Android SDK.** Easiest is Android Studio. Otherwise install the
   command-line tools and run:
   `sdkmanager "platform-tools" "build-tools;35.0.0" "platforms;android-35" "cmake;3.10.2.4988404" "ndk;23.2.8568313"`
5. In Godot, under *Editor → Editor Settings → Export → Android*, set:
   * **Java SDK Path**: your JDK 17 folder.
   * **Android SDK Path**: your SDK folder.
6. **Debug keystore.** Godot creates one automatically when the Android SDK
   path is set. To make one by hand:
   ```
   keytool -keyalg RSA -genkeypair -alias androiddebugkey -keypass android \
     -keystore debug.keystore -storepass android -dname "CN=Android Debug,O=Android,C=US" -validity 9999
   ```
   and point *Export → Android → Debug Keystore* at it.

## Build

From the editor: *Project → Export… → Android → Export Project* (untick
"Export With Debug" for a release build).

From the command line:

```
godot --headless --export-debug   "Android" build/android/IndonesianOpenRoad.apk
# or, with a release keystore configured in the preset / env vars:
godot --headless --export-release "Android" build/android/IndonesianOpenRoad.apk
```

You can supply release-keystore credentials without writing them into the
repository:

```
export GODOT_ANDROID_KEYSTORE_RELEASE_PATH=/path/release.keystore
export GODOT_ANDROID_KEYSTORE_RELEASE_USER=myalias
export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD=********
```

Install on a phone with USB debugging enabled:
`adb install -r build/android/IndonesianOpenRoad.apk`.

## For the Play Store (AAB)

Set *Gradle Build → Use Gradle Build* on, install the Android build template
(*Project → Install Android Build Template*), and set *Export Format* to AAB.

## Notes for Android

* Touch controls switch on automatically on touch devices (Settings →
  Controls → Touch controls: Auto / Always / Never).
* On first launch phones start on the Low preset (desktop browsers on Medium,
  native desktop on High). UHD is clamped on mobile: MSAA at most
  2×, shadow atlas at most 2048, a smaller view radius and fewer rain
  particles.
* Adaptive resolution targets 30 FPS on mobile and lowers the 3D render scale
  (down to 50 %) on weaker GPUs.
* Saves and settings go to app storage (`user://`). The save is written to a
  temp file and then renamed, and a backup copy is kept.
