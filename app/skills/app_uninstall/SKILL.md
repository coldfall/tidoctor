---
name: app_uninstall
description: 对用户明确指定的应用执行受控卸载。
---

# 应用卸载与数据清理

## 模式

执行模式。应用识别和关联路径枚举在本机只读进行。模型不得发起删除；只有客户端在用户逐项选择并完成高风险确认后，才调用固定的 `uninstall_application` 动作。

## 范围

- 仅识别 `/Applications` 与当前用户 `~/Applications` 顶层的第三方 `.app`。
- 只按已读取的 Bundle ID 枚举用户 Library 中的精确候选：Application Support、Caches、Preferences、Saved Application State、HTTPStorages、WebKit 和 Containers。
- 不扫描或处理 Group Containers、系统应用、`/Library`、其他用户目录、模糊匹配路径或符号链接。
- Application Support 和 Containers 可能含项目、账号或其他用户文件，默认不选择。所有数据路径都必须由用户分别勾选。

## 授权与执行

先显示应用身份、安装路径、Bundle ID、数据候选完整路径及风险说明。用户先手动进入执行模式，再准确输入应用名称，并确认将应用移入废纸篓；关联数据保持未选中，除非用户逐项选择。执行前重新核对应用 Bundle ID、路径、运行状态和每个候选路径。应用正在运行、身份变化、越出白名单、符号链接或路径无法确认时停止。

应用先移入废纸篓。只有应用移动成功后，才分别将用户选中的数据项移入废纸篓。不得永久删除、递归扩大范围、跟随链接、使用通配符或调用 shell。部分失败时逐项报告成功与失败路径。完成后恢复安全模式；废纸篓清空前可由用户恢复。
