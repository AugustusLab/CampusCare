import SwiftUI
import UniformTypeIdentifiers
import WatchConnectivity

private struct ArchiveExport: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var bytes: Data
    init(bytes: Data) { self.bytes = bytes }
    init(configuration: ReadConfiguration) throws { bytes = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents:bytes) }
}

struct PrivacyCenter: View {
    @ObservedObject var model: HealthDataModel
    var body: some View {
        List {
            Section {
                NavigationLink { BackupCenter(model:model) } label: {
                    Label("备份管理",systemImage:"externaldrive.badge.checkmark")
                }.accessibilityIdentifier("backupCenter")
                NavigationLink { WatchSourcesView(model:model) } label: {
                    Label("设备管理",systemImage:"applewatch")
                }
                NavigationLink { ZeppSyncView() } label: {
                    Label("华米自动同步",systemImage:"arrow.triangle.2.circlepath")
                }
            } footer: {
                Text("健康日历与统计在本机计算。备份不会自动上传。导出文件包含健康记录，请妥善保存。")
            }
        }.navigationTitle("数据与隐私")
    }
}

struct BackupCenter: View {
    @ObservedObject var model: HealthDataModel
    @ObservedObject private var radio = ZeppLink.shared
    @EnvironmentObject var reader: StepReader
    @State private var days = 30
    @State private var notice = ""
    @State private var action: String?
    @State private var target: URL?
    @State private var file: ArchiveExport?
    @State private var exporting = false
    private func size(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount:n,countStyle:.file) }
    private func storageSummary(for report: DeviceReport) -> String {
        let used = report.bytes.map { size(Int64($0)) } ?? "未知"
        let free: String
        if let bytes = report.free, bytes >= 0 {
            free = size(bytes)
        } else {
            free = "设备未提供"
        }
        return "记录约 \(used) · 空闲 \(free)"
    }

    private func perform() {
        do {
            switch action {
            case "恢复备份":
                if let target { try model.restoreCopy(target); reader.reset(); WaterConnection.shared.publishWater(); notice = "已恢复备份" }
            case "删除备份":
                if let target { try model.deleteCopy(target); notice = "备份已删除" }
            case "清除本机健康记录及全部备份":
                try model.eraseLocal()
                reader.reset()
                radio.forget()
                WaterConnection.shared.publishWater()
                notice = "本机健康记录已清除"
            case "导出健康记录":
                file = ArchiveExport(bytes:try model.exportJSON()); exporting = true
            case "更改手表保留期限":
                guard model.setRetention(days) else { throw ArchiveError.storage }
                WaterConnection.shared.publishWater()
                notice = "已保存，手表下次连接时应用"
            default: break
            }
        } catch { notice = error.localizedDescription }
        target = nil
    }
    var body: some View {
        List {
            if !notice.isEmpty { Text(notice).foregroundStyle(.secondary) }
            Section("本机存储") {
                if model.lowSpace { Label("空间不足，请释放空间后同步",systemImage:"exclamationmark.triangle").foregroundStyle(.orange) }
                LabeledContent("记录及备份",value:size(model.used))
                LabeledContent("可用空间",value:model.available.map(size) ?? "未知")
                LabeledContent("最近保存",value:model.lastReceipt?.formatted() ?? "暂无手表回执")
                LabeledContent("已同步记录",value:"\(model.archive.receipts.count)")
                LabeledContent("待同步 · 上次上报",value:model.archive.devices.isEmpty ? "未知" : "\(model.pendingReported)")
                Button("立即同步") {
                    WaterConnection.shared.publishWater()
                    radio.resume()
                    notice = "已请求连接，请打开手表端 CampusCare"
                }
            }
            Section {
                LabeledContent("Apple Watch",value:model.plan.appleConnected ? (WCSession.default.isReachable ? "在线" : "已配对 · 等待连接") : "未配对")
                LabeledContent("华米",value:radio.status)
                ForEach(model.archive.devices.keys.sorted(),id:\.self) { id in
                    if let report = model.archive.devices[id] {
                        VStack(alignment:.leading,spacing:5) {
                            Text((report.source == "apple" ? "Apple Watch" : "Amazfit") + " · " + id.prefix(6)).bold()
                            Text("上报于 \(report.lastContact.formatted()) · 待传 \(report.pending) 条")
                            Text("已接收 \(model.archive.receipts.values.filter { $0.device == id }.count) 条")
                            Text(storageSummary(for: report))
                        }.font(.footnote)
                    }
                }
            } header: { Text("设备") } footer: { Text("离线时无法获知新记录数。断线后数字可能滞后。") }
            Section {
                Picker("保留期限",selection:$days) {
                    ForEach([7,30,90,180,365],id:\.self) { Text("\($0) 天").tag($0) }
                    if ![7,30,90,180,365].contains(days) { Text("自定义 \(days) 天").tag(days) }
                }
                Stepper("自定义 \(days) 天",value:$days,in:1...365)
                Button("应用到手表") { action = "更改手表保留期限" }.disabled(days == model.archive.retention)
            } header: { Text("手表备份") } footer: {
                Text("每条记录从手机首次保存该版本起计时。缩短期限可能清理已到期的手表记录。未同步记录和手机历史不自动删除。")
            }
            Section("本机备份 · \(model.copies.count)") {
                Button("立即备份",systemImage:"externaldrive.badge.plus") {
                    do { try model.manualCopy(); notice = "已完成本机备份并校验" }
                    catch { notice = error.localizedDescription }
                }.accessibilityIdentifier("makeCopy")
                ForEach(model.copies,id:\.self) { url in
                    Menu {
                        Button("恢复备份") { target = url; action = "恢复备份" }
                        Button("删除备份",role:.destructive) { target = url; action = "删除备份" }
                    } label: {
                        let stamp = Double(url.lastPathComponent.prefix(10)) ?? 0
                        Label(Date(timeIntervalSince1970:stamp).formatted(date:.abbreviated,time:.standard),systemImage:"clock.arrow.circlepath")
                    }
                }
            }
            Section {
                Button("导出健康记录") { action = "导出健康记录" }
                Button("清除本机健康记录及全部备份",role:.destructive) { action = "清除本机健康记录及全部备份" }
            } footer: { Text("仅管理此 App 的本地记录。不会更改 Apple 健康、手表原始记录或已经导出的文件。") }
        }
        .navigationTitle("备份管理")
        .onAppear { days = model.archive.retention }
        .onChange(of:model.archive.retention) { days = model.archive.retention }
        .alert(action ?? "",isPresented:Binding(get:{action != nil},set:{if !$0 { action = nil }})) {
            Button("取消",role:.cancel) {}
            Button("确认",role:.destructive) { perform() }
        } message: {
            Text(action == "恢复备份" ? "当前记录会先另存，再恢复所选快照。手表回执会保留以防重复计数。" : action == "导出健康记录" ? "JSON 文件包含未加密的个人健康数据，请选择可信位置。" : "请确认操作。删除的数据无法撤销。")
        }
        .fileExporter(isPresented:$exporting,document:file,contentType:.json,defaultFilename:"CampusCare") { result in
            switch result { case .success: notice = "导出完成"; case .failure(let error): notice = error.localizedDescription }
            file = nil
        }
    }
}
