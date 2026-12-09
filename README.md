# Kazumi for PICO Space Pro

为 PICO Space Pro（PICO OS 6）设备适配的 [Kazumi](https://github.com/Predidit/Kazumi) 分支。

番剧采集、规则、播放、弹幕、追番等功能全部来自上游，使用说明请看 [上游的 README](https://github.com/Predidit/Kazumi#readme) 和
[文档](https://kazumi.app/)；这里只写本分支多出来的东西。

> **开发中。** 目前基于 Kazumi 2.4.9，还没有发布过安装包。

## 进度

| 功能 | 状态 |
| --- | --- |
| 独立的应用标识，可与官方版并存 | 已完成 |
| 空间窗口（1280×720dp，可缩放） | 已完成 |
| 整个界面放大到 1.2 倍，按钮达到 PICO 设计规范要求的大小 | 已完成 |
| 控件的眼动追踪高亮，包括弹出菜单 | 已完成 |
| 为注视加捏合重新设计的播放界面 | 已完成 |
| 2D 转 3D（实验性，依赖头显上的 PICO 视频播放器） | 已完成 |
| 超分辨率在播放界面只是一个开关，档位和着色器在设置里选，默认用计算着色器 | 已完成 |

“已完成”指功能已实现，并在头显上用应用内的调试命令检查过。相对上游的全部改动见 [变更说明](CHANGES.md)。

## 2D 转 3D（实验性）

播放界面右上角的“3D”开关。打开后换集、换片都保持打开，直到手动关掉。头显上没有安装 PICO 视频播放器时，不显示这个开关。

- 转换用的是 PICO 视频播放器里的引擎。它不是公开的接口，系统或播放器更新后可能失效；出问题时会提示一句并回到 2D。
- 转换比较吃性能。倍速高于 1 时，每秒转换的帧数和 1 倍速时一样多；和超分辨率同时打开时负担更重，画面可能不流畅。

## 从源码构建

需要 Flutter 3.50.2 或更新的稳定版、Android SDK（平台 36、CMake、NDK）和 JDK 21。

```bash
flutter pub get
flutter build apk --release --split-per-abi --target-platform android-arm64
```

发布用的包请始终用上面这条命令构建：版本号和 `--split-per-abi` 有关，换一种构建方式得到的包装不到旧版本上。

调试构建（`--debug`、`--profile`）的应用 ID 多一个 `.dev` 后缀，可以和正式构建装在同一台设备上。

## 与上游同步

`lib/pico/` 和 Android 侧的 `pico` 包是本分支自己的代码，其余文件尽量不动，方便合并上游的新版本：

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
