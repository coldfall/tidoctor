---
name: backup_status
---

# Time Machine 备份

## 何时调用

用户询问Time Machine 备份时调用 `backup_status`。

## 返回及回答

区分未读取、未运行与备份失败。当前检查不验证备份完整性。

## 权限

仅只读，不执行修改。
