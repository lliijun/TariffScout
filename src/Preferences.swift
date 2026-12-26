import SwiftUI

struct RulePrefill:Equatable {
    var name:String
    var fee:String
    var volume:String
}
func prefill(for plan:Plan,from rule:Rule)->RulePrefill {
    RulePrefill(name:plan.name.trimmingCharacters(in:.whitespacesAndNewlines),
                fee:plan.price.map{show($0)} ?? "",
                volume:(plan.gb ?? 0)>0 ? show(plan.gb) : "")
}

struct Preferences:View {
    @ObservedObject var model:Monitor
    var prefill:RulePrefill?=nil
    @Environment(\.dismiss) var dismiss
    @StateObject private var local=PreferencesState()
    var body:some View {
        VStack(alignment:.leading,spacing:18){
            Text("比较与轮询").font(.title2.bold())
            Form {
                TextField("当前资费名称（可留空）",text:$local.name)
                TextField("当前月租（元）",text:$local.fee)
                TextField("当前通用流量（GB）",text:$local.volume)
                TextField("接近比例（1–100%）",text:$local.percent)
                TextField("最高月租（元）",text:$local.cap,prompt:Text("留空不限"))
                TextField("间隔（0.5–168 小时）",text:$local.hours)
                Toggle("全部新增、恢复与变优均提醒",isOn:$local.all)
            }
            Text("默认提醒通用流量更多的套餐，或流量达到设定比例且月租更低的套餐。全部提醒也受最高月租限制。修改规则不会补发历史通知。")
                .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            if !local.error.isEmpty {Text(local.error).foregroundStyle(.red)}
            HStack {
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("保存",action:save).keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width:440)
        .onAppear {
            let r=model.db.rule
            if let p=prefill {
                local.name=p.name;local.fee=p.fee;local.volume=p.volume
            } else {
                local.name=r.name ?? "";local.fee=show(r.price);local.volume=show(r.volume)
            }
            local.percent=show(r.percent)
            local.cap=r.ceiling.map{show($0)} ?? "";local.hours=show(r.hours);local.all=r.all
        }
    }
    func save() {
        guard let f=number(local.fee),let v=number(local.volume),v>0,let p=number(local.percent), (1...100).contains(p),
              let h=number(local.hours),(0.5...168).contains(h),local.cap.isEmpty || number(local.cap) != nil
        else {local.error="请检查数值和范围，流量须大于 0。";return}
        let name=local.name.trimmingCharacters(in:.whitespacesAndNewlines)
        do {
            try model.configure(Rule(price:f,volume:v,percent:p,hours:h,ceiling:number(local.cap),all:local.all,name:name.isEmpty ? nil:name))
            dismiss()
        }catch{local.error=error.localizedDescription}
    }
}

final class PreferencesState:ObservableObject {
    @Published var name=""
    @Published var fee=""
    @Published var volume=""
    @Published var percent=""
    @Published var cap=""
    @Published var hours=""
    @Published var error=""
    @Published var all=false
}
