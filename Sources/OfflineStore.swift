import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct OfflineTrack:Codable,Identifiable {
    let song:Song
    let ext:String
    let date:Date
    let bytes:Int64
    var id:String {song.id}
}

struct OfflineStore {
    let root:URL
    static let shared=OfflineStore(root:FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("RustWaveOffline",isDirectory:true))
    private let fm=FileManager.default
    static let types=["mp3","m4a","aac","flac","wav","aiff","aif","alac","mp4","caf"]
    static func valid(_ id:String)->Bool {UInt64(id).map{String($0)==id && $0>0} ?? false}
    func folder(_ id:String)->URL {root.appendingPathComponent(id,isDirectory:true)}
    func audio(_ item:OfflineTrack)->URL {folder(item.id).appendingPathComponent("audio."+item.ext)}
    func cover(_ id:String)->URL {folder(id).appendingPathComponent("cover.jpg")}
    func read()throws->[OfflineTrack] {
        if !fm.fileExists(atPath:root.path){return []}
        var items=[OfflineTrack]()
        for dir in try fm.contentsOfDirectory(at:root,includingPropertiesForKeys:nil) {
            let name=dir.lastPathComponent
            if name.hasPrefix(".partial-"),UUID(uuidString:String(name.dropFirst(9))) != nil {
                try? fm.removeItem(at:dir);continue
            }
            guard Self.valid(name),
                  let data=try? Data(contentsOf:dir.appendingPathComponent("track.json")),
                  let item=try? JSONDecoder().decode(OfflineTrack.self,from:data),
                  item.id==name,item.song.file==nil,Self.types.contains(item.ext),
                  let size=try? audio(item).resourceValues(forKeys:[.fileSizeKey]).fileSize,
                  Int64(size)==item.bytes else{continue}
            items.append(item)
        }
        return items.sorted{$0.date>$1.date}
    }
    func install(_ song:Song,from temp:URL,ext:String,jpeg:Data?)throws->OfflineTrack {
        guard Self.valid(song.id),song.file==nil,Self.types.contains(ext),
              let size=try temp.resourceValues(forKeys:[.fileSizeKey]).fileSize,size>0 else {throw Problem("Пустой или неподдерживаемый файл.")}
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        #if os(iOS)
        var directory=root, flags=URLResourceValues()
        flags.isExcludedFromBackup=true
        try directory.setResourceValues(flags)
        #endif
        let staging=folder(".partial-"+UUID().uuidString)
        try fm.createDirectory(at:staging,withIntermediateDirectories:false)
        defer {if fm.fileExists(atPath:staging.path){try? fm.removeItem(at:staging)}}
        let entry=OfflineTrack(song:song,ext:ext,date:Date(),bytes:Int64(size))
        try fm.moveItem(at:temp,to:staging.appendingPathComponent("audio."+ext))
        if let jpeg {try jpeg.write(to:staging.appendingPathComponent("cover.jpg"))}
        try JSONEncoder().encode(entry).write(to:staging.appendingPathComponent("track.json"))
        try Task.checkCancellation()
        try fm.moveItem(at:staging,to:folder(song.id))
        return entry
    }
    func remove(_ id:String)throws {
        guard Self.valid(id) else {throw Problem("Некорректный трек.")}
        try fm.removeItem(at:folder(id))
    }
}
struct Original {
    let url:URL
    let ext:String
    static func permitted(_ metadata:JSON)throws {
        guard metadata["downloadable"] as? Bool==true,metadata["has_downloads_left"] as? Bool != false else {
            throw Problem("SoundCloud не разрешает скачать этот трек или исчерпан лимит загрузок.")
        }
    }
    static func resolve(_ data:Data,metadata:JSON)throws->Original {
        try permitted(metadata)
        let json=try JSONSerialization.jsonObject(with:data) as? JSON
        guard let raw=(json?["redirectUri"] ?? json?["redirect_uri"] ?? json?["url"]) as? String,
              let url=URL(string:raw),url.scheme=="https",url.user==nil,url.password==nil,let host=url.host?.lowercased(),
              [".sndcdn.com",".soundcloud.com",".soundcloud.cloud"].contains(where:{host.hasSuffix($0)}) else {
            throw Problem("SoundCloud не вернул адрес оригинала.")
        }
        return Original(url:url,ext:(metadata["original_format"] as? String ?? "").lowercased())
    }
    func format(_ response:URLResponse)throws->String {
        let types=["audio/mpeg":"mp3","audio/mp4":"m4a","audio/x-m4a":"m4a","audio/wav":"wav","audio/x-wav":"wav","audio/flac":"flac","audio/x-flac":"flac","audio/aiff":"aiff","audio/aac":"aac"]
        let name=response.suggestedFilename ?? ""
        for value in [ext,(name as NSString).pathExtension.lowercased(),types[response.mimeType ?? ""] ?? "",url.pathExtension.lowercased()] where OfflineStore.types.contains(value) {return value}
        throw Problem("iPhone не поддерживает формат этого оригинала.")
    }
}
