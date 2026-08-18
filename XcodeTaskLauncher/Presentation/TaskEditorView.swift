import SwiftUI

struct TaskEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var appModel: AppModel
    @StateObject private var model: TaskEditorModel
    @State private var isSaving = false

    init(model: TaskEditorModel) {
        _model = StateObject(wrappedValue: model)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(model.title)
                    .font(.title3.weight(.semibold))
                Spacer()
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 16)

            Divider()

            Form {
                Section("任务") {
                    TextField("任务名称", text: $model.name)
                        .accessibilityLabel("任务名称")

                    VStack(alignment: .leading, spacing: 5) {
                        TextEditor(text: $model.note)
                            .frame(minHeight: 70, maxHeight: 100)
                            .overlay {
                                RoundedRectangle(cornerRadius: 5)
                                    .stroke(.separator, lineWidth: 1)
                            }
                            .accessibilityLabel("备注")
                        Text("\(model.note.count)/500")
                            .font(.caption)
                            .foregroundStyle(model.note.count > 500 ? .red : .secondary)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }

                    Toggle("收藏任务", isOn: $model.isFavorite)
                }

                Section("项目") {
                    LabeledContent("项目目录") {
                        HStack(spacing: 8) {
                            Text(model.projectRootDisplayPath.isEmpty
                                 ? "尚未选择"
                                 : model.projectRootDisplayPath)
                                .foregroundStyle(
                                    model.projectRootDisplayPath.isEmpty ? .secondary : .primary
                                )
                                .lineLimit(2)
                                .truncationMode(.middle)

                            Button("选择…") {
                                model.chooseProjectDirectory()
                            }
                        }
                    }

                    projectSelection

                    HStack {
                        Button {
                            model.rescan()
                        } label: {
                            Label("重新扫描", systemImage: "arrow.clockwise")
                        }
                        .disabled(model.projectRootDisplayPath.isEmpty || model.scanState == .scanning)

                        Button {
                            model.chooseProjectManually()
                        } label: {
                            Label("手动选择工程", systemImage: "doc.badge.plus")
                        }
                        .disabled(model.projectRootDisplayPath.isEmpty)
                    }
                }

                if let message = model.validationMessage {
                    Section {
                        Label(message, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                Button("取消", role: .cancel) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button {
                    save()
                } label: {
                    if isSaving {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Text("保存")
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!model.canSave || isSaving)
            }
            .padding(16)
        }
        .frame(width: 660, height: 590)
    }

    @ViewBuilder
    private var projectSelection: some View {
        switch model.scanState {
        case .idle:
            LabeledContent("Xcode 工程") {
                Text("选择项目目录后自动扫描")
                    .foregroundStyle(.secondary)
            }
        case .scanning:
            LabeledContent("Xcode 工程") {
                HStack(spacing: 7) {
                    ProgressView()
                        .controlSize(.small)
                    Text("正在扫描…")
                        .foregroundStyle(.secondary)
                }
            }
        case .empty:
            LabeledContent("Xcode 工程") {
                Text("无 · Finder 文件夹任务")
                    .foregroundStyle(.secondary)
            }
        case let .failed(message):
            LabeledContent("Xcode 工程") {
                Text(message)
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            }
        case .results:
            Picker("Xcode 工程", selection: $model.selectedRelativePath) {
                Text("请选择工程").tag(Optional<String>.none)
                ForEach(model.candidates) { candidate in
                    Text("\(candidate.relativePath) · \(candidate.kind.displayName)")
                        .tag(Optional(candidate.relativePath))
                }
            }

            if model.shouldRequireExplicitProjectChoice {
                Text("发现多个工程，请确认要打开的文件。Workspace 已优先排列。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func save() {
        do {
            let task = try model.makeTask()
            isSaving = true
            Task {
                let didSave = await appModel.saveTask(task)
                isSaving = false
                if didSave {
                    dismiss()
                }
            }
        } catch let error as LauncherError {
            model.setValidationError(error)
        } catch {
            model.setValidationError(.invalidProjectContainer)
        }
    }
}
