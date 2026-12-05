# PLATA — Android Native (Kotlin + Jetpack Compose + OpenGL ES 3.0)

- **Package**: `com.plata.darkroom`
- **Min SDK**: 26 (Android 8.0) / **Compile & Target SDK**: 35 (`buildToolsVersion = "35.0.0"`)
- **Toolchain**: Gradle 8.9 · AGP 8.5.2 · Kotlin 2.0.21 · Compose BOM 2024.09.03
- **Dependencies**: 100% AndroidX + Android Framework (OpenGL ES 3.0, Camera2, MediaStore, ExifInterface 1.3.7). Zero GPL, zero third-party image libraries.

## Build APK Locally (macOS with Gradle 8.9 + Android SDK 35)

```bash
export ANDROID_HOME=~/Library/Android/sdk
gradle assembleDebug
# Output APK:
# app/build/outputs/apk/debug/app-debug.apk
```
