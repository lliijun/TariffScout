import Foundation
struct Entry:Codable {
    let path:String, form:String, data:Data
}
struct Snapshot:Codable {
    var day=stamp(Date(),"yyyyMMdd")
    var responses=[String:Entry]()
}
final class Capture {
    var archive=Snapshot()
    func load(_ city:City, client:Client, replay:URL?, progress:@escaping (String)->Void) async throws -> [Fields] {
        if let root=replay {
            archive=try JSONDecoder().decode(Snapshot.self,from:Data(contentsOf:root.appendingPathComponent(city.key+".json")))
        }
        return try await collect(city,read:{ [self] name,path,form in
            if replay != nil {
                guard let x=archive.responses[name],x.path==path,x.form==form else {throw Issue("快照缺失或请求不匹配 "+name)}
                return x.data
            }
            let bytes=try await client.post(path,form)
            archive.responses[name]=Entry(path:path,form:form,data:bytes)
            return bytes
        },progress:progress)
    }
}
final class Files {
    let root:URL
    var dbFile:URL {root.appendingPathComponent("state.json")}
    var archives:URL {root.appendingPathComponent("snapshots")}
    let lockFD:Int32
    init(_ dir:URL)throws {
        root=dir
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        lockFD=open(dir.appendingPathComponent("monitor.lock").path,O_RDWR|O_CREAT,0o600)
        guard lockFD>=0,flock(lockFD,LOCK_EX|LOCK_NB)==0 else{throw Issue("数据目录不可写或正由其他进程使用")}
    }
    deinit {close(lockFD)}
    func load()throws->Database {
        if !FileManager.default.fileExists(atPath:dbFile.path){return Database()}
        return try JSONDecoder().decode(Database.self,from:Data(contentsOf:dbFile))
    }
    func save(_ db:Database)throws {try JSONEncoder().encode(db).write(to:dbFile,options:.atomic)}
    func save(_ archive:Snapshot,_ c:City)throws {
        try FileManager.default.createDirectory(at:archives,withIntermediateDirectories:true)
        try JSONEncoder().encode(archive).write(to:archives.appendingPathComponent(c.key+".json"),options:.atomic)
    }
}
@MainActor final class Monitor:ObservableObject {
    @Published var db:Database
    @Published var progress=""
    @Published var problem=""
    @Published var note=""
    @Published var results=[Listing]()
    @Published var lookup=""
    @Published var queryState="输入关键词并提交，查询所选城市本省及全国全部栏目"
    @Published var details=[String:[Plan]]()
    var lastRequest=Date.distantPast
    let files:Files
    init(_ dir:URL)throws {
        files=try Files(dir)
        db=try files.load()
    }
    func store(_ next:Database)throws {
        try files.save(next)
        db=next
    }
    func configure(_ r:Rule)throws {
        var next=db
        next.rule=r
        if r.hours != db.rule.hours {
            for city in cities {
                var m=db.market(city)
                if let success=m.success,m.failure.isEmpty {
                    m.due=success.addingTimeInterval(r.hours*3600)
                    next.markets[city.key]=m
                }
            }
        }
        try store(next)
    }
    @discardableResult
    func check(force:Bool,replay:URL?=nil,cli:Bool=false,notice:([Change])->Void={_ in}) async -> Bool {
        guard progress.isEmpty else{return false}
        if db.blocked>Date(),replay==nil {
            if force {problem="官网退避中，最早 "+stamp(db.blocked)+" 再查";if cli {print(problem)}}
            return false
        }
        let targets=cities.filter{force || db.market($0).due<=Date()}
        if targets.isEmpty{return true}
        problem=""
        let client=Client(db.visitor)
        client.last=lastRequest
        defer {progress="";finish(client)}
        var ok=true
        for c in targets {
            progress=c.name+" · 核对地区与分类"
            let capture=Capture()
            do {
                let rows=try await capture.load(c,client:client,replay:replay,progress:{ [weak self] msg in
                    Task { @MainActor [weak self] in
                        if self?.progress.hasPrefix(c.name)==true { self?.progress=msg }
                    }
                })
                var next=db,m=db.market(c)
                let baseline=m.success==nil
                if replay==nil {capture.archive.day=stamp(Date(),"yyyyMMdd")}
                let changes=try m.merge(rows,city:c,day:capture.archive.day,rule:db.rule,now:Date())
                next.markets[c.key]=m
                next.events.insert(contentsOf:changes,at:0)
                if replay==nil {try files.save(capture.archive,c)}
                try store(next)
                let alerts=changes.filter(\.alert)
                if cli {
                    let hits=m.active.compactMap{m.seen[$0]}.filter{db.rule.matches($0)}
                    print("\(c.name) \(c.p)/\(c.c) 本省·套餐·移网 \(capture.archive.day) 详情 \(rows.count) 在列 \(m.active.count) 命中 \(hits.count) \(baseline ? "静默基线":"增量") 变化 \(changes.count) 提醒 \(alerts.count)")
                    for p in hits.sorted(by:{$0.no<$1.no}) {print(p.no,p.name,p.summary)}
                }
                if !alerts.isEmpty && !cli {notice(alerts)}
                if replay==nil,let index=capture.archive.responses[c.key+"Index"] {
                    if try await !rotate(c,index:index.data,client:client,cli:cli){ok=false}
                    if db.blocked>Date(){problem="官网退避至 "+stamp(db.blocked);break}
                }
            } catch {
                ok=false
                var next=db
                next.fail(c,error,now:Date())
                if cli {print(c.name,"失败",error.localizedDescription,"保留",db.market(c).active.count)}
                do {try store(next)} catch {
                    db=next
                    problem="保存失败 · "+error.localizedDescription
                    if cli {print(problem)}
                    break
                }
                if db.blocked>Date() {problem="官网退避至 "+stamp(db.blocked);break}
            }
        }
        return ok
    }
}
