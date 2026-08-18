import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var appModel: AppModel

    var body: some View {
        Form {
            Section("Xcode") {
                if let xcode = appModel.currentXcode {
                    LabeledContent("应用", value: xcode.displayName)
                    LabeledContent("版本", value: xcode.versionDescription)
                    LabeledContent("位置") {
                        Text(xcode.url.path)
                            .lineLimit(2)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                } else {
                    Label("未检测到可用的 Xcode", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }

                Button {
                    Task { await appModel.chooseXcodeApplication() }
                } label: {
                    Label("选择 Xcode…", systemImage: "app.badge.checkmark")
                }
            }

            Section("隐私") {
                Text("任务和路径只保存在本机。应用不会执行构建命令、控制 Xcode 界面或上传数据。")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding(8)
        .frame(width: 560, height: 320)
        .navigationTitle("设置")
    }
}
