# OllamaKeeper

macOS 状态栏应用，用于管理 Ollama 模型的内存常驻状态。

## 功能

- 状态栏显示 Ollama 运行状态（不同图标区分：空闲 / 运行中 / 常驻中）
- 查看当前已加载的模型及显存占用
- 一键设置模型常驻内存（keep_alive: -1）或从内存卸载
- 支持批量操作：全部常驻 / 全部卸载
- 内置 Shell 脚本，可通过菜单直接调用
- 支持自定义 Ollama 服务器地址（可管理远程机器）
- 开机自动启动（通过 LaunchAgent 实现）
- 每 10 秒自动刷新状态

## 编译安装

1. 用 Xcode 打开 `OllamaKeeper.xcodeproj`
2. 点击 ▶️ 运行（Cmd+R）确认编译通过
3. 菜单 Product → Archive → Distribute App → Copy App，导出 `.app` 文件
4. 将 `OllamaKeeper.app` 拖入 `/Applications` 目录

> **重要**：请先将 .app 拷贝到 `/Applications` 后再勾选「开机自动启动」，否则开机启动路径会指向 Xcode 的 build 目录。

## Shell 脚本

项目内置两个脚本，也可单独在终端使用：

```bash
# 设置模型常驻内存
./ollama_keep.sh [模型名] [服务器地址]
# 例: ./ollama_keep.sh qwen2.5 http://localhost:11434

# 卸载模型释放内存
./ollama_unkeep.sh [模型名] [服务器地址]
```

## 系统要求

- macOS 13.0+
- Xcode 15.0+（编译）
- Ollama 已安装并运行
