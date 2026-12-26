import Foundation

struct VersionInfo:Equatable,Sendable {
    let shortVersion:String
    let build:String
    init(_ info:[String:Any]?) {
        shortVersion=VersionInfo.field(info?["CFBundleShortVersionString"])
        build=VersionInfo.field(info?["CFBundleVersion"])
    }
    var shortLabel:String {shortVersion.isEmpty ? "版本未知":"v"+shortVersion}
    var fullLabel:String {shortLabel+(build.isEmpty ? "":" (\(build))")}
    var appLabel:String {"资费哨 "+fullLabel}
    static func current()->VersionInfo {VersionInfo(Bundle.main.infoDictionary)}
    private static func field(_ value:Any?)->String {
        let text=(value as? String) ?? (value as? NSNumber)?.stringValue ?? ""
        return text.trimmingCharacters(in:.whitespacesAndNewlines)
    }
}
let appVersion=VersionInfo.current()
