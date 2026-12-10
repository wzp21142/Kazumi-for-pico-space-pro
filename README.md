<div align=center>

<h1>Kazumi for PICO Space Pro</h1>

<img src="assets/images/logo/logo_rounded.png" width=200></img>

</div>

为 PICO Space Pro（PICO OS 6）设备适配的 [Kazumi](https://github.com/Predidit/Kazumi) 分支。在上游的基础上新增了：

- **空间窗口**：以 PICO OS 6 的空间窗口运行，初始 1280×720dp，可以缩放。应用标识独立，可与官方版并存。
- **适配注视加捏合的界面**：整个界面放大到 1.2 倍，按钮达到 PICO 设计规范要求的大小；所有可操作的控件都有眼动追踪高亮，包括对话框和弹出菜单。
- **重新设计的播放界面**：控件分布在几块半透明的底板上，进度条注视后捏住拖动，已开启的功能以主题色显示。
- **2D 转 3D（实验性）**：播放时把普通影片实时转换成立体画面，依赖头显上的 PICO 视频播放器。
- **超分辨率开关**：播放界面只保留一个开关，档位和着色器在设置中选择，默认使用计算着色器。

<table>
  <tr>
    <td><img alt="主界面" src="static/screenshot/pico_home.jpg"></td>
    <td><img alt="播放界面" src="static/screenshot/pico_player.jpg"></td>
    <td><img alt="2D 转 3D" src="static/screenshot/pico_3d.jpg"></td>
  </tr>
  <tr>
    <td align="center">主界面</td>
    <td align="center">播放界面</td>
    <td align="center">2D 转 3D（截图为单眼画面）</td>
  </tr>
</table>

番剧采集、规则、播放、弹幕、追番等功能全部来自上游，使用说明请参阅 [上游的 README](https://github.com/Predidit/Kazumi#readme) 和
[文档](https://kazumi.app/)。本分支相对上游的全部改动见 [变更说明](CHANGES.md)。

> 目前基于 Kazumi 2.4.9。安装包可在 [Releases](https://github.com/wzp21142/Kazumi-for-pico-space-pro/releases) 页面下载。

## 2D 转 3D（实验性）

播放界面右上角的“3D”开关。打开后换集、换片都保持开启，直到手动关闭。头显上没有安装 PICO 视频播放器时，不显示这个开关。

- 转换使用的是 PICO 视频播放器内置的引擎。它不是公开接口，系统或播放器更新后可能失效；出现问题时会给出提示并回到 2D。
- 转换的性能开销较大。倍速高于 1 时，每秒转换的帧数与 1 倍速时相同；与超分辨率同时开启时负担更重，画面可能不流畅。

## 从源码构建

需要 Flutter 3.50.2 或更新的稳定版、Android SDK（平台 36、CMake、NDK）和 JDK 21。

```bash
flutter pub get
flutter build apk --release --split-per-abi --target-platform android-arm64
```

发布用的安装包请始终用上面这条命令构建：版本号与 `--split-per-abi` 有关，换一种构建方式得到的安装包无法覆盖安装旧版本。

调试构建（`--debug`、`--profile`）的应用 ID 多一个 `.dev` 后缀，可以和正式构建装在同一台设备上。

## 与上游同步

`lib/pico/` 和 Android 侧的 `pico` 包是本分支新增的代码，其余文件尽量保持不变，便于合并上游的新版本：

```bash
git remote add upstream https://github.com/Predidit/Kazumi.git
git fetch upstream --tags
git merge <新的上游标签>
```

## 许可

和上游一样，基于 [GNU 通用公共许可证第 3 版（GPL-3.0）](LICENSE) 授权，本分支新增的代码同样如此。

### 免责声明

与上游相同地：

本项目基于 GNU 通用公共许可证第 3 版（GPL-3.0）授权。我们不对其适用性、可靠性或准确性作出任何明示或暗示的保证。在法律允许的最大范围内, 作者和贡献者不承担任何因使用本软件而产生的直接、间接、偶然、特殊或后果性的损害赔偿责任。

使用本项目需遵守所在地法律法规, 不得进行任何侵犯第三方知识产权的行为。因使用本项目而产生的数据和缓存应在24小时内清除, 超出 24 小时的使用需获得相关权利人的授权。

### 字体

内嵌字体为 [MiSans](https://hyperos.mi.com/font/zh/details/sc/)，由 Xiaomi 开发并拥有版权，依照
《MiSans 字体知识产权许可协议》使用。

### 隐私

和上游一样：不收集任何用户数据，不使用任何遥测组件。

## 致谢

首先感谢 [Kazumi](https://github.com/Predidit/Kazumi) 和它的 [所有贡献者](https://github.com/Predidit/Kazumi/graphs/contributors)：
这个分支的绝大部分代码是他们写的。上游致谢的项目同样是本分支的基础：

- [弹弹play](https://www.dandanplay.com/)：弹幕来自弹弹play开放弹幕网络。
- [Bangumi](https://bangumi.tv/)：番剧元数据来自 Bangumi 开放 API。
- [media-kit](https://github.com/media-kit/media-kit)、[XpathSelector](https://github.com/simonkimi/xpath_selector)、
  [Anime4K](https://github.com/bloc97/Anime4K)、[SyncPlay](https://github.com/Syncplay/syncplay)、
  [trace.moe](https://trace.moe)、[avbuild](https://github.com/wang-bin/avbuild)、
  [hive](https://github.com/isar/hive)。
