import Foundation

struct MacDiagnostics:DiagnosticSource {
    let status:String
    let trend:String?
    let platform="macOS"
    let guidance="传统登录项不等于全部后台项目，不要凭空断言权限不足。具体名称由客户端在回答下方单独显示。避免声称系统设置能列出所有启动项。"
    let capabilities:[Diagnostic:String]=[
        .system:"读取本机当前 CPU、内存占用和系统盘剩余空间。一键把脉使用此工具。",
        .disk:"需要定位存储占用或评估清理时，扫描四类目录并统计磁盘容量。",
        .history:"查询最近七个有采样的往日 CPU、内存和磁盘每日汇总。",
        .startup:"检查本机开机启动、登录时打开的应用、LaunchAgents、LaunchDaemons 和当前用户已加载的服务。名称仅展示在本地。",
        .processes:"查看当前 CPU 和常驻内存最高的进程。卡顿、CPU 或内存占用高、具体哪个程序耗资源时使用。",
        .memory:"查看系统内存压力参考指标、压缩及交换空间，判断高内存占用是否造成压力。",
        .io:"对磁盘读写速率进行短时只读采样，排查磁盘负载。",
        .network:"核对系统当前活动网络接口和连通性状态，不进行外部探测。",
        .battery:"读取电池当前电量、供电来源、充电状态、循环次数和健康信息。",
        .crashes:"检查用户近期的应用崩溃报告摘要，适用于闪退、崩溃、意外退出问题。"
    ]

    func read(_ tool:Diagnostic) async throws -> DiagnosticResult {
        try Task.checkCancellation()
        switch tool {
        case .startup:
            let report=StartupReport.read()
            return DiagnosticResult(summary:report.summary,localDetails:report.names)
        case .processes:return MacHealth.processes()
        case .memory:return MacHealth.memory()
        case .io:return MacHealth.diskIO()
        case .network:return MacHealth.network()
        case .battery:return MacHealth.battery()
        case .crashes:return MacHealth.crashes()
        case .system:return DiagnosticResult(summary:status)
        case .history:return DiagnosticResult(summary:trend.flatMap{$0.isEmpty ? nil:$0} ?? "没有可用的历史采样汇总")
        case .disk:
            let report=DiskReport.scan()
            return DiagnosticResult(summary:report.summary.components(separatedBy:"\n\n")[0]+"\nAPFS 共享块可能重复，不能估算释放量。")
        }
    }
}
