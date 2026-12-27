import SwiftUI
import AppKit

@main
struct GuguDogMushroomApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var state = AppState()

    var body: some Scene {
        WindowGroup("咕咕狗撿菇") {
            ContentView()
                .environmentObject(state)
                .frame(minWidth: 940, minHeight: 620)
                .onAppear {
                    NSApplication.shared.setActivationPolicy(.regular)
                    NSApplication.shared.activate(ignoringOtherApps: true)
                    state.bootstrap()
                }
        }
        .windowStyle(.automatic)
        .commands {
            CommandGroup(replacing: .newItem) {}   // 單一主視窗，不需要「新增視窗」
        }
    }
}

/// App 生命週期：固定淺色外觀、清掉「全部清除」用的垃圾桶。
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// 塗鴉本是淺色紙底。跟著系統切成深色時，原生元件的字會變白、欄位會變黑，在紙底上看不清楚，所以整個 App 固定淺色。
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApplication.shared.appearance = NSAppearance(named: .aqua)
    }
    /// 啟動時先清掉上次殘留的垃圾桶（若上次非正常關閉沒清到）。
    func applicationDidFinishLaunching(_ notification: Notification) {
        ResultsLibrary.emptyTrash()
    }
    /// App 關閉時刪除垃圾桶：「全部清除」移進去的截圖就此永久刪除。
    func applicationWillTerminate(_ notification: Notification) {
        ResultsLibrary.emptyTrash()
    }
}
