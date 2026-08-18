import SwiftUI

struct MainView: View {
    @EnvironmentObject private var appModel: AppModel
    @State private var editorRoute: TaskEditorRoute?
    @State private var deletionCandidate: LaunchTask?

    var body: some View {
        Group {
            switch appModel.loadState {
            case .idle, .loading:
                ProgressView("正在载入任务…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed:
                ContentUnavailableView(
                    "无法载入任务",
                    systemImage: "exclamationmark.triangle",
                    description: Text("请根据错误提示检查本地任务数据。")
                )
            case .loaded:
                launcherContent
            }
        }
        .task {
            await appModel.load()
        }
        .sheet(item: $editorRoute) { route in
            TaskEditorView(model: appModel.makeEditorModel(route: route))
                .environmentObject(appModel)
        }
        .confirmationDialog(
            "删除任务“\(deletionCandidate?.name ?? "")”？",
            isPresented: Binding(
                get: { deletionCandidate != nil },
                set: { if !$0 { deletionCandidate = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除任务", role: .destructive) {
                guard let id = deletionCandidate?.id else { return }
                deletionCandidate = nil
                Task { await appModel.deleteTask(id: id) }
            }
            Button("取消", role: .cancel) {
                deletionCandidate = nil
            }
        } message: {
            Text("只会删除启动器中的配置，不会删除本地文件夹或 Xcode 工程。")
        }
        .alert(item: $appModel.alert) { alert in
            Alert(
                title: Text(alert.title),
                message: Text(alert.message),
                dismissButton: .default(Text("好"))
            )
        }
    }

    private var launcherContent: some View {
        NavigationSplitView {
            taskSidebar
                .navigationSplitViewColumnWidth(min: 250, ideal: 290, max: 380)
        } detail: {
            if let task = appModel.selectedTask {
                TaskDetailView(
                    task: task,
                    pathStatus: appModel.pathStatuses[task.id] ?? .checking,
                    isOpening: appModel.openingTaskID == task.id,
                    xcodeApplication: appModel.currentXcode,
                    onOpen: {
                        Task { await appModel.openTask(id: task.id) }
                    },
                    onReveal: {
                        appModel.openTaskInFinder(id: task.id)
                    },
                    onEdit: {
                        editorRoute = TaskEditorRoute(kind: .edit(task.id))
                    },
                    onRelocate: {
                        editorRoute = TaskEditorRoute(kind: .relocate(task.id))
                    },
                    onToggleFavorite: {
                        Task { await appModel.toggleFavorite(id: task.id) }
                    },
                    onDelete: {
                        deletionCandidate = task
                    }
                )
                .id(task.id)
            } else if appModel.tasks.isEmpty {
                ContentUnavailableView {
                    Label("还没有任务", systemImage: "folder.badge.plus")
                } description: {
                    Text("添加一个本地文件夹或 Xcode 工程开始使用。")
                } actions: {
                    Button("新建任务") {
                        editorRoute = TaskEditorRoute(kind: .create)
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                ContentUnavailableView(
                    "选择一个任务",
                    systemImage: "sidebar.left",
                    description: Text("从左侧列表选择要打开的任务。")
                )
            }
        }
    }

    private var taskSidebar: some View {
        List(
            selection: Binding(
                get: { appModel.selectedTaskID },
                set: { appModel.selectTask($0) }
            )
        ) {
            if appModel.filteredTasks.isEmpty, !appModel.searchText.isEmpty {
                ContentUnavailableView.search(text: appModel.searchText)
                    .listRowSeparator(.hidden)
            } else {
                ForEach(appModel.filteredTasks) { task in
                    TaskRow(
                        task: task,
                        status: appModel.pathStatuses[task.id] ?? .checking
                    )
                    .tag(task.id)
                    .contextMenu {
                        if task.isFolderOnly {
                            Button {
                                appModel.openTaskInFinder(id: task.id)
                            } label: {
                                Label("在 Finder 中打开", systemImage: "folder")
                            }
                        } else {
                            Button {
                                Task { await appModel.openTask(id: task.id) }
                            } label: {
                                Label("用 Xcode 打开", systemImage: "arrow.up.forward.app")
                            }

                            Button {
                                appModel.openTaskInFinder(id: task.id)
                            } label: {
                                Label("在 Finder 中显示", systemImage: "folder")
                            }
                        }

                        Button {
                            Task { await appModel.toggleFavorite(id: task.id) }
                        } label: {
                            Label(
                                task.isFavorite ? "取消收藏" : "收藏",
                                systemImage: task.isFavorite ? "star.slash" : "star"
                            )
                        }

                        Divider()

                        Button(role: .destructive) {
                            deletionCandidate = task
                        } label: {
                            Label("删除任务", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .searchable(text: $appModel.searchText, prompt: "搜索任务")
        .navigationTitle("任务")
        .toolbar {
            ToolbarItemGroup {
                Button {
                    editorRoute = TaskEditorRoute(kind: .create)
                } label: {
                    Label("新建任务", systemImage: "plus")
                }
                .help("新建任务")

                SettingsLink {
                    Label("设置", systemImage: "gearshape")
                }
                .help("设置")
            }
        }
    }
}

private struct TaskRow: View {
    let task: LaunchTask
    let status: TaskPathStatus

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: taskIcon)
                .foregroundStyle(.secondary)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(task.name)
                        .lineLimit(1)
                    if task.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.caption2)
                            .foregroundStyle(.yellow)
                            .accessibilityLabel("已收藏")
                    }
                }
                Text(task.container?.relativePath ?? task.projectRootLastKnownPath)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Image(systemName: status.systemImage)
                .font(.caption)
                .foregroundStyle(statusColor)
                .help(status.label)
                .accessibilityLabel(status.label)
        }
        .padding(.vertical, 3)
    }

    private var taskIcon: String {
        switch task.container?.kind {
        case .workspace: "square.stack.3d.up"
        case .project: "hammer"
        case nil: "folder"
        }
    }

    private var statusColor: Color {
        switch status {
        case .valid: .green
        case .checking: .secondary
        default: .orange
        }
    }
}

private struct TaskDetailView: View {
    let task: LaunchTask
    let pathStatus: TaskPathStatus
    let isOpening: Bool
    let xcodeApplication: XcodeApplication?
    let onOpen: () -> Void
    let onReveal: () -> Void
    let onEdit: () -> Void
    let onRelocate: () -> Void
    let onToggleFavorite: () -> Void
    let onDelete: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                Divider()
                projectInformation
                Divider()
                actions
                Spacer(minLength: 12)
                Button(role: .destructive, action: onDelete) {
                    Label("删除任务", systemImage: "trash")
                }
            }
            .padding(28)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .navigationTitle(task.name)
        .toolbar {
            ToolbarItemGroup {
                Button(action: onToggleFavorite) {
                    Image(systemName: task.isFavorite ? "star.fill" : "star")
                }
                .help(task.isFavorite ? "取消收藏" : "收藏")
                .accessibilityLabel(task.isFavorite ? "取消收藏" : "收藏")

                Button(action: onEdit) {
                    Image(systemName: "pencil")
                }
                .help("编辑任务")
                .accessibilityLabel("编辑任务")
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(task.name)
                    .font(.title2.weight(.semibold))
                Spacer()
                Label(pathStatus.label, systemImage: pathStatus.systemImage)
                    .font(.callout)
                    .foregroundStyle(statusColor)
            }

            if !task.note.isEmpty {
                Text(task.note)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
    }

    private var projectInformation: some View {
        Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 12) {
            detailRow(
                label: task.isFolderOnly ? "目标文件夹" : "项目目录",
                value: task.projectRootLastKnownPath
            )
            if let container = task.container {
                detailRow(label: "工程文件", value: container.relativePath)
                detailRow(label: "工程类型", value: container.kind.displayName)
                detailRow(
                    label: "使用 Xcode",
                    value: xcodeApplication.map { "\($0.displayName) \($0.versionDescription)" }
                        ?? "尚未配置"
                )
                detailRow(label: "最近打开", value: lastOpenedDescription)
            } else {
                detailRow(label: "任务类型", value: "Finder 文件夹")
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 10) {
            if task.isFolderOnly {
                Button(action: onReveal) {
                    Label("在 Finder 中打开", systemImage: "folder")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            } else {
                Button(action: onOpen) {
                    if isOpening {
                        HStack(spacing: 7) {
                            ProgressView()
                                .controlSize(.small)
                            Text("正在打开")
                        }
                    } else {
                        Label("用 Xcode 打开", systemImage: "arrow.up.forward.app")
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(isOpening)

                Button(action: onReveal) {
                    Label("在 Finder 中显示", systemImage: "folder")
                }
                .controlSize(.large)
            }

            if pathStatus != .valid {
                Button(action: onRelocate) {
                    Label("重新定位", systemImage: "arrow.triangle.2.circlepath")
                }
                .controlSize(.large)
            }
        }
    }

    private func detailRow(label: String, value: String) -> some View {
        GridRow {
            Text(label)
                .foregroundStyle(.secondary)
                .gridColumnAlignment(.trailing)
            Text(value)
                .textSelection(.enabled)
                .lineLimit(3)
                .gridColumnAlignment(.leading)
        }
    }

    private var statusColor: Color {
        switch pathStatus {
        case .valid: .green
        case .checking: .secondary
        default: .orange
        }
    }

    private var lastOpenedDescription: String {
        guard let lastOpenedAt = task.lastOpenedAt else { return "尚未打开" }
        return lastOpenedAt.formatted(date: .abbreviated, time: .shortened)
    }
}
