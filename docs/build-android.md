# Android 打包指南

本文档详细说明如何从源码构建 ProxyPin 的 Android APK，包含环境要求、签名配置、常见问题处理。

---

## 环境要求

| 工具 | 版本要求 | 说明 |
|------|----------|------|
| Flutter | ≥ 3.0.2 | [安装指南](https://docs.flutter.dev/get-started/install) |
| Android SDK | compileSdk 见 `android/app/build.gradle` | 通过 Android Studio SDK Manager 安装 |
| Android NDK | 27.0.12077973 | SDK Manager → SDK Tools → NDK |
| Rust + rustup | 最新稳定版 | 项目依赖 `flutter_js`，需要 Rust 编译原生代码 |
| JDK | 8 或以上 | Android 构建依赖 |

---

## 第一步：安装 Rust

项目依赖 `flutter_js` 插件，该插件包含 Rust 原生代码，**不安装 Rust 会导致构建失败**。

**Windows（推荐使用国内镜像）：**

在 cmd 中设置镜像后运行安装包：

```cmd
set RUSTUP_DIST_SERVER=https://mirrors.ustc.edu.cn/rust-static
set RUSTUP_UPDATE_ROOT=https://mirrors.ustc.edu.cn/rust-static/rustup
```

然后下载并运行 [rustup-init.exe](https://win.rustup.rs/x86_64)，出现提示后按 `1` 回车使用默认安装。

安装完成后**重新打开终端**，验证：

```cmd
rustc --version
cargo --version
```

**macOS / Linux：**

```bash
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh
```

---

## 第二步：生成签名 Keystore

> 如果你已有 keystore 文件，跳到第三步。

**Windows（cmd）：**

先创建存放目录：

```cmd
mkdir D:\developer\keys
```

生成 keystore：

```cmd
keytool -genkey -v -keystore D:\developer\keys\proxypin.jks -keyalg RSA -keysize 2048 -validity 36500 -alias proxypin
```

命令执行过程中会依次提示：
1. 设置密钥库口令（记住，后面要用）
2. 填写姓名、组织、城市、省份、国家代码（可随意填，国家代码填 `CN`）
3. 最后确认输入 `y` 回车

`-validity 36500` 表示 100 年有效期。

**macOS / Linux：**

```bash
mkdir -p ~/keys
keytool -genkey -v -keystore ~/keys/proxypin.jks -keyalg RSA -keysize 2048 -validity 36500 -alias proxypin
```

---

## 第三步：配置 key.properties

在项目的 `android/` 目录下创建 `key.properties` 文件（该文件已加入 `.gitignore`，不会被提交到版本库）：

```properties
keyAlias=proxypin
keyPassword=你的密钥口令
storeFile=D:\\developer\\keys\\proxypin.jks
storePassword=你的密钥库口令
```

> **注意：** Windows 路径中的反斜杠需要双写 `\\`。macOS/Linux 使用正斜杠，如 `/Users/yourname/keys/proxypin.jks`。

---

## 第四步：安装依赖

```bash
cd /path/to/proxypin
flutter pub get
```

---

## 第五步：执行打包

**方式一：Fat APK（单文件，兼容所有架构）**

```bash
flutter build apk --release
```

输出路径：
```
build/app/outputs/flutter-apk/app-release.apk
```

**方式二：按 ABI 拆分（体积更小，推荐上传应用市场）**

```bash
flutter build apk --release --split-per-abi
```

会生成三个文件：

| 文件 | 适用设备 |
|------|----------|
| `app-armeabi-v7a-release.apk` | 32 位 ARM（老机型） |
| `app-arm64-v8a-release.apk` | 64 位 ARM（主流机型） |
| `app-x86_64-release.apk` | x86_64（模拟器） |

**方式三：AAB（上架 Google Play 必须使用）**

```bash
flutter build appbundle --release
```

输出路径：
```
build/app/outputs/bundle/release/app-release.aab
```

---

## 第六步：验证签名（可选）

```bash
keytool -printcert -jarfile build/app/outputs/flutter-apk/app-release.apk
```

确认输出中的 `Owner` 信息与你创建 keystore 时填写的一致。

---

## 常见问题

### ❌ `rustup not found in PATH`

**原因：** 未安装 Rust 或安装后未重启终端。

**解决：** 按照第一步安装 Rust，安装完成后关闭当前终端，重新打开一个新终端再执行构建。

---

### ❌ `NDK not installed` 或 `NDK version mismatch`

**原因：** 项目在 `android/app/build.gradle` 中指定了 `ndkVersion "27.0.12077973"`，该版本未安装。

**解决：** 打开 Android Studio → SDK Manager → SDK Tools → 勾选 NDK (Side by side) → 安装对应版本。

如遇插件要求更高版本 NDK，按提示将 `build.gradle` 中的 `ndkVersion` 修改为插件要求的最高版本。

---

### ❌ `key.properties` 找不到 / 未配置签名

**症状：** 打包成功但 APK 使用了 debug 签名，或构建时报 `keystore file not found`。

**解决：** 确认 `android/key.properties` 文件存在，路径在 `android/` 目录下（不是 `android/app/`），且 `storeFile` 路径指向实际存在的 `.jks` 文件。

---

### ❌ Gradle 构建很慢 / 超时

**原因：** `android/gradle.properties` 中默认配置了本地代理：

```properties
systemProp.http.proxyHost=127.0.0.1
systemProp.http.proxyPort=7897
```

**解决：** 如果你没有运行本地代理，注释掉这几行：

```properties
# systemProp.http.proxyHost=127.0.0.1
# systemProp.http.proxyPort=7897
# systemProp.https.proxyHost=127.0.0.1
# systemProp.https.proxyPort=7897
```

---

### ❌ `CorruptedCacheException` / Gradle 缓存损坏

**症状：** 大量 `Corrupted DataBlock` 错误，构建失败。

**解决：** 停止 Gradle 守护进程后清除损坏缓存，再重新构建：

```bash
# 停止 Gradle 守护进程
./android/gradlew --stop
```

**Windows PowerShell：**
```powershell
Remove-Item -Recurse -Force "$env:USERPROFILE\.gradle\caches\journal-1"
Remove-Item -Recurse -Force "$env:USERPROFILE\.gradle\caches\8.11.1\transforms"
Remove-Item -Recurse -Force "build"
```

**macOS / Linux：**
```bash
rm -rf ~/.gradle/caches/journal-1
rm -rf ~/.gradle/caches/8.11.1/transforms
rm -rf build
```

清除后重新执行 `flutter build apk --release`。

---

### ❌ `Could not close incremental caches` (Kotlin 编译警告)

**症状：** 构建日志中出现大量 `Could not close incremental caches` 警告，但最终显示 `✓ Built`。

**说明：** 这是 Kotlin 增量编译缓存的警告，**不影响最终 APK 的正确性和签名**，可以忽略。如果想消除这些警告，升级 Kotlin 版本即可。

---

### ❌ `this and base files have different roots`

**症状：** Kotlin 编译时报 `IllegalArgumentException: this and base files have different roots`。

**说明：** 这是 Kotlin 增量编译在跨驱动器路径下的已知问题（项目在 D 盘，pub cache 在 C 盘）。**不影响构建结果**，APK 会正常生成。

---

### ❌ 首次构建时间很长

**原因：** 首次构建需要：
- 下载 Android 交叉编译工具链（Rust 的 `armv7-linux-androideabi`、`aarch64-linux-android`、`x86_64-linux-android` target）
- 编译 Rust 原生代码
- 编译所有 Flutter/Dart 代码

**预期耗时：** 10 ～ 40 分钟（取决于网速和机器性能）。后续增量构建会快很多。

---

## 输出文件说明

| 构建命令 | 输出路径 | 用途 |
|----------|----------|------|
| `flutter build apk --release` | `build/app/outputs/flutter-apk/app-release.apk` | 直接安装 |
| `flutter build apk --release --split-per-abi` | `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` 等 | 应用市场分发 |
| `flutter build appbundle --release` | `build/app/outputs/bundle/release/app-release.aab` | Google Play |
