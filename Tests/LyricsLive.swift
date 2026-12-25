import Foundation
@main struct LiveCheck {
    static func main() async {
        let cache=FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0].appendingPathComponent("RustWaveWords")
        for (artist,name,duration) in [("WHITENER","4ever [prod. trench + bogdancholo]",106.953),("Земфира","Ромашки",204.0)] {
            let id=UUID().uuidString
            defer {try? FileManager.default.removeItem(at:cache.appendingPathComponent(id+".json"))}
            let query=LyricQuery.suggested(Song(id:id,title:name,artist:artist))
            do {
                let found=try await LyricService.shared.lookup(id:id,query:query,seconds:duration)
                precondition(found.synced)
                guard FileManager.default.fileExists(atPath:cache.appendingPathComponent(id+".json").path) else{throw LyricService.Failure.missing}
                let cached=try await LyricService.shared.lookup(id:id,query:query,seconds:duration)
                precondition(found.lines==cached.lines)
                print(artist,query.title,"synced lines:",found.lines.count,"cache OK")
            }catch {print("LRCLIB unavailable",error.localizedDescription)}
            do {
                let plain=try await LyricService.shared.genius(query)
                print(artist,"Genius chars:",plain?.plain.count ?? 0)
            }catch {print("Genius unavailable, use in-app web view")}
        }
    }
}
