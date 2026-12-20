// RustWave, iOS adaptation of RustSound rc-core, 2026-12-20. GPL-3.0-only
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct Song: Codable, Identifiable, Hashable {
    let id:String, title:String, artist:String
    var art:URL? = nil, link:URL? = nil, file:String? = nil
    var seconds:Double = 0
    var author:String? = nil
}
struct Hit: Identifiable {
    let id:String, title:String, path:String
    let art:URL?
}
struct Problem: LocalizedError {
    var errorDescription:String?
    init(_ text:String){errorDescription=text}
}
struct Discovery {
    static func seeds(_ first:Song?, _ recent:[Song], _ likes:[Song], _ heard:Set<String>, _ excluded:Set<String>)->[String] {
        let fav = Set(likes.map(\.id))
        var ids = [String]()
        func add(_ t:Song) {
            if t.file == nil && !ids.contains(t.id) && !excluded.contains(t.id) && ids.count < 4 {ids.append(t.id)}
        }
        if let first {add(first)}
        for t in recent.prefix(40) where fav.contains(t.id) && ids.count < 3 {add(t)}
        for t in recent.prefix(25) where heard.contains(t.id) {add(t)}
        for t in likes {add(t)}
        return ids
    }
}
typealias JSON = [String:Any]
enum Quality:String,CaseIterable {
    case automatic="Авто", economy="Экономия", best="Высокое"
    func rank(_ preset:String,_ tier:String)->Int {
        let adaptive=preset.hasPrefix("abr")
        let kb=Int(preset.split(separator:"_").last?.prefix(while:{$0.isNumber}) ?? "") ?? (tier=="hq" ? 256 : tier=="lq" ? 96 : 128)
        switch self {
        case .automatic:return adaptive ? -1000 : -kb
        case .economy:return adaptive ? 999 : kb
        case .best:return adaptive ? 0 : -kb
        }
    }
}
struct Stream {
    let url:URL
    let label:String
    var hls=false
}
actor Cloud {
    static let shared = Cloud()
    var client = ""
    let session = URLSession(configuration:.ephemeral)
    private func data(_ url:URL) async throws -> Data {
        var request = URLRequest(url:url,timeoutInterval:15)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 Version/18.0 Safari/604.1",forHTTPHeaderField:"User-Agent")
        let (body,response) = try await session.data(for:request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            Diagnostics.shared.record(.cloud,status:code)
            if code == 401 { client = "" }
            throw Problem(code == 429 ? "SoundCloud ограничил частоту запросов. Попробуйте позже." : "SoundCloud ответил с кодом \(code).")
        }
        return body
    }
    func prepare() async throws {
        if !client.isEmpty {return}
        let html = String(decoding:try await data(URL(string:"https://soundcloud.com/")!),as:UTF8.self)
        let scripts = try NSRegularExpression(pattern:#"https://a-v2\.sndcdn\.com/assets/[\w.-]+\.js"#)
        let pattern = try NSRegularExpression(pattern:#"client_id["']?\s*[:=]\s*["']([a-zA-Z0-9]{32})["']"#)
        for match in scripts.matches(in:html,range:NSRange(html.startIndex...,in:html)).reversed().prefix(12) {
            try Task.checkCancellation()
            guard let url = URL(string:(html as NSString).substring(with:match.range)),let blob = try? await data(url) else {continue}
            let js = String(decoding:blob,as:UTF8.self)
            if let m = pattern.firstMatch(in:js,range:NSRange(js.startIndex...,in:js)) {
                client = (js as NSString).substring(with:m.range(at:1))
                return
            }
        }
        throw Problem("Не удалось подключиться к веб-плееру SoundCloud.")
    }
    private func get(_ path:String,_ params:[String:String] = [:]) async throws -> Any {
        try await prepare()
        guard var url = URLComponents(string:path.hasPrefix("https://") ? path : "https://api-v2.soundcloud.com/"+path),
              url.host == "api-v2.soundcloud.com" else {throw Problem("Неверный адрес SoundCloud.")}
        var values = (url.queryItems ?? []).filter{$0.name != "client_id"}
        for (k,v) in params {values.append(URLQueryItem(name:k,value:v))}
        values.append(URLQueryItem(name:"client_id",value:client))
        url.queryItems = values
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B")
        guard let address = url.url else {throw Problem("Проверьте ссылку.")}
        return try JSONSerialization.jsonObject(with:try await data(address))
    }
    private func rows(_ value:Any)->[JSON] {
        if let array = value as? [JSON] {return array}
        guard let j = value as? JSON else {return []}
        return j["collection"] as? [JSON] ?? j["tracks"] as? [JSON] ?? [j]
    }
    private func image(_ j:JSON)->URL? {
        (j["artwork_url"] as? String ?? j["avatar_url"] as? String).flatMap{URL(string:$0.replacingOccurrences(of:"-large.",with:"-t500x500."))}
    }
    private func song(_ raw:JSON)->Song? {
        let j = raw["track"] as? JSON ?? raw
        guard let id = j["id"] as? NSNumber,let name = j["title"] as? String,
              let user = j["user"] as? JSON, j["kind"] as? String != "playlist",
              !["BLOCK","SNIP"].contains(j["policy"] as? String ?? "") else {return nil}
        return Song(id:id.stringValue,title:name,artist:user["username"] as? String ?? "SoundCloud",art:image(j) ?? image(user),link:(j["permalink_url"] as? String).flatMap(URL.init(string:)),seconds:(j["duration"] as? Double ?? 0)/1000,author:(user["id"] as? NSNumber)?.stringValue)
    }
    func likesPage(_ path:String) async throws -> ([Song],String?) {
        let args=path.hasPrefix("https://") ? [:] : ["limit":"100","linked_partitioning":"1"]
        let value=try await get(path,args)
        guard let page=value as? JSON,let items=page["collection"] as? [JSON] else {
            throw Problem("Не удалось обновить лайки SoundCloud.")
        }
        return (items.compactMap(song),page["next_href"] as? String)
    }
    func list(_ path:String,query:String? = nil) async throws -> [Song] {
        var args = ["limit":"50"]
        if let query {args["q"] = query}
        if path == "charts" {args["kind"]="trending"; args["genre"]="soundcloud:genres:all-music"}
        let result = rows(try await get(path,args))
        var found = [String:Song]()
        let missing = result.compactMap{ $0["title"] == nil && $0["track"] == nil ? ($0["id"] as? NSNumber)?.stringValue : nil }
        for start in stride(from:0,to:missing.count,by:50) {
            let ids = missing.dropFirst(start).prefix(50).joined(separator:",")
            for t in rows(try await get("tracks",["ids":ids])).compactMap(song) {found[t.id]=t}
        }
        var seen = Set<String>()
        return result.compactMap{song($0) ?? found[($0["id"] as? NSNumber)?.stringValue ?? ""]}.filter{seen.insert($0.id).inserted}
    }
    func hits(_ path:String,_ query:String?) async throws -> [Hit] {
        var args=["limit":"30"]
        if let query {args["q"]=query}
        return rows(try await get(path,args)).compactMap { j in
            guard let id = (j["id"] as? NSNumber)?.stringValue, let title = j["title"] as? String ?? j["username"] as? String else {return nil}
            return Hit(id:id,title:title,path:j["username"] != nil ? "users/\(id)/tracks" : "playlists/\(id)",art:image(j))
        }
    }
    func profile(_ text:String) async throws -> (String,String) {
        let slug = text.trimmingCharacters(in:.whitespacesAndNewlines).replacingOccurrences(of:"https://soundcloud.com/",with:"").trimmingCharacters(in:CharacterSet(charactersIn:"@/"))
        guard let j = try await get("resolve",["url":"https://soundcloud.com/"+slug]) as? JSON,j["kind"] as? String == "user",let id = j["id"] as? NSNumber,let name = j["username"] as? String else {throw Problem("Укажите ссылку на профиль SoundCloud.")}
        return (id.stringValue,name)
    }
    func wave(_ ids:[String],excluding:Set<String>) async throws -> [Song] {
        var seen = excluding.union(ids), out = [Song]()
        func append(_ items:[Song]) {
            for s in items where seen.insert(s.id).inserted && out.count < 24 {out.append(s)}
        }
        for id in ids where out.count < 24 {
            try Task.checkCancellation()
            if let related = try? await list("tracks/\(id)/related") { append(Array(related.prefix(12))) }
        }
        if out.count < 24,let charts = try? await list("charts"){append(charts)}
        if out.isEmpty {append(try await list("search/tracks",query:["indie","house","hip hop","electronic","pop","ambient"].randomElement()))}
        return out
    }
    func stream(_ id:String,quality:Quality = .automatic) async throws -> Stream {
        guard let j = try await get("tracks/"+id) as? JSON,let media = j["media"] as? JSON,let all = media["transcodings"] as? [JSON] else {throw Problem("Нет аудиопотока.")}
        var args=[String:String]()
        if let auth = j["track_authorization"] as? String {args["track_authorization"]=auth}
        func rank(_ item:JSON)->Int {quality.rank(item["preset"] as? String ?? "",item["quality"] as? String ?? "")}
        for item in all.sorted(by:{rank($0)<rank($1)}) where item["snipped"] as? Bool != true {
            guard let format=item["format"] as? JSON,let proto=format["protocol"] as? String,["hls","progressive"].contains(proto),
                  !(format["mime_type"] as? String ?? "").contains("ogg"),let endpoint=item["url"] as? String else {continue}
            try Task.checkCancellation()
            if let obj=try? await get(endpoint,args) as? JSON,let raw=obj["url"] as? String,let url=URL(string:raw),url.scheme=="https" {
                let preset=item["preset"] as? String ?? proto
                let label=preset.hasPrefix("abr") ? "Авто · HLS" : preset.uppercased().replacingOccurrences(of:"_",with:" ").replacingOccurrences(of:"K",with:" кбит/с")
                return Stream(url:url,label:label,hls:proto=="hls")
            }
        }
        throw Problem("Полная версия недоступна. Откройте трек в SoundCloud.")
    }
}
