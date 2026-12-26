import Foundation

struct Section:Codable,Equatable {
    let attribute,a,b,first,second:String
    var id:String {attribute+"."+a+"."+b}
    var label:String {scopeName(attribute)+" · "+first+" · "+second}
    static func all(_ index:Data)throws->[Section] {
        guard let levels=try payload(index)["levelList"] as? [Object],!levels.isEmpty else{throw Issue("栏目缺失")}
        var result=[Section]()
        for level in levels {
            guard let a=level["firstLevel"] as? String,validID(a),
                  let first=level["firstLevelName"] as? String,!first.isEmpty,
                  let children=level["secondLevels"] as? [Object],!children.isEmpty else{throw Issue("一级栏目异常")}
            for child in children {
                guard let b=child["secondLevel"] as? String,validID(b),
                      let second=child["secondLevelName"] as? String,!second.isEmpty else{throw Issue("二级栏目异常")}
                for attr in ["2","1"] {
                    if attr=="2" && a=="1" && b=="1001" {continue}
                    result.append(Section(attribute:attr,a:a,b:b,first:first,second:second))
                }
            }
        }
        try require(Set(result.map(\.id)).count==result.count,"栏目重复")
        return result.filter{$0.first.contains("停售")}+result.filter{!$0.first.contains("停售")}
    }
    func load(_ c:City,read:Read) async throws->Fields {
        let form="tariffAttributes=\(attribute)&firstLevel=\(a)&secondLevel=\(b)&"+c.area
        let data=try payload(try await read(c.key+id,"threeLevelName",form))
        guard let rows=data["dataList"] as? [Object] else{throw Issue("目录格式异常")}
        var entries=Fields()
        for row in rows {
            guard let key=row["id"] as? String,validID(key),let name=row["name"] as? String,!name.isEmpty,
                  entries[key]==nil || entries[key]==name else{throw Issue("目录标识异常或冲突")}
            entries[key]=name
        }
        return entries
    }
}

struct Page:Codable {
    var names=Fields()
    var checked:Date?
    var attempted=Date.distantPast
    var error=""
    var added=Set<String>(),removed=Fields(),renamed=Set<String>()
    mutating func update(_ values:Fields,at now:Date)throws {
        try require(names.isEmpty || !values.isEmpty,"返回空目录，保留旧记录")
        added=checked==nil ? []:Set(values.keys).subtracting(names.keys)
        removed=names.filter{values[$0.key]==nil}
        renamed=Set(values.keys.filter{names[$0] != nil && names[$0] != values[$0]})
        names=values
        checked=now
        error=""
    }
}
struct Rotation:Codable {
    var sections=[Section]()
    var pages=[String:Page]()
    var failure=""
    var summary:String {
        let seen=sections.compactMap{pages[$0.id]}
        let errors=seen.filter{!$0.error.isEmpty}.count
        let n=seen.filter{$0.checked != nil}.count
        if sections.isEmpty {return failure.isEmpty ? "扩展目录待查":failure}
        return "扩展目录 \(n)/\(sections.count)"+(n<sections.count ? " 未查完":"")+(errors>0 ? " · \(errors) 失败":"")+(failure.isEmpty ? "":" · "+failure)
    }
    func listings(_ c:City)->[Listing] {
        sections.flatMap { s -> [Listing] in
            guard let page=pages[s.id] else{return []}
            return page.names.map{Listing(city:c.name,attribute:s.attribute,first:s.first,second:s.second,key:$0.key,title:$0.value)}
        }
    }
    func batch()->[Section] {
        sections.enumerated().sorted { x,y in
            let a=pages[x.element.id]?.attempted ?? .distantPast,b=pages[y.element.id]?.attempted ?? .distantPast
            return a==b ? x.offset<y.offset:a<b
        }.prefix(6).map(\.element)
    }
}

extension Monitor {
    func rotate(_ c:City,index:Data,client:Client,cli:Bool) async throws ->Bool {
        var rotation=db.rotation(c)
        var ok=true
        do {
            rotation.sections=try Section.all(index)
            rotation.failure=""
            for s in rotation.batch() {
                progress=c.name+" · "+s.label
                var page=rotation.pages[s.id] ?? Page()
                page.attempted=Date()
                do {
                    let values=try await s.load(c){_,path,form in try await client.post(path,form)}
                    try page.update(values,at:Date())
                } catch {
                    ok=false
                    page.error=webFailure(error)
                }
                rotation.pages[s.id]=page
                if cli {print(c.name,s.label,page.names.count,"新增",page.added.count,"移出",page.removed.count,"改名",page.renamed.count,page.error)}
                if db.blocked>Date(){break}
            }
        }catch{ok=false;rotation.failure=webFailure(error)}
        var next=db
        var all=next.rotations ?? [:]
        all[c.key]=rotation
        next.rotations=all
        try store(next)
        if cli {print(c.name,rotation.summary)}
        return ok
    }
}
