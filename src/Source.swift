import Foundation

let site = "https://imgxx.client.10010.com/zifeizhuanquwt/index.html#/"
let api = "https://mxx.client.10010.com/servicequerybusiness/queryTariffNew/"
struct City {
    let key, name, province, p, c: String
    var area:String { "provinceId=\(p)&cityId=\(c)" }
}
let cities = [City(key:"gz",name:"广州",province:"广东",p:"051",c:"510"),
              City(key:"hz",name:"杭州",province:"浙江",p:"036",c:"360")]
struct Issue: LocalizedError {
    let message:String
    var pause:Double
    init(_ message:String,_ pause:Double = 0){self.message=message;self.pause=pause}
    var errorDescription:String? {message}
}
func require(_ ok:Bool,_ message:String) throws { if !ok {throw Issue(message)} }
func stamp(_ date:Date, _ fmt:String = "MM-dd HH:mm") -> String {
    let f=DateFormatter()
    f.locale=Locale(identifier:"en_US_POSIX")
    f.timeZone=TimeZone(identifier:"Asia/Shanghai")
    f.dateFormat=fmt
    return f.string(from:date)
}
func makeID()->String {
    String((0..<16).map{_ in "ABCDEFGHIJKLMNOPQRSTUVWXYZ123456789".randomElement()!}) + stamp(Date(),"yyyyMMddHHmmssSSS")
}
typealias Object = [String:Any]
typealias Fields = [String:String]
func payload(_ data:Data)throws->Object {
    let prefix=String(decoding:data.prefix(600),as:UTF8.self)
    guard let obj=try? JSONSerialization.jsonObject(with:data) as? Object,
          obj["code"] as? String == "0000",let v=obj["data"] as? Object else {
        if ["频繁","限流","过快","超限","请求过多","操作频率","访问频率","限频","风控","稍后再试","访问受限","验证码","too many","429","繁忙","访问次数"].contains(where:{prefix.localizedCaseInsensitiveContains($0)}) {
            throw Issue("官网限流或访问受限，已停止本轮",7200)
        }
        if let body=try? JSONSerialization.jsonObject(with:data) as? Object {
            let message=(body["msg"] as? String) ?? (body["desc"] as? String) ?? "无数据"
            throw Issue("官网返回异常 "+String(message.prefix(80)),7200)
        }
        throw Issue("官网返回内容无法识别，暂停本轮",7200)
    }
    return v
}
final class Client:NSObject,URLSessionTaskDelegate,@unchecked Sendable {
    let id:String
    var last=Date.distantPast
    init(_ id:String){self.id=id}
    private lazy var session:URLSession = {
        let cfg=URLSessionConfiguration.ephemeral
        cfg.httpCookieStorage=nil
        cfg.urlCredentialStorage=nil
        cfg.urlCache=nil
        cfg.timeoutIntervalForResource=30
        return URLSession(configuration:cfg,delegate:self,delegateQueue:nil)
    }()
    func urlSession(_ session:URLSession, task:URLSessionTask, willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest, completionHandler:@escaping (URLRequest?)->Void){completionHandler(nil)}
    func close(){session.finishTasksAndInvalidate()}
    func post(_ path:String,_ args:String) async throws -> Data {
        let delay=1.5+last.timeIntervalSinceNow
        if delay>0 {try await Task.sleep(nanoseconds:UInt64(delay*1e9))}
        var q=URLRequest(url:URL(string:api+path)!,timeoutInterval:16)
        q.httpMethod="POST"
        q.setValue("application/x-www-form-urlencoded",forHTTPHeaderField:"Content-Type")
        q.setValue("https://imgxx.client.10010.com",forHTTPHeaderField:"Origin")
        q.setValue("https://imgxx.client.10010.com/",forHTTPHeaderField:"Referer")
        q.httpBody=Data("duanlianjieabc=&channelCode=&serviceType=&saleChannel=&externalSources=&contactCode=&version=WT&\(args)&behaviorId=\(id)".utf8)
        defer {last=Date()}
        let (body,response)=try await session.data(for:q)
        guard let h=response as? HTTPURLResponse else {throw Issue("缺少 HTTP 响应")}
        if [401,403,429,503].contains(h.statusCode) || h.value(forHTTPHeaderField:"Retry-After") != nil {
            let retry=h.value(forHTTPHeaderField:"Retry-After") ?? ""
            let f=DateFormatter();f.locale=Locale(identifier:"en_US_POSIX");f.dateFormat="EEE, dd MMM yyyy HH:mm:ss zzz"
            throw Issue("HTTP \(h.statusCode) 受限，停止本轮",max(7200,Double(retry) ?? f.date(from:retry)?.timeIntervalSinceNow ?? 0))
        }
        if h.statusCode != 200 {throw Issue("HTTP \(h.statusCode)，暂停本轮",7200)}
        return body
    }
}
typealias Read = (String,String,String) async throws -> Data
func outsideCity(_ scope:String, target:String, places:[String])->Bool {
    let named=places.filter{!$0.isEmpty && scope.contains($0)}
    if named.contains(target) {
        return ["不含","不包括","不适用","除"].contains{scope.contains($0+target)}
    }
    guard !named.isEmpty else{return false}
    return !["不含","不包括","不适用","除外"].contains(where:scope.contains)
}
func collect(_ city:City, read:Read, progress:(String)->Void) async throws -> [Fields] {
    func get(_ suffix:String,_ path:String,_ form:String) async throws ->Object {
        do {
            return try payload(try await read(city.key+suffix,path,form))
        } catch {
            throw Issue("\(city.name) · \(suffix) · "+error.localizedDescription,(error as? Issue)?.pause ?? 0)
        }
    }
    let index=try await get("Index","indexData",city.area)
    guard let provinces=index["provinceList"] as? [Object],
          provinces.contains(where:{ $0["provCode"] as? String == city.p && $0["provName"] as? String == city.province && $0["cityCode"] as? String == city.c && $0["cityName"] as? String == city.name }),
          let levels=index["levelList"] as? [Object],
          let first=levels.first(where:{$0["firstLevelName"] as? String=="套餐"}),
          let second=(first["secondLevels"] as? [Object])?.first(where:{$0["secondLevelName"] as? String=="移网"}),
          let a=first["firstLevel"] as? String,let b=second["secondLevel"] as? String,a=="1",b=="1001"
    else {throw Issue("官网省份或套餐分类改变")}
    let list=try await get("City","cityList","provinceCode="+city.p)
    guard let rows=list["cityList"] as? [Object],rows.contains(where:{$0["cityName"] as? String==city.name && $0["cityCode"] as? String==city.c}) else {throw Issue("城市校验失败")}
    let places=rows.compactMap{$0["cityName"] as? String}
    let menu=try await get("Menu","threeLevelName","tariffAttributes=2&firstLevel=\(a)&secondLevel=\(b)&"+city.area)
    guard let items=menu["dataList"] as? [Object], !items.isEmpty else {throw Issue("空目录")}
    let ids=items.compactMap{$0["id"] as? String}
    try require(Set(ids).count==items.count && ids.allSatisfy{$0.range(of:"^[a-zA-Z0-9-]+$",options:.regularExpression) != nil},"目录标识异常")
    var result=[Fields]()
    for start in stride(from:0,to:ids.count,by:10) {
        let end=min(start+10,ids.count)
        progress("\(city.name)  ·  \(start) / \(ids.count)")
        let d=try await get(String(start/10),"operateData/"+ids[start..<end].joined(separator:"_"),"page=1&size=10&"+city.area)
        guard let details=d["detailList"] as? [Object],!details.isEmpty else {throw Issue("详情为空")}
        let names=items[start..<end].compactMap{$0["name"] as? String}
        try require(names.count==end-start && names.sorted()==details.compactMap{$0["name"] as? String}.sorted(),"第 \(start/10+1) 批详情与目录不符")
        for row in details {
            var fields=row.compactMapValues{ $0 as? String ?? ($0 as? NSNumber)?.stringValue }
            try require(fields["reportNo"]?.isEmpty==false && fields["name"]?.isEmpty==false,"缺少编号或名称")
            try require(fields["codeType"]=="套餐","官网类别异常，未更新")
            for key in ["startDate","endDate"] {
                guard let v=fields[key], v.range(of:"^[0-9]{8}$",options:.regularExpression) != nil else {
                    throw Issue("官网销售日期缺失或格式异常")
                }
            }
            if outsideCity(fields["useScope"] ?? "",target:city.name,places:places) {
                fields["_region"]="outside"
            }
            result.append(fields)
        }
    }
    return result
}
