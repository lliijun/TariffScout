import SwiftUI

let sea=Color(red:0.03,green:0.55,blue:0.52)
let cloud=Color(nsColor:.controlBackgroundColor)
extension View {
    func card()->some View {
        self.padding(16).background(cloud,in:RoundedRectangle(cornerRadius:16))
            .overlay(RoundedRectangle(cornerRadius:16).stroke(.primary.opacity(0.07)))
    }
}
func tariffUpdate(_ plan:Plan,base:Rule)->Rule? {
    guard let price=plan.price,let gb=plan.gb,gb>0 else{return nil}
    var next=base
    let name=plan.name.trimmingCharacters(in:.whitespacesAndNewlines)
    next.name=name.isEmpty ? nil:name
    next.price=price
    next.volume=gb
    return next
}
func statusColor(_ status:String)->Color {
    switch status {
    case "销售期内":return sea
    case "停售","已过销售期":return .orange
    case "未到销售期":return .blue
    default:return .secondary
    }
}
struct RowItem:Identifiable {
    let plan:Plan
    let event:Change?
    var id:String {event?.id.uuidString ?? plan.id}
}
struct Home:View {
    @ObservedObject var model:Monitor
    @StateObject private var local=HomeState()
    var busy:Bool {!model.progress.isEmpty}
    var rule:Rule {model.db.rule}
    var allMode:Bool {local.segment=="全栏目"}
    var keyword:String {local.webQuery.trimmingCharacters(in:.whitespacesAndNewlines)}
    func cityMatch(_ name:String)->Bool {local.city=="双城" || name==local.city}
    var cached:[Listing] {
        distinct(cities.filter{cityMatch($0.name)}.flatMap{ c in model.db.rotation(c).listings(c)})
    }
    var allRows:[RowItem] {
        let q=keyword
        if model.lookup.isEmpty {
            return cached.filter{ item in
                let p=item.plan()
                return q.isEmpty || (p.searchable+" "+p.category+" "+p.status).localizedCaseInsensitiveContains(q)
            }.map{RowItem(plan:$0.plan(),event:nil)}
        }
        return model.results.filter{cityMatch($0.city)}.map{RowItem(plan:$0.plan(),event:nil)}
    }
    var rows:[RowItem] {
        let filter:(Plan)->Bool={ p in
            (local.city=="双城" || p.city==local.city) && (local.search.isEmpty || p.searchable.localizedCaseInsensitiveContains(local.search))
        }
        if local.segment=="记录" || local.segment=="提醒" {
            return model.db.events.filter{(local.segment=="记录" || $0.alert) && filter($0.plan)}.map{RowItem(plan:$0.plan,event:$0)}
        }
        let filtered=model.db.plans.filter{filter($0) && (local.segment=="在列" || rule.matches($0))}
        var pairs:[(Plan,Double)]=filtered.map{($0,$0.gb ?? -1.0)}
        pairs.sort { a,b in
            if a.1==b.1 {return a.0.id < b.0.id}
            return a.1 > b.1
        }
        return pairs.map{RowItem(plan:$0.0,event:nil)}
    }
    var shown:[RowItem] {allMode ? allRows:rows}
    var body:some View {
        VStack(spacing:14) {
            header
            HStack(spacing:12) {
                ForEach(cities,id:\.key){ c in
                    status(c,model.db.market(c))
                }
                reference
            }
            if !model.problem.isEmpty { Text(model.problem).foregroundStyle(.orange).textSelection(.enabled) }
            browser
            HStack {
                Label(busy ? model.progress:"每 \(show(rule.hours)) 小时检查 · 关闭窗口后在菜单栏运行",systemImage:"clock")
                Spacer()
                Text(model.note)
                Button("测试通知"){Task{await model.post([])}}.buttonStyle(.link)
            }.font(.callout).foregroundStyle(.secondary)
        }
        .padding(20).padding(.top,16)
        .frame(minWidth:950,minHeight:660)
        .background(LinearGradient(colors:[sea.opacity(0.09),.clear],startPoint:.topLeading,endPoint:.center))
        .tint(sea)
        .sheet(isPresented:$local.settings){Preferences(model:model,prefill:local.prefill)}
    }
    var header:some View {
        HStack(spacing:12) {
            Image(systemName:"antenna.radiowaves.left.and.right")
                .font(.title).foregroundStyle(.white).frame(width:44,height:44)
                .background(LinearGradient(colors:[sea,.cyan],startPoint:.top,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:13))
            VStack(alignment:.leading,spacing:2){
                HStack(spacing:8) {
                    Text("资费哨").font(.title.bold())
                    Text(appVersion.shortLabel).font(.caption.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(sea).padding(.horizontal,7).padding(.vertical,2)
                        .background(sea.opacity(0.12),in:Capsule())
                        .help(appVersion.fullLabel)
                }
                Text("中国联通 · 广州 / 杭州 · 全栏目搜索与巡检").foregroundStyle(.secondary)
            }
            Spacer()
            if busy { ProgressView().controlSize(.small) }
            Button {local.prefill=nil;local.settings=true} label:{Label("比较与轮询",systemImage:"slider.horizontal.3")}
                .keyboardShortcut(",").disabled(busy)
            Button {Task{await model.refresh(true)}} label:{
                Label(busy ? "检查中":"立即检查",systemImage:"arrow.clockwise")
            }.buttonStyle(.borderedProminent).disabled(busy || model.db.blocked>Date()).keyboardShortcut("r")
        }.controlSize(.large)
    }
    func status(_ c:City,_ m:Market)->some View {
        let due=max(m.due,model.db.blocked)
        let rotation=model.db.rotation(c).summary
        return VStack(alignment:.leading,spacing:8){
            HStack {
                Circle().fill(m.failure.isEmpty ? (m.success==nil ? Color.gray:sea):Color.orange).frame(width:8,height:8)
                Text(c.name).font(.headline)
                Spacer()
                Text("\(m.active.count)").font(.title2.bold()).monospacedDigit()
                Text("/ \(m.count) 条").foregroundStyle(.secondary).help("筛选后在列数 / 官网详情总数")
            }
            Text("上次成功   "+(m.success.map{stamp($0)} ?? "尚未建立基线"))
            Text("下次   "+(due<=Date() ? "本轮待查":stamp(due)))
            Text(rotation).font(.caption).foregroundStyle(.secondary).lineLimit(1).help("扩展栏目巡检进度："+rotation)
            if !m.failure.isEmpty {Text(m.failure).foregroundStyle(.orange).lineLimit(2).help(m.failure).textSelection(.enabled)}
        }.frame(maxWidth:.infinity,alignment:.leading).card()
    }
    var referenceTitle:String {
        let name=(rule.name ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
        return name.isEmpty ? "我的资费":name
    }
    var reference:some View {
        Button {local.prefill=nil;local.settings=true} label:{
            VStack(alignment:.leading,spacing:8) {
                HStack(spacing:8) {
                    Text(referenceTitle).font(.headline).lineLimit(1)
                    Spacer()
                    Image(systemName:"slider.horizontal.3").foregroundStyle(.secondary)
                }
                HStack(alignment:.firstTextBaseline) {
                    Text("¥\(show(rule.price))").font(.title3.bold()).monospacedDigit()
                    Text("/ 月").foregroundStyle(.secondary)
                    Spacer()
                    Text("\(show(rule.volume)) GB").font(.title3.bold()).monospacedDigit()
                    Text("通用").foregroundStyle(.secondary)
                }
                Text(rule.all ? "全部新增、恢复及变优":"通用更多，或 ≥ \(show(rule.percent))% 且更便宜")
                Text(rule.ceiling.map{"最高月租 \(show($0)) 元"} ?? "月租不限 · 更多流量可能更贵").foregroundStyle(.secondary)
            }.frame(maxWidth:.infinity,alignment:.leading).card().contentShape(Rectangle())
        }.buttonStyle(.plain).frame(maxWidth:.infinity,alignment:.leading).help("点击打开「比较与轮询」")
    }
    var browser:some View {
        let entries=shown
        let current=entries.first{$0.id==local.selection} ?? entries.first
        return VStack(spacing:10) {
            HStack(spacing:12){
                Picker("",selection:$local.segment){
                    ForEach(["在列","符合规则","全栏目","提醒","记录"],id:\.self){Text($0)}
                }.pickerStyle(.segmented).labelsHidden().frame(width:360)
                Picker("",selection:$local.city){ForEach(["双城","广州","杭州"],id:\.self){Text($0)}}.labelsHidden().frame(width:86)
                Text("\(entries.count) 条").foregroundStyle(.secondary)
                Spacer()
                if allMode {
                    Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                    TextField("关键词，如 流量王 / 宽带",text:$local.webQuery)
                        .textFieldStyle(.roundedBorder).frame(maxWidth:200)
                        .onSubmit{runSearch()}
                    Button("查官网"){runSearch()}
                        .disabled(busy || keyword.isEmpty)
                    if !model.lookup.isEmpty {
                        Button("看缓存"){model.lookup="";model.results=[]}.buttonStyle(.link)
                    }
                } else {
                    Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                    TextField("搜索名称、编号、条款",text:$local.search).textFieldStyle(.roundedBorder).frame(maxWidth:280)
                }
            }
            if allMode {
                HStack(spacing:6) {
                    if busy {ProgressView().controlSize(.small)}
                    if !model.lookup.isEmpty {
                        Text(model.lookup).font(.callout).bold().textSelection(.enabled)
                    }
                    Text(model.queryState).font(.callout).foregroundStyle(queryColor).textSelection(.enabled)
                    Spacer()
                }
            }
            Divider()
            if let current {
                HStack(spacing:14) {
                    ScrollView {
                        LazyVStack(spacing:4) {
                            ForEach(entries){ entry in
                                Button {local.selection=entry.id} label:{
                                    if allMode {catalogRow(entry,entry.id==current.id)} else {row(entry,entry.id==current.id)}
                                }.buttonStyle(.plain)
                            }
                        }
                    }.frame(width:340).id(local.segment+local.city+local.search+local.webQuery+model.lookup)
                    Divider()
                    if allMode {
                        CatalogDetail(item:current,model:model,openSettings:{ pf in local.prefill=pf;local.settings=true }).id(current.id)
                    } else {
                        Detail(item:current,model:model,openSettings:{ pf in local.prefill=pf;local.settings=true }).id(current.id)
                    }
                }
            } else {
                emptyState
            }
        }.card()
    }
    var queryColor:Color {
        ["失败","退避","未查完"].contains{model.queryState.contains($0)} ? .orange:.secondary
    }
    @ViewBuilder var emptyState:some View {
        if allMode {
            if model.lookup.isEmpty {
                if cached.isEmpty {
                    ContentUnavailableView("尚未巡检扩展栏目",systemImage:"square.grid.2x2",description:Text("输入关键词查官网，如“流量王”“宽带”等，可查在售、停售、加装包与营销活动。完成检查后也会在此缓存各城扩展栏目条目。"))
                        .frame(maxWidth:.infinity,maxHeight:.infinity)
                } else {
                    ContentUnavailableView("缓存中无匹配栏目",systemImage:"tray",description:Text("换个关键词或城市，或回车/点击「查官网」查询官网全栏目。"))
                        .frame(maxWidth:.infinity,maxHeight:.infinity)
                }
            } else {
                ContentUnavailableView("未查到相关栏目",systemImage:"magnifyingglass",description:Text(model.queryState))
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        } else {
            ContentUnavailableView("暂无匹配条目",systemImage:"tray",description:Text("首次成功只建基线。可切换到「在列」或清空搜索。"))
                .frame(maxWidth:.infinity,maxHeight:.infinity)
        }
    }
    func runSearch() {
        Task { _ = await model.search(local.webQuery,city:local.city) }
    }
    func row(_ entry:RowItem,_ chosen:Bool)->some View {
        let p=entry.plan
        return VStack(alignment:.leading,spacing:6) {
            HStack {
                Text(p.city).foregroundStyle(sea).bold()
                if let e=entry.event { Text(e.kind+" · "+stamp(e.time)).foregroundStyle(.secondary) }
                Spacer()
                Text(p.no).font(.caption.monospaced()).foregroundStyle(.secondary)
            }
            Text(p.name).lineLimit(2).multilineTextAlignment(.leading).font(.headline)
            Text(p.summary).foregroundStyle(.secondary).monospacedDigit()
        }.padding(11).background(chosen ? sea.opacity(0.14):Color.clear,in:RoundedRectangle(cornerRadius:10)).contentShape(Rectangle())
    }
    func catalogRow(_ entry:RowItem,_ chosen:Bool)->some View {
        let p=entry.plan
        return VStack(alignment:.leading,spacing:6) {
            HStack(spacing:6) {
                Text(p.city).foregroundStyle(sea).bold()
                Text(p.status).font(.caption).padding(.horizontal,6).padding(.vertical,2)
                    .background(statusColor(p.status).opacity(0.15),in:Capsule())
                    .foregroundStyle(statusColor(p.status))
                Spacer()
            }
            Text(p.name).lineLimit(2).multilineTextAlignment(.leading).font(.headline)
            Text(p.category).font(.caption).foregroundStyle(.secondary).lineLimit(1).help(p.category)
        }.padding(11).background(chosen ? sea.opacity(0.14):Color.clear,in:RoundedRectangle(cornerRadius:10)).contentShape(Rectangle())
    }
}
let terms:[(String,String)]=[
    ("feesStandard","资费标准"),("feeUnit","计费单位"),("commonData","通用流量"),("dataUnit","流量单位"),
    ("orientTraffic","定向流量"),("orientTrafficUnit","定向单位"),("minute","语音分钟"),("sms","短信条数"),
    ("useScope","适用范围"),("saleChnl","办理渠道"),("serviceContent","服务内容"),("extraFees","套外资费"),
    ("otherFees","其他费用"),("startDate","开始日期"),("endDate","结束日期"),("validPeriod","有效期"),
    ("onlinePeriod","在网要求"),("contractDuty","合约责任"),("unsubscribe","退订方式"),
    ("broadBand","宽带"),("iptv","电视"),("equityCoupon","权益"),("otherDesc","其他说明")]
struct TermsList:View {
    let plan:Plan
    var prior:Plan?=nil
    var body:some View {
        ForEach(terms.indices,id:\.self){ i in
            let pair=terms[i]
            let value=plan.raw[pair.0] ?? ""
            let old=prior?.raw[pair.0]
            if !value.isEmpty || old != nil {
                HStack(alignment:.top,spacing:12){
                    Text(pair.1).foregroundStyle(.secondary).frame(width:65,alignment:.leading)
                    VStack(alignment:.leading) {
                        if let old,old != value {Text("原值  "+old).foregroundStyle(.orange)}
                        Text(value.isEmpty ? "—":value).fixedSize(horizontal:false,vertical:true).lineSpacing(4)
                    }
                }
            }
        }
    }
}
final class Feedback:ObservableObject {
    @Published var text=""
}
struct Detail:View {
    let item:RowItem
    @ObservedObject var model:Monitor
    let openSettings:(RulePrefill?)->Void
    @StateObject private var feedback=Feedback()
    var rule:Rule {model.db.rule}
    var p:Plan {item.plan}
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    Text(p.city+"  /  "+p.no).font(.callout.monospaced()).foregroundStyle(.secondary)
                    Spacer()
                    Link("联通资费专区 ↗",destination:URL(string:site)!)
                }
                Text(p.name).font(.title2.bold()).fixedSize(horizontal:false,vertical:true)
                Text(p.summary).font(.title3.bold()).foregroundStyle(sea)
                if let f=p.price,let g=p.gb {
                    HStack {
                        Text("月租 "+delta(f-rule.price)+" 元").bold().foregroundStyle(f>rule.price ? Color.orange:sea)
                        Divider().frame(height:14)
                        Text("通用 "+delta(g-rule.volume)+" GB")
                        Spacer()
                        if rule.matches(p) {Text("符合规则").foregroundStyle(sea)}
                    }.padding(10).background(sea.opacity(0.07),in:RoundedRectangle(cornerRadius:8))
                } else {Text("计费或流量不明，详见下方官网原文。")}
                HStack(spacing:10) {
                    Button("设为我的资费"){setAsMine()}
                    if !feedback.text.isEmpty {
                        Text(feedback.text).font(.callout).bold().foregroundStyle(feedback.text.hasPrefix("已设为") ? sea:.orange)
                    }
                    Spacer()
                }
                if let event=item.event {
                    Text(stamp(event.time,"yyyy-MM-dd HH:mm")+"  ·  "+event.kind+(event.alert ? "  ·  触发提醒":"")).bold()
                    if let old=event.previous {
                        Text("此前  "+old.name+"  "+old.summary).foregroundStyle(.secondary)
                    }
                }
                Divider()
                TermsList(plan:p,prior:item.event?.previous)
            }.frame(maxWidth:.infinity,alignment:.leading).textSelection(.enabled).padding(6)
        }
    }
    func setAsMine() {
        if let next=tariffUpdate(p,base:model.db.rule) {
            do {
                try model.configure(next)
                feedback.text="已设为我的资费"
            }catch{feedback.text="保存失败 · "+error.localizedDescription}
        } else {
            openSettings(prefill(for:p,from:model.db.rule))
        }
    }
    func delta(_ n:Double)->String {(n>0 ? "+":"")+show((n*1000).rounded()/1000)}
}
struct CatalogDetail:View {
    let item:RowItem
    @ObservedObject var model:Monitor
    let openSettings:(RulePrefill?)->Void
    @StateObject private var feedback=Feedback()
    var p:Plan {item.plan}
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    Text(p.city+"  /  目录 "+(p.raw["_menu"] ?? "")).font(.callout.monospaced()).foregroundStyle(.secondary)
                    Spacer()
                    Link("联通资费专区 ↗",destination:URL(string:site)!)
                }
                Text(p.name).font(.title2.bold()).fixedSize(horizontal:false,vertical:true)
                HStack(spacing:8) {
                    Text(p.category).foregroundStyle(.secondary)
                    Text(p.status).font(.caption).padding(.horizontal,6).padding(.vertical,2)
                        .background(statusColor(p.status).opacity(0.15),in:Capsule())
                        .foregroundStyle(statusColor(p.status))
                }
                if !feedback.text.isEmpty {
                    Text(feedback.text).font(.callout).bold().foregroundStyle(feedback.text.hasPrefix("已设为") ? sea:.orange)
                }
                if let loaded=model.details[p.id] {
                    if loaded.isEmpty {
                        Text("该目录下暂无具体套餐。").foregroundStyle(.secondary)
                    } else {
                        Text("该目录下 \(loaded.count) 项具体套餐").font(.headline)
                        ForEach(Array(loaded.enumerated()),id:\.offset){ _, plan in
                            concrete(plan)
                        }
                    }
                } else {
                    VStack(alignment:.leading,spacing:10) {
                        Text("目录基本信息").font(.headline)
                        info("城市",p.city)
                        info("栏目",p.category)
                        info("销售状态",p.status)
                        info("名称",p.name)
                        HStack(spacing:10) {
                            Button {
                                Task { await model.expand(p) }
                            } label:{ Label(busy ? "加载中…":"加载官网详情",systemImage:"arrow.down.circle") }
                            .buttonStyle(.borderedProminent)
                            .disabled(busy || model.db.blocked>Date())
                            if !model.problem.isEmpty {
                                Text(model.problem).font(.callout).foregroundStyle(.orange).lineLimit(2).help(model.problem)
                            }
                        }
                        Text("仅点击后请求该目录的官网详情，不会自动批量加载。").font(.callout).foregroundStyle(.secondary)
                    }.padding(12).background(sea.opacity(0.06),in:RoundedRectangle(cornerRadius:10))
                }
            }.frame(maxWidth:.infinity,alignment:.leading).textSelection(.enabled).padding(6)
        }
    }
    var busy:Bool {!model.progress.isEmpty}
    func info(_ label:String,_ value:String)->some View {
        HStack(alignment:.top,spacing:12){
            Text(label).foregroundStyle(.secondary).frame(width:65,alignment:.leading)
            Text(value).fixedSize(horizontal:false,vertical:true)
        }
    }
    func concrete(_ plan:Plan)->some View {
        VStack(alignment:.leading,spacing:10) {
            HStack(alignment:.top,spacing:10) {
                VStack(alignment:.leading,spacing:4) {
                    Text(plan.name).font(.headline)
                    Text(plan.summary).foregroundStyle(sea).monospacedDigit()
                }
                Spacer()
                Text(plan.status).font(.caption).padding(.horizontal,6).padding(.vertical,2)
                    .background(statusColor(plan.status).opacity(0.15),in:Capsule())
                    .foregroundStyle(statusColor(plan.status))
                Button("设为我的资费"){setAsMine(plan)}
            }
            Divider()
            TermsList(plan:plan)
        }.padding(12).background(sea.opacity(0.05),in:RoundedRectangle(cornerRadius:12))
        .overlay(RoundedRectangle(cornerRadius:12).stroke(.primary.opacity(0.08)))
    }
    func setAsMine(_ plan:Plan) {
        if let next=tariffUpdate(plan,base:model.db.rule) {
            do {
                try model.configure(next)
                feedback.text="已设为我的资费 · "+plan.name
            }catch{feedback.text="保存失败 · "+error.localizedDescription}
        } else {
            openSettings(prefill(for:plan,from:model.db.rule))
        }
    }
}

final class HomeState:ObservableObject {
    @Published var search=""
    @Published var webQuery=""
    @Published var city="双城"
    @Published var segment="在列"
    @Published var selection:String?
    @Published var settings=false
    @Published var prefill:RulePrefill?
}
