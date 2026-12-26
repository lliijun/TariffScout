import Foundation
func selfTest()throws {
    let now=Date(),c=cities[0],day="20250101"
    let regular=Rule()
    do {
        _=try payload(Data(#"{"code":"429","msg":"访问频繁"}"#.utf8))
        throw Issue("限流未识别")
    } catch let issue as Issue {
        try require(issue.pause>=7200,"限流退避")
    }
    func plan(_ f:String,_ g:String,_ no:String="a")->Plan {
        Plan(city:c.name,raw:["reportNo":no,"name":"离线验证","codeType":"套餐","feesStandard":f,"feeUnit":"元/月","commonData":g,"dataUnit":"GB","orientTraffic":"500","orientTrafficUnit":"GB"])
    }
    try require(outsideCity("佛山、中山校园用户",target:"广州",places:["广州","佛山","中山"]) && !outsideCity("广东用户",target:"广州",places:["广州","佛山"]),"地市限制")
    var r=regular
    try require(r.matches(plan("59","281")) && r.matches(plan("57","252")),"OR 和边界")
    try require(!r.matches(plan("58","280")) && !r.matches(plan("50","251.99")),"严格比较")
    try require(!r.matches(plan("未知","310")) && !r.matches(plan("10","无")) && !r.matches(plan("30","0")),"未知与定向")
    var special=plan("12","307200")
    special.raw["dataUnit"]="MB"
    try require(special.gb==300 && r.matches(special),"MB")
    special.raw["feeUnit"]="元/年"
    try require(!r.matches(special),"非月租")
    r.all=true
    try require(r.matches(special),"全部新增")
    r.ceiling=58
    try require(!r.matches(special) && !r.matches(plan("59","500")) && r.matches(plan("58","1")),"上限")
    var x=plan("58","290")
    for key in ["endDate","startDate","name","useScope"] {
        var p=x
        p.raw[key]=["endDate":"20241231","startDate":"20260101","name":"已停售","useScope":"政企专用"][key]
        try require(!p.eligible(day),"范围过滤 "+key)
    }
    var m=Market()
    func check(_ list:[Plan],_ kinds:[String],_ alerts:Int)throws {
        let events=try m.merge(list.map(\.raw),city:c,day:day,rule:regular,now:now)
        try require(events.map(\.kind)==kinds && events.filter(\.alert).count==alerts,"变化 "+kinds.description)
    }
    let base=plan("50","10","b")
    try check([base],[],0)
    try check([base,x],["新增"],1)
    try check([base,x],[],0)
    try check([base],["移出"],0)
    try check([base,x],["恢复"],1)
    x.raw["feesStandard"]="35"
    try check([base,x],["变优"],1)
    x.raw["commonData"]="300"
    try check([base,x],["变优"],1)
    x.raw["orientTraffic"]="900"
    try check([base,x],["变更"],0)
    x.raw["feesStandard"]="80"
    try check([base,x],["变更"],0)
    let old=m.active
    for list:[Plan] in [[],[x,plan("50","300")]] {
        var refused=false
        do { _=try m.merge(list.map(\.raw),city:c,day:day,rule:r,now:now) } catch {refused=true}
        try require(refused && m.active==old && m.success==now,"空结果和冲突保护")
    }
    var db=Database()
    db.markets[c.key]=m
    var other=Market()
    let first=try other.merge([x.raw],city:cities[1],day:day,rule:r,now:now)
    db.markets[cities[1].key]=other
    try require(first.isEmpty && Set(db.plans.map(\.id)).count==3,"同号跨城")
    db.fail(c,Issue("限流",7200),now:now)
    try require(db.blocked.timeIntervalSince(now)>=7200 && db.market(c).active==old,"退避")
    let copy=try JSONDecoder().decode(Database.self,from:JSONEncoder().encode(db))
    m=copy.market(c)
    try check([base,x],[],0)
    print("PASS 规则边界、未知/定向、单位、上限、停售、双城、静默、增量、去重、恢复、空结果保护、退避、持久化")

    // v1.1 全栏目目录与搜索
    let today=stamp(Date(),"yyyyMMdd")
    let yesterday=stamp(Date().addingTimeInterval(-172800),"yyyyMMdd")
    let tomorrow=stamp(Date().addingTimeInterval(172800),"yyyyMMdd")
    let l1=Listing(city:c.name,attribute:"2",first:"套餐",second:"移网",key:"k1",title:"流量王")
    let l2=Listing(city:c.name,attribute:"1",first:"套餐",second:"移网",key:"k1",title:"流量王")
    let l3=Listing(city:cities[1].name,attribute:"2",first:"套餐",second:"移网",key:"k1",title:"流量王")
    let merged=distinct([l1,l2,l3,l1])
    try require(merged.count==2 && merged[0].attribute=="both" && merged[0].key=="k1" && merged[1].city==cities[1].name && merged[1].attribute=="2","本省全国合并去重")
    let mergedPlan=merged[0].plan()
    try require(mergedPlan.category=="本省、全国均返回 · 套餐 · 移网" && mergedPlan.listingOnly && mergedPlan.name=="流量王","目录分类")
    func catalogPlan(_ extra:[String:String])->Plan {
        var fields=["name":"测试资费","_menu":"key1","_scope":"本省","_first":"套餐","_second":"移网","codeType":"套餐"]
        for (k,v) in extra {fields[k]=v}
        return Plan(city:c.name,raw:fields)
    }
    try require(catalogPlan(["startDate":today,"endDate":today]).status=="销售期内","销售期内")
    try require(catalogPlan(["startDate":"20200101","endDate":yesterday]).status=="已过销售期","已过销售期")
    try require(catalogPlan(["startDate":tomorrow,"endDate":"20991231"]).status=="未到销售期","未到销售期")
    try require(catalogPlan(["startDate":"20200101","endDate":"20991231","name":"停售流量王"]).status=="停售","名称停售")
    try require(catalogPlan(["startDate":"20200101","endDate":"20991231","useScope":"已下架"]).status=="停售","范围停售")
    try require(catalogPlan(["startDate":today]).status=="销售状态未知","缺日期未知")
    try require(catalogPlan(["startDate":tomorrow,"endDate":"20200101"]).status=="销售状态未知","日期倒置未知")
    try require(catalogPlan(["startDate":"2020-01-01","endDate":tomorrow]).status=="销售状态未知","日期格式未知")
    var eligibleFields=["name":"普通套餐","reportNo":"N1","codeType":"套餐","feesStandard":"59","feeUnit":"元/月","commonData":"300","dataUnit":"GB","startDate":today,"endDate":today]
    try require(Plan(city:c.name,raw:eligibleFields).eligible(today),"普通套餐可售")
    eligibleFields["_menu"]="key1"
    try require(!Plan(city:c.name,raw:eligibleFields).eligible(today),"目录项拒绝进入在列")

    // v1.1 扩展栏目轮询
    let indexData=Data(#"{"code":"0000","data":{"levelList":[{"firstLevel":"1","firstLevelName":"套餐","secondLevels":[{"secondLevel":"1001","secondLevelName":"移网"},{"secondLevel":"1002","secondLevelName":"加装包"}]},{"firstLevel":"2","firstLevelName":"停售套餐","secondLevels":[{"secondLevel":"2001","secondLevelName":"移网"}]}]}}"#.utf8)
    let sections=try Section.all(indexData)
    try require(sections.count==5,"栏目数量")
    try require(sections.prefix(2).allSatisfy{$0.first.contains("停售")} && !sections.dropFirst(2).contains{$0.first.contains("停售")},"停售优先")
    try require(!sections.contains{$0.attribute=="2" && $0.a=="1" && $0.b=="1001"},"跳过主栏目本省")
    try require(sections.contains{$0.id=="1.1.1001"} && sections.contains{$0.id=="2.1.1002"} && sections.contains{$0.id=="1.1.1002"} && sections.contains{$0.id=="2.2.2001"} && sections.contains{$0.id=="1.2.2001"},"本省全国栏目")
    try require(sections.first{$0.id=="2.2.2001"}?.label=="本省 · 停售套餐 · 移网" && sections.first{$0.id=="1.1.1002"}?.label=="全国 · 套餐 · 加装包","栏目显示")
    var emptyIndexRefused=false
    do { _=try Section.all(Data(#"{"code":"0000","data":{"levelList":[]}}"#.utf8)) } catch {emptyIndexRefused=true}
    try require(emptyIndexRefused,"空栏目列表拒绝")
    let simple=(0..<8).map{Section(attribute:"2",a:"3",b:"\($0)",first:"套餐",second:"栏目\($0)")}
    var rotation=Rotation(sections:simple)
    let firstBatch=rotation.batch()
    try require(firstBatch.count==6 && firstBatch.map(\.id)==simple.prefix(6).map(\.id),"最多 6 个")
    let batchTime=Date(timeIntervalSince1970:1700000000)
    for (i,s) in firstBatch.enumerated() {
        var page=Page()
        try page.update(["id-\(s.b)":"栏目\(s.b)"],at:batchTime)
        page.attempted=batchTime.addingTimeInterval(Double(i))
        rotation.pages[s.id]=page
    }
    let secondBatch=rotation.batch()
    try require(secondBatch.count==6 && secondBatch.map(\.id)==[6,7,0,1,2,3].map{simple[$0].id},"轮转未查先补")
    for (i,s) in secondBatch.enumerated() {
        var page=rotation.pages[s.id] ?? Page()
        page.attempted=batchTime.addingTimeInterval(100+Double(i))
        rotation.pages[s.id]=page
    }
    let thirdBatch=rotation.batch()
    try require(thirdBatch.count==6 && thirdBatch.map(\.id)==[4,5,6,7,0,1].map{simple[$0].id},"轮转最久未查优先")
    var page=Page()
    let t0=Date(timeIntervalSince1970:1700000000),t1=t0.addingTimeInterval(60)
    try page.update(["a":"A","b":"B","d":"D"],at:t0)
    try require(page.added.isEmpty && page.removed.isEmpty && page.renamed.isEmpty && page.checked==t0 && page.names.count==3,"目录基线")
    page.error="旧错误"
    try page.update(["a":"A","b":"B2","c":"C"],at:t1)
    try require(page.added==["c"] && page.removed==["d":"D"] && page.renamed==["b"] && page.names["b"]=="B2" && page.checked==t1 && page.error.isEmpty,"目录差量")
    let held=page.names,checkedAt=page.checked
    var emptyPageRefused=false
    do { try page.update([:],at:t1.addingTimeInterval(60)) } catch {emptyPageRefused=true}
    try require(emptyPageRefused && page.names==held && page.checked==checkedAt,"空目录保护")

    // v1.1 设为我的资费、名称持久化、旧版兼容
    let stop=Listing(city:c.name,attribute:"2",first:"停售套餐",second:"移网",key:"OLDKEY",title:"广东流量王黄金尊享版280")
    let stopPlan=stop.plan(["reportNo":"OLD1","name":"广东流量王黄金尊享版280","codeType":"套餐","feesStandard":"999","feeUnit":"元/月","commonData":"300","dataUnit":"GB","startDate":"20200101","endDate":"20241231","_loaded":"1"])
    try require(stopPlan.status=="停售" && stopPlan.listingOnly==false && !stopPlan.eligible(day),"停售目录详情")
    var baseRule=Rule()
    baseRule.name="旧资费";baseRule.percent=88;baseRule.ceiling=120;baseRule.hours=6;baseRule.all=true
    let updated=tariffUpdate(stopPlan,base:baseRule)
    try require(updated?.name=="广东流量王黄金尊享版280" && updated?.price==999 && updated?.volume==300 && updated?.percent==88 && updated?.ceiling==120 && updated?.hours==6 && updated?.all==true,"设为我的资费字段")
    if let normal=tariffUpdate(plan("59","290","z"),base:Rule()) {
        try require(normal.name=="离线验证" && normal.price==59 && normal.volume==290 && normal.percent==90 && normal.hours==2 && normal.ceiling==nil && !normal.all,"在售套餐设为我的资费")
    } else {throw Issue("在售套餐设为我的资费失败")}
    var noPrice=stopPlan;noPrice.raw["feeUnit"]="元/年"
    var noData=stopPlan;noData.raw["commonData"]="0"
    try require(tariffUpdate(noPrice,base:baseRule)==nil && tariffUpdate(noData,base:baseRule)==nil,"缺月租或流量转预填")
    let pf=prefill(for:stopPlan,from:baseRule)
    let pfMissing=prefill(for:noPrice,from:baseRule)
    try require(pf.name=="广东流量王黄金尊享版280" && pf.fee=="999" && pf.volume=="300" && pfMissing.name==pf.name && pfMissing.fee=="" && pfMissing.volume=="300","设为我的资费预填")
    var mine=Database()
    var mineMarket=Market()
    _=try mineMarket.merge([base.raw],city:c,day:day,rule:regular,now:now)
    mine.markets[c.key]=mineMarket
    let beforeActive=mineMarket.active,beforeSeen=mineMarket.seen,beforePlans=mine.plans
    if let updated {mine.rule=updated}
    try require(mine.market(c).active==beforeActive && mine.market(c).seen==beforeSeen && mine.plans==beforePlans && mine.events.isEmpty,"设定资费不进入在列")
    var guardMarket=mineMarket,rejected=false
    do { _=try guardMarket.merge([stopPlan.raw],city:c,day:day,rule:regular,now:now) } catch {rejected=true}
    try require(rejected && guardMarket.active==beforeActive,"停售目录项不并入在列")
    var named=regular;named.name="广东流量王黄金尊享版280"
    let namedCopy=try JSONDecoder().decode(Rule.self,from:JSONEncoder().encode(named))
    try require(namedCopy.name=="广东流量王黄金尊享版280" && namedCopy.price==regular.price && namedCopy.volume==regular.volume && namedCopy.percent==regular.percent && namedCopy.hours==regular.hours && namedCopy.all==regular.all,"规则名称持久化")
    var modern=Database()
    if let updated {modern.rule=updated} else {modern.rule=named}
    var modernRot=Rotation(sections:simple)
    modernRot.pages[simple[0].id]=rotation.pages[simple[0].id] ?? Page()
    var rotations=modern.rotations ?? [:]
    rotations[c.key]=modernRot
    modern.rotations=rotations
    let modernCopy=try JSONDecoder().decode(Database.self,from:JSONEncoder().encode(modern))
    try require(modernCopy.rule.name=="广东流量王黄金尊享版280" && modernCopy.rotation(c).sections.count==8 && modernCopy.rotation(c).pages[simple[0].id]?.names.count==1,"v1.1 状态往返")
    let legacy=Data(#"{"rule":{"price":58,"volume":280,"percent":90,"hours":2,"ceiling":null,"all":false},"markets":{"gz":{"seen":{"24GD300307":{"city":"广州","raw":{"reportNo":"24GD300307","name":"离线验证","codeType":"套餐","feesStandard":"999","feeUnit":"元/月","commonData":"300","dataUnit":"GB"}}},"active":["24GD300307"],"success":null,"due":0,"failure":"","count":286,"failures":0}},"events":[],"blocked":0,"visitor":"LEGACYID"}"#.utf8)
    let legacyCopy=try JSONDecoder().decode(Database.self,from:legacy)
    try require(legacyCopy.rule.name==nil && legacyCopy.rule.price==58 && legacyCopy.rotations==nil && legacyCopy.rotation(cities[0]).summary=="扩展目录待查" && legacyCopy.visitor=="LEGACYID" && legacyCopy.market(cities[0]).active.contains("24GD300307") && legacyCopy.plans.first?.price==999,"v1.0 旧版状态兼容")
    print("PASS v1.1 栏目去重与状态、目录拒绝、轮询栏目批次差量、设为我的资费、名称持久化、旧版兼容")

    // v1.2 版本号格式化与缺省兜底
    let fullVersion=VersionInfo(["CFBundleShortVersionString":"1.2","CFBundleVersion":"12"])
    try require(fullVersion.shortVersion=="1.2" && fullVersion.build=="12" && fullVersion.shortLabel=="v1.2" && fullVersion.fullLabel=="v1.2 (12)" && fullVersion.appLabel=="资费哨 v1.2 (12)","版本格式化")
    let paddedVersion=VersionInfo(["CFBundleShortVersionString":" 1.2\n","CFBundleVersion":" 12 "])
    try require(paddedVersion.shortVersion=="1.2" && paddedVersion.build=="12" && paddedVersion.fullLabel=="v1.2 (12)","版本空白修剪")
    let noBuild=VersionInfo(["CFBundleShortVersionString":"1.2"])
    try require(noBuild.shortLabel=="v1.2" && noBuild.fullLabel=="v1.2" && noBuild.appLabel=="资费哨 v1.2","缺构建号兜底")
    let noShort=VersionInfo(["CFBundleVersion":"12"])
    try require(noShort.shortLabel=="版本未知" && noShort.fullLabel=="版本未知 (12)" && noShort.appLabel=="资费哨 版本未知 (12)","缺短版本兜底")
    let emptyInfo=VersionInfo([:]),nonApp=VersionInfo(nil)
    try require(emptyInfo.shortLabel=="版本未知" && emptyInfo.fullLabel=="版本未知" && emptyInfo.appLabel=="资费哨 版本未知","缺字段兜底")
    try require(nonApp==emptyInfo && VersionInfo(["CFBundleShortVersionString":" ","CFBundleVersion":""]).fullLabel=="版本未知","非 .app 环境与空值兜底")
    if let bundled=Bundle.main.infoDictionary,(bundled["CFBundleShortVersionString"] != nil || bundled["CFBundleVersion"] != nil) {
        let running=VersionInfo.current()
        try require(running.shortVersion=="1.2" && running.build=="12" && running.appLabel=="资费哨 v1.2 (12)","应用包版本一致")
    }
    try require(!VersionInfo.current().shortLabel.isEmpty && !VersionInfo.current().fullLabel.isEmpty,"当前版本标签非空")
    print("PASS v1.2 版本号格式化、空白修剪、缺构建/缺字段与非 .app 环境兜底")
}
