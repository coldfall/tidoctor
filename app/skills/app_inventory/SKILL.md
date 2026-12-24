---
name: app_inventory
description: 只读查询已安装应用及 Spotlight 时间线索。
---

# 已安装应用与时间线索

## 模式

安全模式：仅读取应用元数据，不修改或删除文件。

## 能力与边界

- 查询 `/Applications` 和当前用户 `~/Applications` 顶层 `.app` 的显示名、Bundle ID、版本、路径和 Spotlight `kMDItemDateAdded`。
- Spotlight 加入日期表示索引记录的加入时间线索，不能保证等于首次安装时间；应用移动、恢复、迁移或索引重建都可能影响它。
- Spotlight 未提供日期时，明确说明当前无可用记录。不得把 Finder“显示简介”的创建日期称为安装时间，也不得编造安装时间或安装来源。
- 系统应用目录不纳入此工具。若目标应用不在结果中，说明扫描范围。
