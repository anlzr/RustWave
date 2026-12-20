import Foundation
@main struct OfflineTest {
    static func main() throws {
        let fm=FileManager.default
        let base=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:base,withIntermediateDirectories:false)
        defer {try? fm.removeItem(at:base)}
        let root=base.appendingPathComponent("library")
        let store=OfflineStore(root:root)
        let song=Song(id:"42",title:"Test",artist:"Artist")
        let audio=Data([1,2,3,4]),art=Data([0xff,0xd8,0xff,0xd9])
        let source=base.appendingPathComponent("sample.wav")
        try audio.write(to:source)
        let item=try store.install(song,from:source,ext:"wav",jpeg:art)
        let restored=try OfflineStore(root:root).read()
        let bytes=try Data(contentsOf:store.audio(item))
        let cover=try Data(contentsOf:store.cover(item.id))
        precondition(restored.count==1 && restored[0].song==song && bytes==audio && cover==art)
        let partial=store.folder(".partial-"+UUID().uuidString)
        try fm.createDirectory(at:partial,withIntermediateDirectories:false)
        let after=try store.read()
        precondition(after.count==1 && !fm.fileExists(atPath:partial.path))
        precondition(!OfflineStore.valid("../42"))
        let denied:JSON=["downloadable":false]
        precondition((try? Original.permitted(denied)) == nil)
        let permitted:JSON=["downloadable":true,"original_format":"wav"]
        let original=try Original.resolve(Data(#"{"redirectUri":"https://dl.sndcdn.com/test"}"#.utf8),metadata:permitted)
        precondition(original.ext=="wav")
        precondition((try? Original.resolve(Data(#"{"redirectUri":"https://dl.sndcdn.com.invalid/test"}"#.utf8),metadata:permitted))==nil)
        try store.remove("42")
        let remaining=try store.read()
        precondition(remaining.isEmpty && !fm.fileExists(atPath:store.cover(item.id).path))
        print("PASS offline restore, artwork, incomplete cleanup, source permission, URL checks, delete")
    }
}
