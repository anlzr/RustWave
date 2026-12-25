import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
actor LyricService {
    static let shared=LyricService()
    private let session:URLSession = {
        let config=URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies=false
        config.timeoutIntervalForRequest=9
        config.timeoutIntervalForResource=15
        return URLSession(configuration:config)
    }()
    struct Match:Decodable {
        let id:Int
        let trackName:String
        let artistName:String
        let duration:Double?
        let syncedLyrics:String?
        let plainLyrics:String?
    }
    private struct Cached:Codable {
        let query:LyricQuery
        let lyrics:Lyrics
        let saved:Date
    }
    enum Failure:LocalizedError {
        case missing,unavailable
        var errorDescription:String? {
            switch self {
            case .missing:return "Точного совпадения нет. Проверьте название песни и исполнителя."
            case .unavailable:return "Не удалось получить текст. Проверьте соединение или попробуйте позже."
            }
        }
    }
    private func get(_ url:URL) async throws->Data {
        try Task.checkCancellation()
        var request=URLRequest(url:url)
        request.setValue("RustWave/1.5 (https://github.com/anlzr/RustWave)",forHTTPHeaderField:"User-Agent")
        let (data,response)=try await session.data(for:request)
        try Task.checkCancellation()
        guard (response as? HTTPURLResponse)?.statusCode==200,data.count<5_000_000,response.url?.scheme=="https",
              response.url?.host==url.host else{throw Failure.unavailable}
        return data
    }
    static func choose(_ matches:[Match],query:LyricQuery,seconds:Double)->(Lyrics?,Lyrics?) {
        var synced:Lyrics?,plain:Lyrics?
        func delta(_ item:Match)->Double {abs((item.duration ?? 0)-seconds)}
        for item in matches.sorted(by:{delta($0)<delta($1)}) where query.matches(item.trackName,item.artistName) {
            let url=URL(string:"https://lrclib.net/api/get/\(item.id)")!
            let text=(item.plainLyrics ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
            if plain==nil && !text.isEmpty {plain=Lyrics(lines:[],plain:text,source:"LRCLIB",link:url)}
            if let timed=item.syncedLyrics,seconds<=0 || delta(item)<=max(3,min(6,seconds*0.02)) {
                let lines=Lyrics.parse(timed)
                if !lines.isEmpty && (seconds<=0 || (lines.last?.time ?? 0)<=seconds+5) {
                    synced=Lyrics(lines:lines,plain:"",source:"LRCLIB",link:url)
                    break
                }
            }
        }
        return (synced,plain)
    }
    func lrc(_ query:LyricQuery,seconds:Double) async throws->(Lyrics?,Lyrics?) {
        var args=["track_name":query.title]
        if !query.artist.isEmpty {args["artist_name"]=query.artist}
        let url=query.url("https://lrclib.net/api/search",args)
        let matches=try JSONDecoder().decode([Match].self,from:try await get(url))
        return Self.choose(matches,query:query,seconds:seconds)
    }
    func genius(_ query:LyricQuery) async throws->Lyrics? {
        let url=query.url("https://genius.com/api/search/multi",["q":query.artist+" "+query.title])
        let json=try JSONSerialization.jsonObject(with:try await get(url)) as? [String:Any]
        guard let response=json?["response"] as? [String:Any],let groups=response["sections"] as? [[String:Any]] else{throw Failure.unavailable}
        for group in groups where group["type"] as? String=="song" {
            for hit in group["hits"] as? [[String:Any]] ?? [] {
                guard let song=hit["result"] as? [String:Any],let title=song["title"] as? String,
                      let primary=song["primary_artist"] as? [String:Any],let name=primary["name"] as? String,
                      query.matches(title,name) || query.matches(title,song["artist_names"] as? String ?? name),
                      let raw=song["url"] as? String,let page=URL(string:raw),page.scheme=="https",page.host=="genius.com",
                      page.user==nil,page.password==nil else{continue}
                let body=try await get(page)
                let text=GeniusText.parse(String(decoding:body,as:UTF8.self))
                guard !text.isEmpty else{throw Failure.unavailable}
                return Lyrics(lines:[],plain:text,source:"Genius",link:page)
            }
        }
        return nil
    }
    func lookup(id:String,query:LyricQuery,seconds:Double,refresh:Bool=false,onlyGenius:Bool=false) async throws->Lyrics {
        let directory=FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0].appendingPathComponent("RustWaveWords",isDirectory:true)
        let safeID=String(id.filter{$0.isLetter || $0.isNumber || $0=="-"}.prefix(80))
        let file=directory.appendingPathComponent(safeID+".json")
        let cached=(try? Data(contentsOf:file)).flatMap{try? JSONDecoder().decode(Cached.self,from:$0)}
        if !refresh,!onlyGenius,let cached,cached.query==query,Date().timeIntervalSince(cached.saved)<(cached.lyrics.synced ? 604800:86400) {return cached.lyrics}
        var result:Lyrics?,plain:Lyrics?,failed=false
        if !onlyGenius {
            do {(result,plain)=try await lrc(query,seconds:seconds)}
            catch {try Task.checkCancellation();failed=true}
        }
        if result==nil {
            do {result=try await genius(query)}
            catch {try Task.checkCancellation();failed=true}
        }
        try Task.checkCancellation()
        guard let found=result ?? plain else {
            if !refresh && !onlyGenius,let cached,cached.query==query {return cached.lyrics}
            throw failed ? Failure.unavailable:Failure.missing
        }
        if !onlyGenius {
            try? FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
            try? JSONEncoder().encode(Cached(query:query,lyrics:found,saved:Date())).write(to:file,options:.atomic)
        }
        return found
    }
}
