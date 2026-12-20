# AI Dock

AI Dock是Windows多AI悬浮条。点击图标可切换窗口或启动应用，悬浮条显示Codex、Antigravity和Qoder CN的额度与上下文占用。

版本变化见[CHANGELOG.md](CHANGELOG.md)。

## 运行环境

要求Windows 10/11、AutoHotkey v2与Node.js 24.2+。Memory Hub使用内置的`node:sqlite`，外部npm依赖为零。请将`node.exe`加入PATH。

## 目录结构

| 目录 | 内容 |
|---|---|
| `ai-dock.ahk` | 唯一入口，含`--selftest`与`--preview-*`开发入口 |
| `src/` | 设置界面、配额面板、面板扩展与无头自测 |
| `scripts/` | 额度与上下文采集器、Codex CLI路由、后台子进程守卫 |
| `native/` | 玻璃圆环着色器源码`quota-glass.cpp`、构建脚本`build.cmd`与产物`quota-glass.dll` |
| `config/` | `apps.example.ini`与`settings.example.ini`模板 |
| `data/` | 本机配置、窗口状态与采集缓存，全部不入库 |
| `assets/icons/` | 随程序分发的图标 |
| `memory-hub/` | Memory Hub服务与`agent-bridge` |

## 快速上手

在项目根目录打开PowerShell，复制缺少的配置文件。

```powershell
if (!(Test-Path .\data\apps.ini)) { Copy-Item .\config\apps.example.ini .\data\apps.ini }
if (!(Test-Path .\data\settings.ini)) { Copy-Item .\config\settings.example.ini .\data\settings.ini }
```

用UTF-8编辑`data\apps.ini`，将`<YourUsername>`替换为本机用户名。用`[Apps]`下的`order`排列应用，核对各应用的`match_exes`、`title_contains`和`launch`。含空格的启动路径需保留双引号。

双击`ai-dock.ahk`运行。点击Memory Island或按`Ctrl+Alt+M`打开[Memory Hub](http://127.0.0.1:47891)。也可单独运行`memory-hub\open-memory-hub.vbs`。派发前请安装并登录对应CLI，核对任务范围和工作目录。

## 原生模块

`native\quota-glass.dll`是可选加速模块，缺失时自动退回GDI+绘制。需要Visual Studio Build Tools时在项目根目录执行：

```powershell
cmd /c native\build.cmd
```

## 可选MCP配置

在支持stdio的MCP客户端中添加以下配置。将`<ai-dock目录>`替换为项目绝对路径，JSON中的反斜杠需写成`\\`。

```json
{
  "mcpServers": {
    "agent-bridge": {
      "command": "node",
      "args": ["<ai-dock目录>\\memory-hub\\bridge\\mcp-server.mjs"]
    }
  }
}
```

可按需设置环境变量。

- `AMH_DEFAULT_CWD`指定默认派发目录，默认为用户主目录。
- `AMH_NPM_MODULES`指定全局npm模块目录，默认为`%APPDATA%\npm\node_modules`。
- `AGENT_BRIDGE_MEMORY_DIR`指定共享记忆目录，默认为`%USERPROFILE%\.agents\memory`。请让Memory Hub和MCP客户端使用同一目录。
- `AMH_LOG_FILE`指定Memory Hub日志路径，默认为`data\memory-hub.log`。

## 自测

在项目根目录执行。首条命令使用PATH中的AutoHotkey v2解释器。

```powershell
AutoHotkey64.exe .\ai-dock.ahk --selftest
npm test
```

`npm test`依次运行Memory Hub、`agent-bridge`、Codex路由和两个采集器的自测。`--selftest`优先读取本机`data\apps.ini`，缺少时回退到`config\apps.example.ini`；套件按示例的7个应用及其顺序断言，本机增删或重排应用会让它失败，此时把`data\apps.ini`临时改名再跑。

无头基准：`--selftest --bench`输出临时探针，`--bench-dock <报告文件>`写入帧耗时报告后退出，两者都不碰桌面。`--bench-interaction <帧日志>`把Dock的全部窗口停在屏幕外，按脚本走一遍展开、放大、弹窗和设置页，逐帧写入耗时，`.steps`附步骤时间线；`--bench-backdrop <报告文件>`核对背景图绘制与原裁剪画法逐像素一致并比较耗时。`native\quota-glass.dll`由`native\build.cmd`从`quota-glass.cpp`重建，需要Visual Studio 2022 BuildTools。

## 隐私

仅分享脱敏后的示例配置。个人启动路径、窗口状态和采集结果保存在本机INI文件中。正常查询Antigravity额度时，采集器会更新本机CLI的`last_check.timestamp`时间戳，推迟自动更新检查。
