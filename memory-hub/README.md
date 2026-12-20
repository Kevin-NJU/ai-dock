# Memory Hub

Memory Hub在本机汇总Antigravity、Codex和Qoder的会话、项目进展与交接单。内置的`./bridge`提供会话读取、共享记忆和MCP服务。

## 启动

需要Node.js 24.2+及内置的`node:sqlite`（与根目录要求一致）。双击本目录的`open-memory-hub.vbs`打开侧边栏，或在AI Dock根目录运行以下命令，再访问<http://127.0.0.1:47891>。

```powershell
node memory-hub\server.mjs
```

服务仅监听本机。命令行可用`--port`或`AMH_PORT`指定端口，VBS使用47891。

## 交接与派发

从时间线选择会话并生成交接单，或直接打开项目记录。派发面板优先从正文或摘要提取工作目录，缺省时使用`AMH_DEFAULT_CWD`或用户主目录。

核对目录、敏感信息和允许修改的文件，再派给已安装并登录的Codex或Qoder CLI。可在「派发」查看输出或终止任务。终止后保留已写入的文件。使用桌面应用时，点击「复制并唤醒」，在目标窗口粘贴并确认发送。

## 本地文件

以下路径均相对于本目录。

- `..\data\apps.ini`提供桌面应用启动命令。
- `..\data\quota-cache.ini`提供额度数据，可用`AMH_QUOTA_FILE`指定路径。
- `..\data\memory-cache.ini`保存供副岛显示的记忆和派发状态，可用`AMH_CACHE_FILE`指定路径。

## 自测

在AI Dock根目录执行。

```powershell
node memory-hub\test.mjs
node memory-hub\server.mjs --selftest
node memory-hub\bridge\test.mjs
```
