import Foundation

@main struct ReportTests {
    static func main() {
        let suite="RustWave-tests-"+UUID().uuidString
        let defaults=UserDefaults(suiteName:suite)!
        defer {defaults.removePersistentDomain(forName:suite)}
        let log=Diagnostics(defaults:defaults)
        let secret="PRIVATE-ACCOUNT-TEST"
        let err=NSError(domain:secret,code:17,userInfo:[NSLocalizedDescriptionKey:"OAuth "+secret,NSUnderlyingErrorKey:NSError(domain:"NSURLErrorDomain",code:-1009,userInfo:[NSURLErrorFailingURLStringErrorKey:"https://example.com/"+secret])])
        for i in 0..<200 {log.record(.playback,number:i)}
        log.record(.segment,err,number:8,status:403)
        let report=Diagnostics(defaults:defaults).text()
        precondition(report.split(separator:"\n").count==181)
        precondition(!report.contains(secret) && !report.contains("https://"))
        precondition(report.contains("HTTP 403") && report.contains("-1009") && report.contains("segment n=8"))
        log.clear()
        precondition(Diagnostics(defaults:defaults).text().split(separator:"\n").count==1)
        func song(_ n:Int)->Song {Song(id:String(n),title:"Test",artist:"Test")}
        var local=song(9);local.file="sample.mp3"
        let likes=[song(1),song(2),song(1),song(3),local]
        let playlist=[song(4),song(5),song(4),song(2)]
        let omit:Set<String>=["2","3"]
        precondition(DownloadPlan.make(likes,excluding:omit).map(\.id)==["1"])
        precondition(DownloadPlan.make(playlist,excluding:omit).map(\.id)==["4","5"])
        print("PASS log privacy, retention, clear, likes only, isolated playlist, no duplicates or local files")
    }
}
