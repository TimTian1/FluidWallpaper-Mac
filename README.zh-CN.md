# Fluid Wallpaper for Mac

适用于 Apple Silicon 的原生动态壁纸。流体在本机 GPU 上实时计算，静置时由三个缓慢移动的染料源维持流动，鼠标在露出的桌面、Dock 或屏幕顶部菜单栏上移动时，可以搅动颜色。在应用窗口里移动时，壁纸按自己的节奏流动。桌面窗口位于 Finder 图标下方。退出后即可看到原来的系统壁纸。

[English](README.md) · [测试报告](docs/VALIDATION.md) · [版本下载](https://github.com/TimTian1/FluidWallpaper-Mac/releases)

## 安装与使用

1. 使用有权访问私有仓库的 GitHub 账户打开 Releases。下载 arm64 DMG，打开后把 FluidWallpaper 拖入 Applications。也可以下载应用 ZIP，解压后把应用移入 Applications。
2. 双击 FluidWallpaper，露出一部分桌面。通过菜单栏波浪图标打开 **Settings…**。菜单栏空间不足时，在 Finder 中再次打开应用也能进入设置。
3. **Motion** 调整帧率、流速、模拟网格、染料扩散、变色速度和鼠标扰动。**Colors & Light** 提供三套预设、四种自定义染料颜色、背景色，以及独立的 Bloom 和 Sunrays 强度。
4. **Power & Startup** 可选择画质、电池策略、全屏暂停和登录启动。平衡档默认模拟短边为 128 格，帧率为 30 FPS。电池默认降至 15 FPS，也可设置为暂停。手动暂停和鼠标开关可直接从菜单栏操作。

v0.2.0 面向 macOS 13 及以上的 Apple Silicon Mac。本版采用 ad-hoc 签名，尚无 Developer ID 签名和 Apple 公证。将两个安装包和同版本的 SHA256SUMS.txt 放在同一目录后，可运行 `shasum -a 256 -c SHA256SUMS.txt` 核验。如果系统阻止打开，先确认来源和校验结果，或直接从源码构建。确实信任该版本时，可在首次打开之后，到 **System Settings → Privacy & Security** 为这个应用选择 **Open Anyway**。[Apple 说明](https://support.apple.com/en-us/102445)

卸载前关闭 **Open at Login**，从菜单退出应用，再将其移到废纸篓。如需清除设置，退出后执行 `defaults delete io.github.TimTian1.FluidWallpaper`。

## 正方形桌面小组件

macOS 14 或更高版本中，将应用放进 Applications 并打开一次。右键点桌面空白处，选择 **Edit Widgets**，搜索 **Fluid Wallpaper**，把正方形组件拖到桌面。小号可切换三套配色、暂停和恢复；大号还可以设置帧率、画质、Bloom、Sunrays 和鼠标互动。齿轮打开完整设置，可调整自定义颜色。组件按钮直接设定所选值，界面不会轮询应用状态。

## 常见情况

- **壁纸静止**。先看菜单顶部的状态。手动暂停、电池策略、桌面被遮住或全屏都可能暂停渲染。返回普通桌面并露出一部分背景后再检查。
- **登录后没有启动**。先将应用固定放在 Applications，再打开登录启动。若 macOS 需要批准，前往 **General → Login Items** 检查状态。
- **多屏或游戏行为不同**。程序监听屏幕与 Space 变化，并按显示器判断可见性。Stage Manager、虚拟显示器、部分游戏的独占显示模式需要实机复核。鼠标交互仅在活动帧中读取指针位置，无需辅助功能或屏幕录制权限。

## 编译与复测

安装 Apple Command Line Tools 或支持 Swift 5.9 以上的 Xcode。工程只使用系统框架。克隆后可直接打开 FluidWallpaper.xcodeproj，在 Xcode 中选择 **FluidWallpaper → My Mac → Run**。命令行方式如下。

```sh
git clone https://github.com/TimTian1/FluidWallpaper-Mac.git
cd FluidWallpaper-Mac
scripts/build.sh
scripts/test.sh --require-gpu
open build/FluidWallpaper.app
scripts/package.sh
```

应用生成于 `build/`，ZIP、DMG 与校验文件生成于 `dist/`。复测桌面帧率时，退出其他副本，接通电源并保持桌面可见，执行 `build/FluidWallpaper.app/Contents/MacOS/FluidWallpaper --diagnostics --sample-seconds 10`。GitHub Actions 会构建 Xcode 工程并保留日志。推送与应用版本匹配的版本标签后，发布任务会将构建产物上传至预发布页。

原项目采用 MIT 许可证。安装包内保留原作者及完整许可文本。[架构比较](docs/ARCHITECTURE.md) · [上游声明](Resources/NOTICE.md)

