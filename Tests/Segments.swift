import Foundation
@main struct SegmentTest {
 static func main() throws {
    let source=URL(string:"https://playback.media-streaming.soundcloud.cloud/test/list.m3u8")!
    let text="""
    #EXTM3U
    #EXT-X-MAP:URI="init.mp4"
    #EXTINF:10.0,
    1.m4s
    #EXTINF:2.5,
    2.m4s
    #EXT-X-ENDLIST
    """
    let plan=try SegmentPlan.parse(Data(text.utf8),base:source)
    precondition(plan.parts.count==3 && plan.duration==12.5 && plan.parts[1].path=="/test/1.m4s")
    for bad in [text.replacingOccurrences(of:"#EXT-X-ENDLIST",with:""),
                text.replacingOccurrences(of:"1.m4s",with:"https://example.org/a"),
                text.replacingOccurrences(of:"2.m4s",with:""),
                text.replacingOccurrences(of:"1.m4s",with:"#EXT-X-KEY:METHOD=AES-128\n1.m4s"),
                text.replacingOccurrences(of:"1.m4s",with:"#EXT-X-BYTERANGE:30\n1.m4s")] {
        precondition((try? SegmentPlan.parse(Data(bad.utf8),base:source))==nil)
    }
    func box(_ type:String)->Data { Data([0,0,0,8])+Data(type.utf8) }
    try SegmentPlan.validate(box("ftyp")+box("moov"),header:true)
    let segment=box("moof")+box("mdat")
    try SegmentPlan.validate(segment,header:false)
    precondition((try? SegmentPlan.validate(segment.dropLast(),header:false))==nil)
    print("PASS single rendition playlist, ordering, duration, invalid URLs, incomplete or unsupported segments")
 }
}
