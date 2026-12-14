# AI Dock

AI Dock是Windows多AI悬浮条。点击图标可切换到已有窗口，找不到匹配窗口时会执行应用的启动命令。悬浮条还可显示Codex、Antigravity和Qoder CN的剩余额度与上下文占用。

## 运行环境

- Windows 10/11
- AutoHotkey v2
- Node.js，需能在PowerShell中运行`node --version`

两个采集器只使用Node.js内置模块。额度查询依赖对应应用的命令行工具和登录状态，上下文统计读取当前用户的本地会话记录。

## 快速上手

1. 在项目目录打开PowerShell。首次使用时运行以下命令，保留已有配置。

   ```powershell
   if (!(Test-Path .\apps.ini)) { Copy-Item .\apps.example.ini .\apps.ini }
   if (!(Test-Path .\settings.ini)) { Copy-Item .\settings.example.ini .\settings.ini }
   ```

2. 用UTF-8编码编辑`apps.ini`。将含`<YourUsername>`的路径换成本机实际路径。启动时不会展开`%LOCALAPPDATA%`等环境变量。含空格的可执行文件路径请保留双引号。
3. 在`[Apps]`的`order`中按显示顺序列出要使用的应用，用英文逗号分隔。每个名称对应一个同名配置节。`match_exes`指定进程名，`title_contains`可进一步限定窗口标题，`launch`指定启动命令。
4. 双击`ai-dock.ahk`运行。点击图标验证窗口切换。可在设置中调整停靠位置、放大效果和刷新间隔。

## 采集器自测

在项目目录运行以下命令。

```powershell
node .\quota-collector.cjs --selftest
node .\context-collector.cjs --selftest
```

成功时分别输出`PASS quota collector selftest`和`PASS context collector selftest`。自测使用模拟数据，实际额度和上下文显示还取决于本机客户端配置。

## 隐私

仅分享脱敏后的示例配置。个人启动路径、窗口状态和采集结果保存在本机INI文件中。正常查询Antigravity额度时，采集器会更新本机CLI的`last_check.timestamp`时间戳，推迟自动更新检查。
