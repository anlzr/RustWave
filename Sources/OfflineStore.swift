import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct OfflineTrack:Codable,Identifiable {
    let song:Song
    let ext:String
    let date:Date
    let bytes:Int64
    var package:String?=nil
    var id:String {song.id}
}

struct OfflineStore {
    let root:URL
    var container:URL=OfflineStore.home
    static let shared=OfflineStore(root:FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("RustWaveOffline",isDirectory:true))
    private let fm=FileManager.default
    static let types=["mp3","m4a","aac","flac","wav","aiff","aif","alac","mp4","caf"]
    static func valid(_ id:String)->Bool {UInt64(id).map{String($0)==id && $0>0} ?? false}
    func folder(_ id:String)->URL {root.appendingPathComponent(id,isDirectory:true)}
    static var home:URL {URL(fileURLWithPath:NSHomeDirectory(),isDirectory:true).resolvingSymlinksInPath()}
    static func packagePath(_ url:URL,base:URL=home)->String? {
        let path=url.resolvingSymlinksInPath().standardizedFileURL.path
        let prefix=base.resolvingSymlinksInPath().standardizedFileURL.path+"/"
        guard url.isFileURL,path.hasPrefix(prefix),url.pathExtension.lowercased()=="movpkg" else{return nil}
        let relative=String(path.dropFirst(prefix.count))
        guard relative.hasPrefix("Library/"),!relative.contains("../") else{return nil}
        return relative
    }
    static func packageURL(_ relative:String,base:URL=home)->URL? {
        let url=base.appendingPathComponent(relative,isDirectory:true)
        return packagePath(url,base:base)==relative ? url:nil
    }
    func audio(_ item:OfflineTrack)->URL {
        if let path=item.package,let location=Self.packageURL(path,base:container){return location}
        return folder(item.id).appendingPathComponent("audio."+item.ext)
    }
    func available(_ item:OfflineTrack)->Bool {
        if item.ext=="movpkg" {
            guard let relative=item.package,let location=Self.packageURL(relative,base:container) else{return false}
            var isDirectory:ObjCBool=false
            return fm.fileExists(atPath:location.path,isDirectory:&isDirectory) && isDirectory.boolValue
        }
        guard item.package==nil,Self.types.contains(item.ext),
              let size=try? audio(item).resourceValues(forKeys:[.fileSizeKey]).fileSize else{return false}
        return Int64(size)==item.bytes
    }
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
                  item.id==name,item.song.file==nil else{continue}
            guard available(item) else{continue}
            items.append(item)
        }
        return items.sorted{$0.date>$1.date}
    }
    func install(_ song:Song,from temp:URL,ext:String,jpeg:Data?)throws->OfflineTrack {
        guard Self.valid(song.id),song.file==nil,Self.types.contains(ext),
              let size=try temp.resourceValues(forKeys:[.fileSizeKey]).fileSize,size>0 else {throw Problem("Пустой или неподдерживаемый файл.")}
        let entry=OfflineTrack(song:song,ext:ext,date:Date(),bytes:Int64(size))
        return try commit(entry,temp:temp,jpeg:jpeg)
    }
    func installPackage(_ song:Song,url:URL,jpeg:Data?)throws->OfflineTrack {
        guard Self.valid(song.id),song.file==nil,let relative=Self.packagePath(url,base:container),
              let files=fm.enumerator(at:url,includingPropertiesForKeys:[.fileSizeKey,.isRegularFileKey]) else {
            throw Problem("Не удалось открыть пакет аудио.")
        }
        var bytes:Int64=0
        for case let file as URL in files {
            let info=try file.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey])
            if info.isRegularFile==true {bytes+=Int64(info.fileSize ?? 0)}
        }
        guard bytes>0 else{throw Problem("Пустой кэш воспроизведения.")}
        return try commit(OfflineTrack(song:song,ext:"movpkg",date:Date(),bytes:bytes,package:relative),temp:nil,jpeg:jpeg)
    }
    private func commit(_ entry:OfflineTrack,temp:URL?,jpeg:Data?)throws->OfflineTrack {
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        #if os(iOS)
        var directory=root, flags=URLResourceValues()
        flags.isExcludedFromBackup=true
        try directory.setResourceValues(flags)
        #endif
        let staging=folder(".partial-"+UUID().uuidString)
        try fm.createDirectory(at:staging,withIntermediateDirectories:false)
        defer {if fm.fileExists(atPath:staging.path){try? fm.removeItem(at:staging)}}
        if let temp {try fm.moveItem(at:temp,to:staging.appendingPathComponent("audio."+entry.ext))}
        if let jpeg {try jpeg.write(to:staging.appendingPathComponent("cover.jpg"))}
        try JSONEncoder().encode(entry).write(to:staging.appendingPathComponent("track.json"))
        try Task.checkCancellation()
        let dest=folder(entry.id)
        if fm.fileExists(atPath:dest.path) {
            let old=try JSONDecoder().decode(OfflineTrack.self,from:Data(contentsOf:dest.appendingPathComponent("track.json")))
            guard old.id==entry.id,!available(old) else{throw Problem("Трек уже загружен.")}
            try fm.removeItem(at:dest)
        }
        try fm.moveItem(at:staging,to:dest)
        return entry
    }
    func remove(_ id:String)throws {
        guard Self.valid(id) else {throw Problem("Некорректный трек.")}
        let record=try JSONDecoder().decode(OfflineTrack.self,from:Data(contentsOf:folder(id).appendingPathComponent("track.json")))
        if record.id==id,record.ext=="movpkg",let path=record.package,let url=Self.packageURL(path,base:container),fm.fileExists(atPath:url.path) {
            try fm.removeItem(at:url)
        }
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
