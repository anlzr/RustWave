import Foundation

// Only fixed event names and numeric codes enter the report. Never log raw error text.
final class Diagnostics: @unchecked Sendable {
    enum Event:String {
        case launch, playback, playerItem, seek, stream, account, cloud, likes, cover, importAudio
        case download, saved, cancelled, failed, storage, playlist, header, segment, aac, retry, hls, original
        case unavailable, batchUnavailable, library, batchStart, batchStop, batchEnd, batchFailed, batchSkipped, profileStream, originalFallback
    }
    static let shared=Diagnostics(defaults:.standard)
    private let lock=NSLock()
    private let defaults:UserDefaults?
    private let key="diagnosticEvents.v1"
    private var lines:[String]
    init(defaults:UserDefaults?=nil){
        self.defaults=defaults
        lines=Array((defaults?.stringArray(forKey:key) ?? []).suffix(180))
    }
    static func code(_ error:Error)->String {
        if let issue=error as? StreamIssue {return issue.diagnostic}
        let ns=error as NSError
        let domains=["NSURLErrorDomain","NSCocoaErrorDomain","NSPOSIXErrorDomain","AVFoundationErrorDomain","NSOSStatusErrorDomain","CoreMediaErrorDomain","kCFErrorDomainCFNetwork"]
        func describe(_ e:NSError)->String {
            let name=domains.contains(e.domain) ? e.domain:"app"
            return "\(name)(\(e.code))"
        }
        var result=describe(ns)
        if let underlying=ns.userInfo[NSUnderlyingErrorKey] as? NSError {result+=" cause="+describe(underlying)}
        return result
    }
    func record(_ event:Event,_ error:Error?=nil,number:Int?=nil,status:Int?=nil){
        lock.lock(); defer{lock.unlock()}
        var entry=ISO8601DateFormatter().string(from:Date())+" "+event.rawValue
        if let number {entry+=" n=\(number)"}
        if let status,(100...599).contains(status) {entry+=" HTTP \(status)"}
        if let error {entry+=" "+Self.code(error)}
        lines.append(entry)
        if lines.count>180 {lines.removeFirst(lines.count-180)}
        defaults?.set(lines,forKey:key)
    }
    func clear(){
        lock.lock();defer{lock.unlock()}
        lines=[];defaults?.removeObject(forKey:key)
    }
    func text()->String {
        lock.lock();defer{lock.unlock()}
        let version=Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "test"
        let os=ProcessInfo.processInfo.operatingSystemVersion
        return "RustWave \(version) | iOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion) | UTC\n"+lines.joined(separator:"\n")
    }
}

struct DownloadPlan {
    static func make(_ songs:[Song],excluding:Set<String>)->[Song] {
        var seen=excluding
        return songs.filter{$0.file==nil && UInt64($0.id) != nil && seen.insert($0.id).inserted}
    }
}
