# 花里实乃理 · macOS 桌宠

实乃理在像素书桌前陪你学习。空闲时她会翻书、喝茶，番茄钟开始专注后，她会收起书本，换成纸笔。界面和字幕为简体中文，日语配音可离线播放。

**支持 macOS 13 及以上，兼容 Apple 芯片与 Intel 芯片。**

**[下载最新版](https://github.com/MuXinCG2004/minori-desk/releases/latest/download/Minori-macOS.zip)** · [版本记录](https://github.com/MuXinCG2004/minori-desk/releases) · [功能预览](#书桌上的工具) · [源码构建](#从源码构建)

<p align="center">
  <img src="docs/images/desk-pet.png" alt="实乃理在像素书桌前翻书" width="305">
  <img src="docs/images/tools-panel.png" alt="包含番茄钟、待办、GPU 监控、参考图和保持唤醒的中文书桌面板" width="280">
</p>

## 安装与打开

1. 登录有私有仓库访问权限的 GitHub 账号，下载并解压 `Minori-macOS.zip`，把 `花里实乃理.app` 拖入访达的「应用程序」。升级时先退出旧版，再替换「应用程序」里的副本。
2. 在「应用程序」中打开桌宠，运行后它会出现在程序坞。点击程序坞图标可切换到桌宠，应用菜单里的「关于花里实乃理」可查看版本。如果想以后从程序坞启动，可右键图标，选择「选项 → 在程序坞中保留」。
3. 点击桌沿的「…」或菜单栏的花朵打开功能板。拖动桌宠可更换位置，齿轮菜单可调整尺寸、声音与自动喝茶。点击喇叭可一键静音，字幕和计时照常运行。

找不到桌宠时，右键菜单栏的花朵并选择「召回实乃理」，她会回到鼠标所在屏幕的右下角。

如果首次启动出现开发者验证提醒，确认 ZIP 来自本仓库的 Releases 后，再按 Apple 对应提示操作。[Apple 的打开应用说明](https://support.apple.com/zh-cn/102445)

## 书桌上的工具

<table>
  <tr>
    <th>番茄钟</th>
    <th>待办</th>
    <th>GPU 监控</th>
  </tr>
  <tr>
    <td><img src="docs/images/pomodoro.png" alt="番茄钟的专注时间表盘与轮数设置" width="245"></td>
    <td><img src="docs/images/todo.png" alt="桌宠内的待办列表与优先级" width="245"></td>
    <td><img src="docs/images/gpu.png" alt="GPU 监控的示例服务器、利用率、显存和温度" width="245"></td>
  </tr>
</table>

- **番茄钟**可拨动表盘设置专注时长和休息时长，再选择轮数。计时期间可暂停、继续、跳过或结束。日语配音和专注环境音可独立开关，完成的专注记录可在书桌设置中查看。
- **待办**支持新增、完成、撤销完成，并可直接修改标题、优先级和截止时间。首次打开会尝试复制旧版 Mac Widget Library 的待办，之后独立保存在桌宠内。
- **GPU 监控**通过 SSH 运行远端的 `nvidia-smi`，展示利用率、显存、温度和采集时间。打开监控页面会立即采集，之后每分钟更新，也可手动刷新。离开页面后停止采集。
- **参考图**将选中的屏幕区域显示在悬浮窗口里，可重新打开最近一张。仅在主动截图时申请屏幕录制权限。
- **保持唤醒**可防止 Mac 闲置时自动熄屏，退出桌宠后解除。

### 配置 GPU 监控

1. 在「GPU 监控 → 设置」添加服务器，填写名称和 SSH 地址。可填写主机、`用户@主机` 或本机 SSH 别名，也支持自定义端口和逗号分隔的跳板链。
2. 使用本机 SSH 密钥或代理即可连接。需要密码时，可将密码保存在 macOS 钥匙串。只有确认各跳板使用同一密码时，才开启「跳板共用此密码」。
3. 如果首次连接提示等待确认主机密钥，请先核对服务器指纹，在终端中通过 SSH 确认后再回到面板刷新。认证失败或采集出错时，展开服务器卡片可查看状态与上次采集时间，超时样本会标为过期。

待办和 GPU 监控可以独立使用。若本机有可导入的旧服务器列表，首次打开会尝试导入。旧集群须在设置里核对跳板与登录方式，再保存并采集。

## 本地数据与权限

| 数据 | 存放位置 |
| --- | --- |
| 待办 | `~/Library/Application Support/local.hanasato.minori.pet/Todo/` |
| 最近一张参考图 | `~/Library/Application Support/local.hanasato.minori.pet/Reference/latest.png` |
| 专注记录、服务器配置与显示选项 | macOS 本机应用偏好设置 |
| 已保存的 SSH 密码 | macOS 钥匙串 |

番茄钟、待办、动画、配音和环境音均可离线使用。GPU 监控只连接已配置的 SSH 服务器。参考图如需补授权，可在 macOS 的「隐私与安全性」中开启屏幕录制。

## 从源码构建

在装有 Xcode 命令行工具的 Mac 上，进入仓库根目录，按顺序构建、检查并启动应用。

```bash
./Scripts/build.sh
./Scripts/verify-package.sh dist/Minori-macOS.zip
open "dist/花里实乃理.app"
```

脚本生成包含两种芯片架构的应用、`dist/Minori-macOS.zip` 和 `dist/Previews/` 下的预览图。[贡献指南](CONTRIBUTING.md) · [发布指南](docs/RELEASING.md)

## 反馈与致谢

提交问题时请附上桌宠版本、macOS 版本和复现步骤。涉及 GPU 监控时，请在截图或日志里隐去真实服务器地址、用户名和凭据。[提交问题或功能建议](https://github.com/MuXinCG2004/minori-desk/issues/new/choose)

花里实乃理是《世界计划》中的角色。本项目为非官方同人作品，待办存储改编自 Mac Widget Library。[角色官方介绍](https://pjsekai.sega.jp/character/unite02/minori/index.html)
