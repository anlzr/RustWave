// Run via Tests/likes.sh. Only the network, keychain and iOS app shell are substituted.
import Foundation
struct Song {var id:String;var file:String?=nil}
struct Problem:Error {init(_ text:String){}}
struct Vault {
    static func read()->String? {"fixture"}
    static func save(_ value:String)throws{}
}
struct Library {
    var avatar:URL?
    var profile="123",name="Demo",cloudLikes=[Song](), favorites=[Song]()
}
@MainActor final class Player {
    var lib=Library(), accountEpoch=UUID(), likesRevision=0
    var authAttempt=0
    var pendingLikes=[String:Bool]()
    var message:String?
    func info(){}
    func saved(_ s:Song)->Bool{lib.favorites.contains{$0.id==s.id}}
    func saveLocal(_ s:Song){lib.favorites.append(s)}
}
@MainActor final class Cloud {
    static let shared=Cloud()
    var fail=false,calls=[Bool]()
    func me(_ token:String) async throws ->(String,String,URL?){("123","Demo",nil)}
    func likesPage(_ path:String) async throws ->([Song],String?){
        path=="more" ? ([Song(id:"1"),Song(id:"2")],nil) : ([Song(id:"1")],"more")
    }
    func social(_ token:String,_ user:String,_ id:String,_ repost:Bool,_ remove:Bool) async throws {
        calls.append(remove)
        await Task.yield()
        if fail {throw Problem("offline")}
    }
}
@main struct LikesTest {
    @MainActor static func main() async throws {
        let p=Player(),song=Song(id:"99")
        func settle() async {while !p.pendingLikes.isEmpty {await Task.yield()}}
        try await p.syncLikes()
        precondition(p.lib.cloudLikes.map(\.id)==["1","2"])
        p.like(song);p.like(song)
        precondition(p.liked(song))
        await settle()
        precondition(p.lib.cloudLikes.first?.id=="99" && p.lib.favorites.isEmpty)
        p.like(song);await settle()
        precondition(!p.liked(song) && Cloud.shared.calls==[false,true])
        Cloud.shared.fail=true
        p.like(song);await settle()
        precondition(!p.liked(song) && p.message != nil)
        p.like(Song(id:"file",file:"sample.mp3"))
        precondition(p.lib.favorites.count==1 && Cloud.shared.calls.count==3)
        p.lib.profile="";p.like(song)
        precondition(!p.liked(song) && Cloud.shared.calls.count==3)
        print("PASS pagination, duplicate suppression, cloud like/unlike, rollback, local, signed out")
    }
}
