import SwiftUI

struct ZeppSyncView: View {
    @ObservedObject private var link = ZeppLink.shared
    @Environment(\.scenePhase) private var phase

    var body: some View {
        List {
            Section {
                Label(link.status, systemImage: "antenna.radiowaves.left.and.right")
                    .foregroundStyle(link.active ? Color.teal : .secondary)
                if link.paired {
                    Toggle("自动同步", isOn: Binding(get: { link.automatic }, set: { link.enable($0) }))
                    Button("解除配对", role: .destructive) { link.forget() }
                }
                if let code = link.code, !link.approved || link.status == "请在手表上确认同步" {
                    Text(String(code)).font(.largeTitle.bold().monospacedDigit()).tracking(4)
                    if !link.approved {
                        Button("数字一致，允许同步") { link.confirm() }
                    }
                }
                if !link.paired && link.active {
                    Button("停止同步", role: .destructive) { link.stop() }
                } else if !link.paired {
                    Button("开启蓝牙同步") { link.start() }.accessibilityIdentifier("startZepp")
                }
            } header: { Text("华米 · 蓝牙直连测试版") }
            Section("首次配对") {
                Text("1. 在此开启同步，保持手机和手表的 CampusCare 都在前台。")
                Text("2. 手表首页向左两次，在「手机同步」点连接。如果系统提示配对，请核实设备。")
                Text("3. 两端数字相同才确认。先在手机允许，再点手表确认。数字不符请停止。")
            }
            Section("本次共享") {
                Text("手表发送饮水变更及步数、心率、血氧、睡眠、压力、消耗和距离。手机返回今日汇总步数、杯数与五项目标。")
                Text("首次确认后自动记住设备。手表打开 CampusCare 时会尝试重连，若找不到手机请将手机应用切回前台。更换设备前先解除配对。")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("华米手表同步")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { if !link.paired { link.stop() } }
        .onChange(of: phase) { if phase == .background && !link.paired { link.stop() } }
    }
}
