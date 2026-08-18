import SwiftUI

@main
@MainActor
struct XcodeTaskLauncherApp: App {
    @StateObject private var appModel: AppModel

    init() {
        _appModel = StateObject(
            wrappedValue: AppModel(environment: AppEnvironment.live())
        )
    }

    var body: some Scene {
        WindowGroup("Xcode 项目启动器") {
            MainView()
                .environmentObject(appModel)
                .frame(minWidth: 760, minHeight: 480)
        }
        .defaultSize(width: 920, height: 620)

        Settings {
            SettingsView()
                .environmentObject(appModel)
        }
    }
}
