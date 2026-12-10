# 视频播放器 1.0.5

一个完全离线的本地视频播放器，Objective-C + UIKit 写成，播放内核用 MobileVLCKit 3.7.5。
面向 iOS 16.0 及以上，未签名 IPA 通过 TrollStore 安装。

- Bundle ID：`com.personal.videoplayer`
- 桌面名称：视频播放器
- 版本：1.0.5 (6)
- 网络：除「从相册导入」时由系统从 iCloud 下载原片外，不发起任何请求、不上传内容、不申请本地网络权限、不接统计 / 崩溃 SDK

## 1.0 能做什么

**视频库**
- 读取 `Documents/Videos`，列表显示缩略图、时长、大小、格式
- 有播放记录的条目在缩略图下方显示进度线
- 右上角 `+` 提供两个入口：从「相册」导入、从「文件」导入（都可多选）
- 相册导入用系统选择器（PHPicker），不需要「访问所有照片」权限；iCloud 里没下载到本机的视频会先下载，界面有逐项进度和取消按钮
- 文件导入支持 MKV / WebM / AVI / MP4 / MOV 等
- 支持 Files App 文件共享、Finder 数据线拖入、隔空投送到本 App
- 排序：最近添加 / 名称 / 时长 / 大小
- 左滑删除（二次确认），长按菜单支持「从头播放」

**播放**
- 单击显隐控件，双击左右 ±5 秒，长按 2 倍速，上下滑调亮度/音量，横向拖动找进度
- 进度条拖动时显示目标时间的小窗预览帧
- 断点续播：再次打开同一个视频直接从上次位置继续，不弹询问
- 倍速 0.5× / 0.75× / 1× / 1.25× / 1.5× / 2×，会记住上次选择
- 循环：关闭 / 列表 / 单个；「自动播放下一集」可单独开关
- 画面：自动 / 适应 / 填充。自动模式按片源比例判断，2:1–2.40:1 宽银幕铺满，其余完整显示
- 音轨切换、内嵌字幕切换、同目录同名 `.srt/.ass/.ssa/.vtt` 自动加载、从文件手动添加字幕
- 锁定：锁定后只保留左上角解锁按钮，避免误触
- 切后台自动暂停；拔耳机、来电等音频中断立即暂停，不会突然外放

**设置**
- 继续播放、自动播放下一集、默认画面、三个手势开关
- 视频占用统计、清空播放记录
- 诊断日志：一键复制 / 导出 / 清空，出问题时把内容发给开发者
- 版本 / 引擎 / 离线说明

**诊断日志（给开发者看的）**
- 记录启动环境、导入每一步、播放状态机、错误与崩溃
- 只写本机 `Library/VPLogs`，不进 iCloud 备份、不上传
- 单文件超过 1 MB 启动时轮转，保留最近两份

## HIG 落地要点

- 固定深色（媒体类 App 允许只做深色），不提供 App 内浅色开关
- 所有可点区域 ≥ 44×44pt；播放/暂停 62pt
- 正文 17pt，说明文字 13pt，分组标题 13pt
- 主文字纯白（21:1）、次文字 #8E8E93（约 6:1）、强调蓝 #0A84FF（约 5:1）
- 只有加载超过 2 秒才显示转圈，避免一闪而过
- 状态栏常显（iOS 16 上隐藏后无法恢复），Home 指示条不隐藏
- 手势不是唯一途径：每个手势都有对应的屏幕按钮
- 断点续播不询问，直接继续；切后台按 HIG 要求暂停

## 目录结构

```
Sources/
  VPAppDelegate.h/m          App 生命周期、外部文件打开
  VPLibrary.h/m              视频库、缩略图缓存、播放进度
  VPPhotoImporter.h/m        相册导入：PHPicker、iCloud 取原片、分块拷贝与取消
  VPPlayerEngine.h/m         VLC 封装：状态机、seek、轨道、适配
  VPPlayerPieces.h/m         进度条、预览帧生成、HUD
  VPPlayerViewController.h/m 全屏播放页
  VPLibraryViewController.h/m视频列表页
  VPSettingsViewController.h/m 设置页
  VPLog.h/m                  本地诊断日志（文件、轮转、崩溃标记）
  VPDiagnosticsViewController.h/m 日志查看与导出
  VPTheme.h/m                颜色、字号、时间格式化
Resources/
  Info.plist
  Icons/                     App 图标
build.sh                     交叉编译脚本
```

## 构建

产物已在 Linux 上交叉编译完成，脚本为 `build.sh`。依赖：

- iPhoneOS16.5.sdk
- clang + ld64.lld（LLVM 17 或 Swift 5.8 工具链自带）
- `MobileVLCKit.framework`（3.7.5，来自 CocoaPods 的 `MobileVLCKit-3.7.5-a213fd11-6de05adc.tar.xz`）

```bash
VLC_FRAMEWORK=/opt/vlc/MobileVLCKit.framework SDK=/path/to/iPhoneOS16.5.sdk bash build.sh
```

输出 `视频播放器-1.0.5.ipa`（未签名）。TrollStore 直接安装即可。

## 1.0 没做

- 画中画（VLC 渲染层要换成 AVSampleBufferDisplayLayer 才能接 AVPictureInPictureController）
- 投屏 / DLNA、网络串流（产品定位是纯离线）
- 字幕字体、大小、颜色自定义
- A-B 循环、逐帧、GIF 导出、均衡器

## 版本记录

- 1.0.0 (1) 首个版本：视频库、播放、手势、续播、音轨字幕、设置
- 1.0.1 (2) 新增「从相册导入」：系统选择器免相册权限、iCloud 原片自动下载、逐项进度与取消；导入失败会说明原因
- 1.0.2 (3) 新增诊断日志：启动环境、相册/文件导入每一步、播放状态与错误、崩溃标记；设置里可复制或导出
- 1.0.3 (4) 双击与 ±按钮步长改为 5 秒；播放页工具按钮文案 9pt → 11pt（对齐 HIG 最小字号）
- 1.0.5 (6) 快退/快进按钮换成选定的「胶囊」图标：圆角胶囊描边 + 实心三角 + 数字 5，快进镜像、数字正向
- 1.0.4 (5) 快退/快进按钮改为自绘「箭头 + 5」图标，和系统的 10/15 秒图标同一观感
