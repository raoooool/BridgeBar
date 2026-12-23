<img src="docs/BridgeBar.png" alt="" width="88" height="88">

# BridgeBar

一个 macOS 菜单栏应用，让运行在 OrbStack 里的 Homebridge 在家庭网络中发布 HomeKit 服务，并用 Mac 内置蓝牙唤醒已学习的小米电视。两个功能可单独使用。Swift、SwiftUI 和系统框架，无第三方运行时依赖。

## 功能

- 在选定虚拟网卡上发现 `_hap._tcp`，按 Homebridge 数据目录中的标识、端口和类别筛选主网桥和独立配件。保留配对所需的 TXT 记录，并在所选家庭网卡上发布 Mac 的主机名及原始端口。
- 同一配件有多条记录时优先使用较新的配置版本，合并 Bonjour 重名后缀。离开指定网卡或网段会暂停转发。网络恢复时自动重试。
- 可选使用 CoreBluetooth 学习电视的短名称和 128 位服务 UUID。按需广播约 14 秒。已在一台中国大陆版小米电视 ES 上验证过该唤醒方式，其他型号及固件可能不同。
- 支持手动唤醒和 Homebridge 插件的本机开机请求，提供独立开关、状态显示和可选登录启动。

应用不代理 HomeKit 控制流量，不打开 HTTP 端口，也不需要安装额外的系统服务。Homebridge 的 TCP 端口需已从局域网可达。请避免同时运行其他相同服务的转发器。

## 安装与升级

从 [GitHub Releases](https://github.com/raoooool/BridgeBar/releases/latest) 下载 Apple Silicon 版 ZIP。升级前先退出旧版，解压后将 BridgeBar 放入「应用程序」并打开。原有配置和电视唤醒参数会保留。发布包使用本地临时签名，未经 Apple 公证。升级后 macOS 可能再次请求目录、本地网络或蓝牙权限。

菜单栏双拱桥上方的实心点表示已启用的服务均已就绪。空心圈表示服务已暂停或尚未就绪，点开面板即可查看各项状态。

## 构建

面向 macOS 13 或更高版本。在 Apple Silicon Mac 上使用近期的 Xcode Command Line Tools 构建。需要 Swift 编译器、系统 SDK 和 codesign。

```sh
git clone https://github.com/raoooool/BridgeBar.git
cd BridgeBar
./test.sh
./build.sh
open .build/BridgeBar.app
```

默认采用本地临时签名，未做 Apple 公证。若已有签名证书可通过环境变量 `SIGN_IDENTITY` 指定。建议将构建好的应用放入当前用户的应用程序文件夹，再开启登录启动。重新构建后 macOS 可能再次询问权限。

## 配置广播

1. 点击菜单栏的 BridgeBar 图标，打开齿轮设置。选择 Mac 上映射到容器 `/homebridge` 的文件夹，其中应有 `config.json`。不要选择项目外层目录。
2. 选择发现配件的来源网卡和家庭网络。OrbStack 的来源常为 `bridge100`。目标应为 Mac 连接家庭网络的 Wi-Fi 或以太网接口。根据系统提示允许本地网络和所选目录访问。
3. 打开 HomeKit 广播。核对发布数量和端口。保留现有配对。若数量不足，检查容器是否使用 host 网络、Homebridge 的 Bonjour 发布设置和独立配件的元数据。可点刷新重新发现。

网段只用于减少意外发布，无法鉴别相同网段的不同网络。在公共网络或不可信环境中请关闭转发。应用不更改防火墙和路由器配置。

## 可选的电视开机

1. 在设置中填写自有电视当前的局域网 MAC 地址。开启电视唤醒，并允许蓝牙访问。无需录入小米账号。
2. 点击「学习开机」，用家庭 App 或遥控器让电视待机，等约 12 秒，再将 iPhone 放在 Mac 附近用米家开机。保持米家在前台数秒。
3. 学习时最多监听五分钟。使用电视地址前缀筛选，五次观察结果一致后才保存。此匹配不是设备身份认证，请在受控环境操作。若看到多组参数、超时或手动停止，保留旧参数。
4. 等电视再次待机，点「唤醒电视」实测。显示已发送代表 Mac 已广播，仍需核对电视是否亮屏。Mac 需要保持唤醒并处于蓝牙范围内。

若需「家庭」里的电源按钮联动，需要支持共享目录唤醒的 `homebridge-mitv-es-local` 0.3.0 或兼容版本，其平台为 `MiTvEsLocal`。打开插件的 `enableRemote` 和 `enableMacWake` 并重启 Homebridge。请停用旧的独立唤醒助手。应用不修改 Homebridge 配置。外部插件的已发布版本可能落后于本地开发版。

## 本机数据和权限

电视唤醒通过 macOS 文件系统通知接收插件写入的请求。插件需要在同一目录内通过重命名发布请求文件。使用其他容器环境时，请确认共享目录能将文件变化通知传给宿主机。

应用每 5 秒检查网络状态，平时复用已读取的 Homebridge 配置。配置或独立配件文件变更后会在下一次检查时刷新，并每 5 分钟重新读取一次以防遗漏通知。也可点击刷新按钮立即重新读取。

- 配置和电视广播参数保存在当前用户的 `~/Library/Application Support/BridgeBar/` 中。不要上传此文件夹、Homebridge 数据目录或完整的配件日志。
- 为发现配件，应用读取 `config.json` 和 `accessories/externalAccessories` 中的必要字段，不保存 HomeKit PIN。当电视联动启用时，插件和应用通过数据目录内的 `.mitv-wake-<id>` 交换短效请求和回执。会话标识、时间戳与请求编号用于过滤过期及重复操作。能写入此目录的进程也可能请求开机，请只用可信插件。
- 关闭「登录时启动」并退出即可停止服务。移除应用前如需清除个人配置，可在备份后自行删除其应用支持目录。

## 测试与许可

`./test.sh` 使用样例标识和隔离的临时目录，覆盖 TXT 校验、配置版本、蓝牙数据往返、请求有效期和助手互斥。不会发送开机指令。

[MIT License](LICENSE)。本项目为独立社区工具，与 Apple、小米、OrbStack 或 Homebridge 官方无隶属关系。
