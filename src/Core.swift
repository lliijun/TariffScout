import Foundation
func number(_ raw:String?)->Double? {
    guard let s=raw?.trimmingCharacters(in:.whitespacesAndNewlines),
          s.range(of:"^[0-9]+([.][0-9]+)?$",options:.regularExpression) != nil,
          let n=Double(s),n.isFinite else{return nil}
    return n
}
func show(_ n:Double?) -> String {
    guard let n else{return "未知"}
    let s=String(n)
    return s.hasSuffix(".0") ? String(s.dropLast(2)):s
}
struct Rule:Codable {
    var price=58.0, volume=280.0, percent=90.0, hours=2.0
    var ceiling:Double?
    var all=false
    var name:String?
    func matches(_ p:Plan)->Bool {
        if let cap=ceiling, (p.price ?? .infinity)>cap {return false}
        if all{return true}
        guard let v=p.gb,let f=p.price else{return false}
        return v>volume || (v*100>=volume*percent && f<price)
    }
}
struct Plan:Codable,Identifiable,Equatable {
    var city:String
    var raw:Fields
    var no:String {raw["reportNo"] ?? ""}
    var id:String {
        if let key=raw["_menu"] {return [city,category,key,name].joined(separator:"|")}
        return city+"-"+no
    }
    var name:String {raw["name"] ?? ""}
    var price:Double? {raw["feeUnit"]=="元/月" ? number(raw["feesStandard"]):nil}
    var gb:Double? {
        guard let v=number(raw["commonData"]) else{return nil}
        switch raw["dataUnit"]?.uppercased(){
        case "GB","G":return v
        case "MB","M":return v/1024
        case "KB":return v/1048576
        default:return nil
        }
    }
    var summary:String {"\(show(price)) 元/月  ·  \(show(gb)) GB 通用"}
    var searchable:String {city+" "+raw.values.joined(separator:" ")}
    func eligible(_ day:String)->Bool {
        guard raw["_menu"]==nil else{return false}
        let title=name+(raw["useScope"] ?? "")
        if ["停售","已下架","停止销售","政企","集团专用","企业专用","行业专用","集团客户专属","物联网专用","企业专属","单位专属"].contains(where:title.contains){return false}
        guard raw["_region"]==nil, raw["codeType"]=="套餐" else{return false}
        let start=raw["startDate"] ?? "",end=raw["endDate"] ?? ""
        return (start.isEmpty || start<=day) && (end.isEmpty || end>=day)
    }
    func improved(from old:Plan)->Bool {
        guard let p=price,let q=old.price,let g=gb,let h=old.gb else{return false}
        return (p<q && g>=h) || (g>h && p<=q)
    }
}
struct Change:Codable,Identifiable {
    var id=UUID()
    let time:Date,kind:String,plan:Plan,previous:Plan?,alert:Bool
    var line:String {"\(plan.city) · \(kind)  \(plan.name)  \(plan.summary)"}
}
struct Market:Codable {
    var seen=[String:Plan]()
    var active=Set<String>()
    var success:Date?
    var due=Date.distantPast
    var failure=""
    var count=0
    var failures=0
    mutating func merge(_ rows:[Fields],city:City,day:String,rule:Rule,now:Date)throws->[Change] {
        var incoming=[String:Plan]()
        for row in rows {
            let p=Plan(city:city.name,raw:row)
            try require(!p.no.isEmpty && !p.name.isEmpty,"缺少资费标识")
            if !p.eligible(day){continue}
            try require(incoming[p.no]==nil || incoming[p.no]==p,"编号重复且条款冲突 "+p.no)
            incoming[p.no]=p
        }
        try require(!incoming.isEmpty,"无有效套餐，保留上次结果")
        var changes=[Change]()
        if success != nil {
            for key in active.union(incoming.keys).sorted() {
                let prior=seen[key],current=incoming[key]
                let kind:String
                if current==nil {kind="移出"}
                else if prior==nil {kind="新增"}
                else if !active.contains(key) {kind="恢复"}
                else if prior==current {continue}
                else if current!.improved(from:prior!) {kind="变优"}
                else {kind="变更"}
                guard let item=current ?? prior else{continue}
                let alert=["新增","恢复","变优"].contains(kind) && rule.matches(item)
                changes.append(Change(time:now,kind:kind,plan:item,previous:prior,alert:alert))
            }
        }
        seen.merge(incoming){_,new in new}
        active=Set(incoming.keys)
        count=rows.count
        success=now
        due=now.addingTimeInterval(rule.hours*3600)
        failure=""; failures=0
        return changes
    }
}
struct Database:Codable {
    var rule=Rule()
    var markets=[String:Market]()
    var events=[Change]()
    var blocked=Date.distantPast
    var rotations:[String:Rotation]?
    func rotation(_ c:City)->Rotation {rotations?[c.key] ?? Rotation()}
    var visitor=makeID()
    func market(_ c:City)->Market { markets[c.key] ?? Market() }
    var plans:[Plan] {cities.flatMap { c -> [Plan] in
        let m=market(c)
        return m.active.compactMap{m.seen[$0]}
    }}
    mutating func fail(_ c:City,_ error:Error,now:Date) {
        var m=market(c)
        m.failure=error.localizedDescription
        m.failures+=1
        let wait=(error as? Issue)?.pause ?? 0
        if wait>0 {blocked=now.addingTimeInterval(wait)}
        m.due=now.addingTimeInterval(max(wait,min(86400,max(1800,rule.hours*3600)*pow(2,Double(min(5,m.failures-1))))))
        markets[c.key]=m
    }
}
