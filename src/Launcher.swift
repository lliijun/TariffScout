import SwiftUI
import UserNotifications

@main struct Launcher {
    @MainActor static func main() {
        let args=Array(CommandLine.arguments.dropFirst())
        if args.isEmpty || args[0].hasPrefix("-psn_") || args[0].hasPrefix("-NS") || args[0]=="-AppleLanguages" {
            Dashboard.main()
        } else {
            Task { @MainActor in
                do {
                    if args==["--version"] {print(appVersion.appLabel);exit(0)}
                    if args==["--self-test"] {try selfTest();exit(0)}
                    if args.first=="--search",args.count==4,args[2]=="--data-dir",!args[3].isEmpty {
                        let model=try Monitor(URL(fileURLWithPath:args[3],isDirectory:true))
                        let ok=await model.search(args[1],city:"双城",cli:true)
                        exit(ok ? 0:1)
                    }
                    let live=args.first=="--check"
                    let offset=live ? 1:2
                    guard (live || args.first=="--replay"),args.count==offset+2,args[offset]=="--data-dir", !args[offset+1].isEmpty else {
                        print("Tariff --self-test | --version | --help | --search WORD --data-dir DIR | --check --data-dir DIR | --replay SNAPSHOT_DIR --data-dir DIR\n命令行始终禁用通知。")
                        exit(args==["--help"] ? 0:2)
                    }
                    let folder=URL(fileURLWithPath:args[offset+1],isDirectory:true)
                    let model=try Monitor(folder)
                    let input=live ? nil:URL(fileURLWithPath:args[1],isDirectory:true)
                    print(live ? "官网检查 · 不发通知":"离线复验 · 不发通知")
                    let ok=await model.check(force:true,replay:input,cli:true)
                    exit(ok ? 0:1)
                }catch{print("失败",error.localizedDescription);exit(1)}
            }
            dispatchMain()
        }
    }
}
@MainActor final class Service:NSObject,NSApplicationDelegate,UNUserNotificationCenterDelegate,ObservableObject {
    @Published var model:Monitor?
    @Published var errorText=""
    var timer:Timer?
    func applicationDidFinishLaunching(_ notification:Notification) {
        do {
            let folder=try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true).appendingPathComponent("TariffScout",isDirectory:true)
            let monitor=try Monitor(folder)
            model=monitor
            UNUserNotificationCenter.current().delegate=self
            Task {await monitor.authorize()}
            timer=Timer.scheduledTimer(withTimeInterval:30,repeats:true){_ in
                Task { @MainActor in await monitor.refresh(false) }
            }
            Task {await monitor.refresh(false)}
        }catch{errorText=error.localizedDescription}
    }
    nonisolated func userNotificationCenter(_ center:UNUserNotificationCenter,willPresent notification:UNNotification,withCompletionHandler handler:@escaping (UNNotificationPresentationOptions)->Void){
        handler([.banner,.sound,.list])
    }
}
extension Monitor {
    func authorize() async {
        do {
            let ok=try await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound])
            note=ok ? "已允许本机通知":"通知未开启，请在系统设置中允许「资费哨」通知"
        }catch{note="通知不可用 · "+error.localizedDescription}
    }
    func post(_ events:[Change]) async {
        await authorize()
        guard note=="已允许本机通知" else{return}
        let content=UNMutableNotificationContent()
        content.title=events.isEmpty ? "资费哨 · 通知测试":"资费哨 · \(events.count) 条资费符合规则"
        content.body=events.isEmpty ? "通知通道正常。此测试不会改变基线。":events.prefix(3).map(\.line).joined(separator:"\n")
        content.sound = .default
        do {
            try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:UUID().uuidString,content:content,trigger:nil))
            note=events.isEmpty ? "已向系统发送测试通知":"已向系统发送 \(events.count) 条匹配记录"
        }catch{note="发送失败 · "+error.localizedDescription}
    }
    func refresh(_ force:Bool) async {
        await check(force:force){ events in Task {await self.post(events)} }
    }
}
struct Dashboard:App {
    @NSApplicationDelegateAdaptor(Service.self) var service
    var body:some Scene {
        Window("资费哨",id:"main") {
            MainWindow(service:service)
        }
        .defaultSize(width:1100,height:760)
        .windowStyle(.hiddenTitleBar)
        MenuBarExtra("资费哨",systemImage:"antenna.radiowaves.left.and.right"){
            Tray(service:service)
        }
    }
}
struct Tray:View {
    @ObservedObject var service:Service
    @Environment(\.openWindow) private var openWindow
    var body:some View {
        Button("打开资费哨"){openWindow(id:"main");NSApp.activate(ignoringOtherApps:true)}
        if let m=service.model {
            Button("立即检查"){Task{await m.refresh(true)}}
        }
        Divider()
        Button(appVersion.appLabel){}.disabled(true)
        Button("退出并停止检查"){NSApp.terminate(nil)}.keyboardShortcut("q")
    }
}

struct MainWindow:View {
    @ObservedObject var service:Service
    var body:some View {
        if let monitor=service.model { Home(model:monitor) }
        else if !service.errorText.isEmpty {
            Text("无法打开本地记录 · "+service.errorText).textSelection(.enabled).padding(40)
        } else { ProgressView().frame(width:950,height:660) }
    }
}
