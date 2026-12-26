import Foundation

func scopeName(_ attribute:String)->String { attribute=="2" ? "本省":(attribute=="1" ? "全国":"本省、全国均返回") }
func validID(_ id:String)->Bool {
    !id.isEmpty && id.count<=160 && id.utf8.allSatisfy {
        (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0==45
    }
}

struct Listing:Codable,Equatable,Identifiable {
    let city,first,second,key,title:String
    var attribute:String
    init(city:String,attribute:String,first:String,second:String,key:String,title:String){
        self.city=city;self.attribute=attribute;self.first=first;self.second=second;self.key=key;self.title=title
    }
    var id:String { [city,attribute,first,second,key].joined(separator:"|") }
    func plan(_ fields:Fields = [:])->Plan {
        var raw=fields
        raw["name"]=fields["name"] ?? title
        raw["_menu"]=key
        raw["_scope"]=scopeName(attribute)
        raw["_first"]=first
        raw["_second"]=second
        return Plan(city:city,raw:raw)
    }
}

func distinct(_ items:[Listing])->[Listing] {
    var output=[Listing](),indices=[String:Int]()
    for item in items {
        let key=[item.city,item.first,item.second,item.key,item.title].joined(separator:"|")
        if let i=indices[key] {
            if output[i].attribute != item.attribute {output[i].attribute="both"}
        }else{indices[key]=output.count;output.append(item)}
    }
    return output
}

extension Plan {
    var listingOnly:Bool {raw["_menu"] != nil && raw["_loaded"] == nil}
    var category:String {
        [raw["_scope"] ?? "本省",raw["_first"] ?? "套餐",raw["_second"] ?? "移网"].joined(separator:" · ")
    }
    var status:String {
        let day=stamp(Date(),"yyyyMMdd")
        if (raw["_first"] ?? "").contains("停售") || ["停售","已下架","停止销售"].contains(where:(name+(raw["useScope"] ?? "")).contains) {return "停售"}
        guard let end=raw["endDate"],let start=raw["startDate"],
              [start,end].allSatisfy({$0.range(of:"^[0-9]{8}$",options:.regularExpression) != nil}),start<=end else{return "销售状态未知"}
        if end<day {return "已过销售期"}
        return start>day ? "未到销售期":"销售期内"
    }
}

func searchMenu(_ city:City,_ attribute:String,_ word:String,read:Read) async throws -> [Listing] {
    let encoded=word.addingPercentEncoding(withAllowedCharacters:CharacterSet(charactersIn:"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~"))!
    let form="tariffAttributes=\(attribute)&name=\(encoded)&startFee=&endFee=&"+city.area
    let data=try payload(try await read(city.key+attribute,"TariffMenuDataRetrieval",form))
    guard let rows=data["tariffList"] as? [Object] else {throw Issue("官网未返回有效关键词列表")}
    var found=[Listing](),seen=[String:Listing]()
    for row in rows {
        let id=(row["id"] as? String).flatMap{$0.isEmpty ? nil:$0} ?? row["idThird"] as? String ?? ""
        guard validID(id),let title=row["title"] as? String,!title.isEmpty else {throw Issue("搜索标识或名称异常")}
        func label(_ key:String)->String {
            guard let value=row[key] as? String,!value.isEmpty else{return "未知"}
            return value
        }
        let item=Listing(city:city.name,attribute:attribute,first:label("firstLevel"),second:label("secondLevel"),key:id,title:title)
        if let old=seen[item.id] {try require(old==item,"同一目录标识对应多个名称");continue}
        seen[item.id]=item
        found.append(item)
    }
    for key in ["total","totalCount"] {
        if let value=data[key] {try require(Int(String(describing:value))==rows.count,"官网结果未返回完整")}
    }
    return found
}

func readDetails(_ item:Listing,read:Read) async throws -> [Plan] {
    guard let city=cities.first(where:{$0.name==item.city}),validID(item.key) else{throw Issue("城市或标识异常")}
    let data=try payload(try await read(city.key,"operateData/"+item.key,"page=1&size=10&"+city.area))
    guard let rows=data["detailList"] as? [Object],!rows.isEmpty else{throw Issue("未返回详情")}
    var result=[Plan]()
    for row in rows {
        var fields=row.compactMapValues{$0 as? String ?? ($0 as? NSNumber)?.stringValue}
        try require(fields["name"]==item.title,"详情名称与目录不一致，请重新查询")
        fields["_loaded"]="1"
        let p=item.plan(fields)
        if !result.contains(p){result.append(p)}
    }
    return result
}

extension Monitor {
    func webFailure(_ error:Error)->String {
        let pause=(error as? Issue)?.pause ?? 0
        if pause>0 {
            var next=db
            next.blocked=Date().addingTimeInterval(pause)
            do {try store(next)} catch {db=next;problem="退避保存失败 · "+error.localizedDescription}
        }
        return error.localizedDescription
    }
    func search(_ input:String,city selection:String,cli:Bool=false) async ->Bool {
        let word=input.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !word.isEmpty,progress.isEmpty else{return false}
        results=[]
        details=[:]
        lookup="“"+word+"” · "+selection
        queryState="未查完"
        let client=Client(db.visitor)
        client.last=lastRequest
        defer{progress="";finish(client)}
        let targets=cities.filter{selection=="双城" || $0.name==selection}
        var done=0,errors=[String]()
        let total=targets.count*2
        outer: for c in targets {
            for attr in ["2","1"] {
                let label=c.name+" · "+scopeName(attr)
                if db.blocked>Date(){errors.append("退避至 "+stamp(db.blocked));break outer}
                progress="官网全栏目 · "+label
                do {
                    let batch=try await searchMenu(c,attr,word){_,path,form in try await client.post(path,form)}
                    results=distinct(results+batch)
                    done+=1
                    if cli {
                        print(label,"目录",batch.count)
                        
                    }
                }catch{
                    errors.append(label+" 失败 · "+webFailure(error))
                    if db.blocked>Date(){break outer}
                }
            }
        }
        let ok=done==total && total>0
        queryState=(ok ? "官网关键词目录已查":"未查完")+" \(done)/\(total) · \(results.count) 条 "+errors.joined(separator:"；")
        if cli {
            for entry in results {let p=entry.plan();print(p.city,p.category,p.status,p.name,entry.key)}
            print(lookup,queryState)
        }
        return ok
    }
    func expand(_ p:Plan) async {
        guard progress.isEmpty,let key=p.raw["_menu"],let scope=p.raw["_scope"] else{return}
        if db.blocked>Date(){problem="官网退避至 "+stamp(db.blocked);return}
        let item=Listing(city:p.city,attribute:scope=="本省" ? "2":(scope=="全国" ? "1":"both"),first:p.raw["_first"]!,second:p.raw["_second"]!,key:key,title:p.name)
        progress="官网详情 · "+p.name
        problem=""
        let client=Client(db.visitor)
        client.last=lastRequest
        defer{progress="";finish(client)}
        do {
            let plans=try await readDetails(item){_,path,form in try await client.post(path,form)}
            details[p.id]=plans
        }catch{problem=p.name+" · 详情失败 · "+webFailure(error)}
    }
    func finish(_ client:Client){
        lastRequest=max(lastRequest,client.last)
        client.close()
    }
}
