# CampusCare Neo

校园日常健康记录与可穿戴设备同步应用 · **v1.4.0-alpha**

在 iPhone 上按日期查看步数、饮水、睡眠和运动。轮换佩戴 Apple Watch 和 Amazfit 时，可以指定主表，也可以只替换某个时段的数据。原始记录保存在各自的来源下，便于核对。

[使用与备份](CampusCareNeo/使用与备份说明.md) · [连接手表](CampusCareNeo/手表开发与验收.md) · [代码导读](CampusCareNeo/中文代码课.md) · [原版 iOS 16 工程](docs/Classic.md)

| 健康日历 | 每日记录 | 趋势统计 |
| :---: | :---: | :---: |
| <img src="docs/screenshots/SampleMonth.png" width="220" alt="按日期展示目标和同步状态"> | <img src="docs/screenshots/SampleDay.png" width="220" alt="目标和心率采样详情"> | <img src="docs/screenshots/SampleTrend.png" width="220" alt="近 30 天步数趋势"> |

| Apple Watch | Amazfit GTR 4 | Amazfit GTS 4 |
| :---: | :---: | :---: |
| <img src="docs/screenshots/WatchCalendar-184.png" width="150" alt="表端日历"> | <img src="docs/screenshots/GTR4-month.png" width="210" alt="圆屏步数热力图"> | <img src="docs/screenshots/GTS4-detail.png" width="180" alt="方屏日期详情"> |

以上界面使用隔离的模拟数据。手机图来自模拟器，手表图为组件或控件渲染。当前版本尚未完成真机联合验证。

## 快速开始

下载本次测试版源码并解压，或从仓库克隆测试分支。

```sh
git clone --branch feature/campuscare-neo https://github.com/Yeah-code666/CampusCare.git
cd CampusCare
open CampusCareNeo/CampusCareApp.xcodeproj
```

- **iPhone / Apple Watch**　使用提供 iOS 26.5 SDK 和 watchOS 支持的 Xcode。选择 CampusCareApp scheme 与兼容的模拟器。真机需要配置签名和权限。watchOS 最低版本为 10.0。
- **华米手表**　[双机型开发测试包](CampusCareNeo/ZeppWatch/dist/CampusCare-1.4.0.zab) 适配 GTR 4 与 GTS 4。使用 Zepp OS API 3.0 和开发占位 appId。安装取决于开发者账户和设备固件。
- **离线体验**　将 [HTML 交互预览](华米手表交互预览.html) 下载到电脑并打开。点击表顶的「日历」后可切换月周视图、查看历史和模拟同步。
- **旧版兼容**　仓库根目录的 CampusCare.xcodeproj 仍可单独打开。Neo 和原版的应用标识不同，无法自动访问原版的私有数据。请保留原版与备份。

## 数据处理

手表先保存事件，手机持久化后发送版本回执。手表端已确认记录默认保留 30 天，可设为 1 至 365 天。重发不延长倒计时。长期未同步的记录会触发提示。离线时手机只知道最近一次上报的队列状态。

统计按记录当天生效的目标与杯容量计算，缺失值不进入单项平均值。心率快照与原始样本均值分开展示。临时切换来源缺少基线时，部分步数可能无法计入。

健康日志和备份在本地处理。手动导出的 JSON 含明文个人数据，请妥善保管。可选的 DeepSeek 对话需自行配置会话密钥，主动发送的聊天内容会交给服务提供方。请勿提交个人健康记录或密钥。

## 开发与验证

在 Neo 工程中运行 CampusCareAppTests 和 CampusCareAppUITests。用 Node.js 22.12 或更高版本在仓库根目录执行以下命令，验证手表界面、断线重连、备份和离线预览。

```sh
cd CampusCareNeo/ZeppWatch
node tests/watch.mjs
node tests/link.mjs
node tests/calendar.mjs
node tests/preview.mjs
node tests/html.mjs
```

后续验证重点为蓝牙与锁屏补传、表冠和触觉、通知送达、长时间存储压力、断电恢复与跨时区佩戴。华米自动重连需要小程序运行。请在 [Issues](https://github.com/Yeah-code666/CampusCare/issues) 提交复现步骤、版本和设备型号，并先去除个人健康数据。
