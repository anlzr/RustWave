import Foundation
@main struct StreamTests {
    static func main()throws{
        let full:JSON=["format":["protocol":"hls","mime_type":"audio/mp4"],"preset":"aac_160k"]
        let low:JSON=["format":["protocol":"hls","mime_type":"audio/mp4"],"preset":"aac_96k"]
        var clip=full;clip["snipped"]=true
        let other:JSON=["format":["protocol":"hls","mime_type":"audio/ogg; codecs=opus"]]
        func track(_ variants:[JSON])->JSON {["media":["transcodings":variants]]}
        for (value,name) in [(track([clip]),"previewOnly"),(track([]),"noStreams"),(track([other]),"unsupportedFormat"),(["policy":"BLOCK"] as JSON,"restricted")] {
            do {
                _=try Cloud.candidates(value,quality:.best)
                fatalError("Unavailable variant selected")
            }catch{precondition(Diagnostics.code(error)==name)}
        }
        let protected:JSON=["format":["protocol":"cbc-encrypted-hls","mime_type":"audio/mp4"]]
        do {
            _=try Cloud.candidates(track([protected]),quality:.best)
            fatalError("Unsupported stream selected")
        }catch{precondition(Diagnostics.code(error)=="protectedStream" && (error as? StreamIssue)?.unavailable==true && !StreamIssue.canRetry(error))}
        let mixed=try Cloud.candidates(track([protected,low]),quality:.best)
        precondition(mixed.count==1 && mixed[0]["preset"] as? String=="aac_96k")
        let best=try Cloud.candidates(track([clip,other,low,full]),quality:.best)
        let economy=try Cloud.candidates(track([full,low]),quality:.economy)
        precondition(best.count==2 && best[0]["preset"] as? String=="aac_160k")
        precondition(economy[0]["preset"] as? String=="aac_96k")
        precondition(StreamIssue.canRetry(StreamIssue.http(503)) && StreamIssue.canRetry(URLError(.timedOut)))
        precondition(!StreamIssue.canRetry(StreamIssue.http(429)) && !StreamIssue.canRetry(StreamIssue.preview))
        print("PASS quality, preview, restriction, missing streams, unsupported formats and transient errors")
    }
}
