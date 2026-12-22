# 钛医院 TiDoctor

一款面向中文用户的 Mac 电脑管家。当前为本机试用版，使用 SwiftUI 和 AppKit 构建。

## 本地试用

在安装了 Swift 5.10 和 macOS 14.4 SDK 的 Intel Mac 上验证。应用最低系统版本设为 macOS 14。构建脚本使用本机临时签名。

```sh
cd app/native
bash build.sh
codesign --verify --strict ../钛医院.app
../钛医院.app/Contents/MacOS/Tai --preview --history-preview
open ../钛医院.app
```

- 「一键把脉」读取 CPU、内存和系统盘可用空间。「系统监控」显示历史曲线和告警。
- 「哪些文件能清理？」按需扫描下载、用户缓存、Xcode DerivedData 和用户日志。系统可能询问下载目录访问权限。可取消，拒绝授权时显示部分结果。目录占用仅供排查，不能据此推断删除后的实际收益。
- 「问诊记录」支持重启后继续对话和清空全部记录。文字以明文 JSON 保存在 ~/Library/Application Support/TaiYiYuan/Consultations/，不保存附件文件。监控采样单独存放在 Monitor/。
- 启动时默认使用本地规则，可在发送按钮旁选择 Qwen4-Max。两种模式均不执行文件清理。附件仅在本机预览。

## Qwen4-Max 自用配置

在项目根目录的 source/ 中保留一份百炼北京工作空间导出的 `钛医院-apiKey-*.csv`，包含 apiKey、openAiCompatible 两行。开发版通过应用相对路径读取，不将密钥打包。独立移动应用后仍可本地诊断。请勿提交或分发 CSV。

手动选用云端后，发送本次问题和模型请求的系统指标或目录占用汇总。每次最多两次 API 请求，不传附件、文件名或历史对话。常见路径和凭据有基础过滤，无法保证识别所有隐私信息。原始问诊文本仍会保存在本机。常驻采样和一键把脉不调用模型。

## 验证

在 app/native 下运行应用可执行文件并附加以下参数。预览使用隔离数据，不会读写正式问诊历史。

| 参数 | 用途 |
| --- | --- |
| `--preview` | 界面截图、范围限制、首轮把脉、历史读写、损坏保护、链接去重和超时测试 |
| `--test-qwen` | 使用虚构磁盘数据测试真实百炼接口，会产生 Token 用量 |
| `--preview --small --cloud-preview` | 云端提示窄窗预览，不调用模型 |
| `--preview --small` | 最小窗口 |
| `--preview --history-preview` | 多轮问诊归组和恢复 |
| `--preview --monitor-preview` | 临时采样、重载、告警和复制 |
| `--disk-report` | 在终端输出本机目录汇总，不写入问诊历史 |
| `--test-live-scan` | 真机异步扫描、取消及切换问诊测试，使用临时历史 |

[GitHub 仓库](https://github.com/coldfall/tidoctor) · 规划官网域名 `tidoctor.com`
