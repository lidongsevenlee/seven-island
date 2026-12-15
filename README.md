<h1 align="center">
  <br>
  <a href="https://github.com/lidongsevenlee/seven-island"><img src="./app-logo.png" alt="Seven Island" width="150"></a>
  <br>
  Seven Island
  <br>
</h1>

macOS 刘海增强工具，将 MacBook 的刘海变成一个动态控制中心，集音乐控制、日历、剪贴板历史、VS Code 项目、备忘录和 HUD 替换等功能于一身。

## 安装

**系统要求：** macOS 14 Sonoma 或更高版本

### 方式一：下载安装

从 [Releases](https://github.com/lidongsevenlee/seven-island/releases) 下载最新版 DMG 并安装。

### 方式二：从源码构建

```bash
git clone https://github.com/lidongsevenlee/seven-island.git
cd seven-island
open boringNotch.xcodeproj
```
在 Xcode 中按 `Cmd + R` 构建并运行。

### 本地调试签名

macOS 会根据代码签名识别申请系统音频等权限的应用。临时签名可能随构建发生变化。长期调试时，可用 `security find-identity -v -p codesigning` 查看可用身份，在项目根目录的 `DebugSigning.local.xcconfig` 中填入固定的签名证书指纹和开发团队 ID。这个文件由 Git 忽略，主程序与 XPC 服务共用同一份配置。

```xcconfig
CODE_SIGN_IDENTITY = 证书的40位SHA1指纹
DEVELOPMENT_TEAM = 10位团队ID
```

用同一台 Mac 交替测试正式版和调试版时，两者的指定要求需要相互兼容。切换签名后，系统可能再次提示授权。Debug 版通过本地构建更新。

```bash
./script/build_and_run.sh --build   # 构建并校验签名，保持当前进程运行
./script/build_and_run.sh --verify  # 构建、启动并核对已加载的文件
./script/build_and_run.sh --verify-lyrics  # 在竖屏常驻音乐页并记录换句时间
```

对照歌词时，先选中音乐页，并让 Seven Island 显示在竖屏上。`--verify-lyrics` 会在 Debug 日志中记录滚动和歌词起点对应的播放进度。媒体设置中可查看当前歌曲的歌词来源及字词时间覆盖率。

脚本使用 `build/DebugDerivedData`。如需并行验证，可用 `SEVEN_ISLAND_DERIVED_DATA` 指定另一个构建目录。启动前会校验签名与应用标识。Xcode 默认的临时签名可用于本地编译，启动脚本要求配置证书。
