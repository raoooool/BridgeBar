<img src="docs/BridgeBar.png" alt="" width="88" height="88">

# BridgeBar

在 Mac 菜单栏管理 **Homebridge 和 Home Assistant 的 HomeKit 广播**。适用于容器内的服务端口已能从局域网访问，但 iPhone 找不到网桥或电视的情况。另可用 Mac 内置蓝牙唤醒已学习的小米电视。

[下载 Apple Silicon 版](https://github.com/raoooool/BridgeBar/releases/latest) · [版本记录](https://github.com/raoooool/BridgeBar/releases) · [报告问题](https://github.com/raoooool/BridgeBar/issues)

## 选择接入方式

| 运行环境 | 在设置中操作 | 授权依据 |
| --- | --- | --- |
| Home Assistant | 选择来源网卡和家庭网络，勾选要转发的网桥和独立配件 | 保存每项的 HomeKit ID、端口和类别 |
| Homebridge | 选择容器内 `/homebridge` 对应的本机目录 | 读取主网桥和独立配件的标识、类别和可用的端口配置 |
| 两者共用 | 保留 Homebridge 目录，再勾选 Home Assistant 服务 | 按 HomeKit ID 去重，已有 Homebridge 配置优先 |

Home Assistant 用户无需提供登录令牌或选择 `.storage` 目录。BridgeBar 只转发 Bonjour 发现信息，保留原始端口和 TXT 记录。HomeKit 控制连接仍由容器处理。应用不会添加米家设备、修改自动化或代替 HomeKit Bridge 集成。

## 安装与升级

需要 macOS 13 或更高版本。下载 Release 中的 ZIP，退出旧版，将解压后的 BridgeBar 放入「应用程序」并打开。发布包使用本地临时签名，未经 Apple 公证。首次运行或升级时，macOS 可能再次询问本地网络、所选目录或蓝牙权限。

- **从 v0.1.x 升级**时会沿用 Homebridge 设置、家庭网段和电视学习参数。新增的 Home Assistant 转发和唤醒通道默认关闭。
- **迁移到 Home Assistant** 时，先在设置中找到并勾选新服务。点击 Homebridge 目录旁的「移除」仅停止使用该目录，原文件保留。用其他程序转发相同配件时，先停掉重复转发，再保存设置。
- **已有配对**通常可在仅更换转发器时保留。若把设备从 Homebridge 迁到 Home Assistant 并生成了新的 HomeKit 身份，需要在「家庭」中重新配对。

## 配置与验证

1. 先在 Home Assistant 中配置 [HomeKit Bridge](https://www.home-assistant.io/integrations/homekit/)，或启动 Homebridge。电视一般会作为独立配件发布。确保各服务端口互不冲突，且 Mac 和家庭局域网能访问这些端口。
2. 点击菜单栏图标，打开齿轮设置。来源选容器所在的虚拟网卡，OrbStack 常用 `bridge100`。家庭网络选 Mac 连接家庭路由器的 Wi-Fi 或以太网接口及网段。
3. 按上表授权。Home Assistant 列表显示来源网卡上的 HomeKit 候选服务，可能包含其他厂商设备。对照 HA 的配对通知核对名称和端口，悬停可查看 ID 和类别。仅勾选自己确认的服务。Homebridge 数据目录应直接包含 `config.json`。
4. 保存后打开「转发」。面板显示已发布数量和预期数量。若有一个网桥和一台独立电视，两项都在运行时应显示 **2 / 2**。已启用的功能都就绪时，菜单栏图标上方为实心点。
5. 首次配对时，在 iPhone「家庭」中分别扫描服务提供的二维码。Home Assistant 配对通知可在其侧栏的「通知」中找到。

### 常见问题

| 现象 | 检查方法 |
| --- | --- |
| 列表为空 | 核对来源网卡、家庭网段和本地网络权限，确认容器正在发布 `_hap._tcp`，点击「重新发现」 |
| 等待 Home Assistant 端口 | 确认容器已启动并将相同的 TCP 端口提供给 Mac 的 `127.0.0.1`。应用会定期检查已选服务，端口恢复后自动重试 |
| 端口或类型已变 | 核对新服务后重新勾选并保存。ID 改变时还需取消旧的离线条目 |
| 已发布但手机连不上 | 核对 OrbStack 局域网端口可见性、防火墙和 Wi-Fi 客户端隔离。只允许可信家庭网络访问，切勿向公网映射 |
| 升级后蓝牙一直等待 | 检查系统设置的「隐私与安全性 → 蓝牙」并确认 BridgeBar 获准访问，再核对电视学习参数 |

## 电视唤醒（可选）

先在设置中填写自有电视的局域网 MAC 地址，再从主面板开启「唤醒」。有已学习参数时不必重新学习。首次使用时点「学习开机」，让电视待机约 12 秒，再将 iPhone 靠近 Mac，用米家开机并保持前台数秒。应用最多监听五分钟，按地址前缀筛选，连续五次观察一致才保存。多组候选、超时或取消会保留旧参数。此筛选无法认证设备身份，请在受控环境中操作。

电视待机后可点「唤醒电视」验证。Mac 需要保持唤醒并处于蓝牙范围内。显示已发送表示 Mac 已开始广播，仍需核对电视是否亮屏。该方式已在一台中国大陆版小米电视 ES 上验证过，其他机型和固件可能不同。

### 从 Home Assistant 请求开机

在设置中勾选「启用 Home Assistant 电视唤醒通道」，同时打开主面板的「唤醒」。状态就绪后，应用使用以下独立目录。只把这个子目录以读写方式挂给兼容的本机适配器。示例适用于使用 `/mitv-wake` 的 Docker Compose 服务，合并进现有的 volumes 列表并重建容器。

```yaml
volumes:
  - "${HOME}/Library/Application Support/BridgeBar/ha-wake:/mitv-wake"
```

需要能实现下述文件协议的电视适配器。Home Assistant 自带的 HomeKit Bridge 和小米官方集成本身不会写入这些请求。BridgeBar 安装包仅包含 Mac 端应用，不附带 HA 电视控制组件。两个平台同时启用时，两个目录相互独立，共用同一台已学习的电视。

### 从 Homebridge 请求开机

可搭配 [homebridge-mitv-es-local](https://github.com/raoooool/homebridge-mitv-es-local) 0.3.0 或兼容版本。平台设为 `MiTvEsLocal`，启用 `enableRemote` 和 `enableMacWake`，重启 Homebridge。请求目录为数据目录下的 `.mitv-wake-<id>`。请停用原先监听同一目录的其他唤醒助手。

### 适配器文件协议

1. 每次读取目录内的 `ready`，获得本次会话标识。没有该文件时等待通道就绪。
2. 在同一目录写入临时文件，格式为 `<会话标识> <随机 UUID> <Unix 毫秒时间戳> wake`，字段用单个空格分隔，末尾不加换行。通过原子重命名发布为 `request`。每次请求用新的 UUID。
3. 等待 `ack` 中匹配本次 UUID 的 `<UUID> started` 或 `<UUID> failed`。旧会话、重复请求或过期请求会被忽略。广播持续约 14 秒，两次唤醒至少间隔 18 秒。

## 运行与隐私

应用使用系统 DNS-SD、文件事件和 CoreBluetooth。每 5 秒检查网络状态，网络或服务恢复时重试。缓存 Homebridge 配置，文件变化后刷新，并每 5 分钟重读以防遗漏。不会修改防火墙和路由器，也无需单独安装转发守护程序。

配置与电视学习参数保存在 `~/Library/Application Support/BridgeBar/`。应用不保存 HomeKit PIN。不要公开本地配置、配件标识或完整日志。能写入唤醒目录的程序也能请求开机，仅按需授权。网段匹配无法区分使用相同地址段的不同网络，离家或连接不可信网络时请关闭转发。

可单独关闭转发、唤醒或登录启动。退出应用会撤回广播并停止接收唤醒请求，容器和原有智能家居服务继续独立运行。

## 从源码构建与测试

使用近期的 Xcode Command Line Tools 和系统 SDK。在 Apple Silicon Mac 上运行以下命令。

```sh
git clone https://github.com/raoooool/BridgeBar.git
cd BridgeBar
./test.sh
./build.sh
open .build/BridgeBar.app
```

默认使用本地临时签名，已有证书时可设置 `SIGN_IDENTITY`。测试使用临时目录、示例配件数据和临时回环监听端口，覆盖旧设置迁移、双平台筛选、TXT 校验、端口可用性、蓝牙数据往返和请求隔离。测试不会向真实电视发送唤醒指令。

[MIT License](LICENSE)。本项目为独立社区工具，与 Apple、小米、OrbStack、Home Assistant 或 Homebridge 官方无隶属关系。
