import Foundation
@main struct CheckLyrics {
    static func main() async throws {
        let parsed=Lyrics.parse("[offset:+250]\n[00:01.25][00:09.250]One\n[00:03,250]Two\n[00:07.250]\n[00:03.250]Again")
        precondition(parsed.map(\.time)==[1,3,7,9] && parsed[1].text=="Two\nAgain")
        let sheet=Lyrics(lines:parsed,plain:"",source:"test",link:URL(string:"https://lrclib.net")!)
        precondition(sheet.index(at:0)==nil && sheet.index(at:1)==0 && sheet.index(at:9)==3 && sheet.index(at:2.7)==0)
        let q=LyricQuery.suggested(Song(id:"1",title:"Band — Имя [prod. Test]",artist:"Uploader"))
        precondition(q.artist=="Band" && q.title=="Имя")
        precondition(q.matches("Имя (Imya)","BAND") && !q.matches("Имя (Remix)","Band") && !q.matches("Имя","Other"))
        let html=#"<div data-lyrics-container="true"><div class="LyricsHeader__Container"><div>Not included</div></div><a href="/sample">A &amp; B</a><br/>C&#33;</div><script>ignored</script><div data-lyrics-container="true">D</div>"#
        precondition(GeniusText.parse(html)=="A & B\nC!\nD")
        let record=LyricService.Match(id:1,trackName:"Имя",artistName:"Band",duration:100,syncedLyrics:"[00:02]One\n[00:06]Two",plainLyrics:"One\nTwo")
        precondition(LyricService.choose([record],query:q,seconds:102).0?.synced==true)
        let mismatched=LyricService.choose([record],query:q,seconds:155)
        precondition(mismatched.0==nil && mismatched.1?.plain=="One\nTwo")
        let directory=FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0].appendingPathComponent("RustWaveWords")
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        let id=UUID().uuidString
        let file=directory.appendingPathComponent(id+".json")
        defer {try? FileManager.default.removeItem(at:file)}
        struct Seed:Encodable {let query:LyricQuery;let lyrics:Lyrics;let saved:Date}
        try JSONEncoder().encode(Seed(query:q,lyrics:sheet,saved:Date())).write(to:file)
        let cached=try await LyricService.shared.lookup(id:id,query:q,seconds:12.5)
        precondition(cached.lines==parsed)
        print("PASS cache hit with local fixture")
        if CommandLine.arguments.count>1 {
            let text=GeniusText.parse(try String(contentsOfFile:CommandLine.arguments[1],encoding:.utf8))
            guard text.count>120,!text.contains("Contributors"),!text.contains("You might also like"),!text.contains("<script") else{throw LyricService.Failure.missing}
            print("Genius HTML OK",text.count)
        }
        print("PASS LRC, seek, offset, multiple timestamps, title/artist, duration, markup")
    }
}
