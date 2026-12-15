# AI Dock

AI Dock是Windows多AI悬浮条。点击图标可切换窗口或启动应用，悬浮条显示Codex、Antigravity和Qoder CN的额度与上下文占用。

## v1.1.0新增功能

- 独立的Memory Island副岛可打开Memory Hub。黑曜石液态玻璃侧边栏将跨Agent会话、项目进展和交接单汇入同一条时间线。
- 从会话生成交接单，核对工作目录后即可一键派发给Codex或Qoder。内置的`agent-bridge`可通过MCP共享记忆。
- 优化主副窗的展开与收起顺序，支持调整玻璃深度、边框辉光和流光强度。

## 运行环境

要求Windows 10/11、AutoHotkey v2与Node.js 22.5+。Memory Hub使用内置的`node:sqlite`，外部npm依赖为零。请将`node.exe`加入PATH。使用早期Node.js 22版本时可能需要`--experimental-sqlite`。

## 快速上手

在项目根目录打开PowerShell，复制缺少的配置文件。

```powershell
if (!(Test-Path .\apps.ini)) { Copy-Item .\apps.example.ini .\apps.ini }
if (!(Test-Path .\settings.ini)) { Copy-Item .\settings.example.ini .\settings.ini }
```

用UTF-8编辑`apps.ini`，将`<YourUsername>`替换为本机用户名。用`[Apps]`下的`order`排列应用，核对各应用的`match_exes`、`title_contains`和`launch`。含空格的启动路径需保留双引号。

双击`ai-dock.ahk`运行。点击Memory Island或按`Ctrl+Alt+M`打开[Memory Hub](http://127.0.0.1:47891)。也可单独运行`memory-hub\open-memory-hub.vbs`。派发前请安装并登录对应CLI，核对任务范围和工作目录。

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

## 自测

在项目根目录执行。首条命令使用PATH中的AutoHotkey v2解释器。

```powershell
AutoHotkey64.exe .\ai-dock.ahk --selftest
node .\quota-collector.cjs --selftest
node .\context-collector.cjs --selftest
node .\memory-hub\test.mjs
node .\memory-hub\server.mjs --selftest
node .\memory-hub\bridge\test.mjs
```

## 隐私

仅分享脱敏后的示例配置。个人启动路径、窗口状态和采集结果保存在本机INI文件中。正常查询Antigravity额度时，采集器会更新本机CLI的`last_check.timestamp`时间戳，推迟自动更新检查。
