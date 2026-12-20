import SwiftUI
import AVFoundation

actor DownloadService {
    static let shared=DownloadService()
    private let session=URLSession(configuration:.ephemeral)
    private func jpeg(_ song:Song,audio:URL) async -> Data? {
        if let url=song.art,let image=await Covers.shared.image(url),let data=image.jpegData(compressionQuality:0.92){return data}
        return await Covers.shared.image(audio)?.jpegData(compressionQuality:0.92)
    }
    func savePackage(_ song:Song,location:URL) async throws -> OfflineTrack {
        var retained=false
        defer {if !retained,OfflineStore.packagePath(location) != nil {try? FileManager.default.removeItem(at:location)}}
        try Task.checkCancellation()
        let asset=AVURLAsset(url:location)
        let duration=try await asset.load(.duration).seconds
        guard asset.assetCache?.isPlayableOffline==true,duration.isFinite,duration>0,
              song.seconds<=0 || duration+max(3,song.seconds*0.02)>=song.seconds else{
            throw Problem("Кэш неполный. Проверьте сеть и повторите загрузку.")
        }
        let cover=await jpeg(song,audio:location)
        var copy=song;copy.seconds=duration
        let record=try OfflineStore.shared.installPackage(copy,url:location,jpeg:cover)
        retained=true
        return record
    }
    func save(_ song:Song,original:Original) async throws -> OfflineTrack {
        try Task.checkCancellation()
        let (temp,response)=try await session.download(from:original.url)
        defer {try? FileManager.default.removeItem(at:temp)}
        guard (response as? HTTPURLResponse)?.statusCode==200,response.url?.scheme=="https" else {
            throw Problem("Не удалось скачать оригинал. Повторите позже.")
        }
        let ext=try original.format(response)
        let local=temp.deletingLastPathComponent().appendingPathComponent(UUID().uuidString+"."+ext)
        try FileManager.default.moveItem(at:temp,to:local)
        defer {try? FileManager.default.removeItem(at:local)}
        let asset=AVURLAsset(url:local)
        let playable=try await asset.load(.isPlayable)
        let duration=try await asset.load(.duration).seconds
        let tracks=try await asset.loadTracks(withMediaType:.audio)
        guard playable,!tracks.isEmpty,duration.isFinite,duration>0 else {throw Problem("Не удалось прочитать аудиофайл.")}
        try Task.checkCancellation()
        let cover=await jpeg(song,audio:local)
        try Task.checkCancellation()
        var copy=song
        copy.seconds=duration
        return try OfflineStore.shared.install(copy,from:local,ext:ext,jpeg:cover)
    }
    func repair(_ track:OfflineTrack) async -> Bool {
        let cover=OfflineStore.shared.cover(track.id)
        guard !FileManager.default.fileExists(atPath:cover.path),
              let data=await jpeg(track.song,audio:OfflineStore.shared.audio(track)) else{return false}
        do {try data.write(to:cover,options:.atomic);return true}catch{return false}
    }
}
extension Player {
    func restoreDownloads() {
        do {downloads=try OfflineStore.shared.read()}
        catch {message="Не удалось открыть список загрузок."}
        Task {
            for item in downloads where item.song.art != nil {
                if await DownloadService.shared.repair(item) {
                    objectWillChange.send()
                    if current?.id==item.id {updateCover(item.song)}
                }
            }
        }
    }
    func stored(_ song:Song)->OfflineTrack? {downloads.first{$0.id==song.id}}
    func download(_ song:Song) {
        guard song.file==nil,stored(song)==nil,transfers[song.id]==nil else{return}
        let selection=quality
        transfers[song.id]=Task {
            defer {transfers[song.id]=nil}
            do {
                let item:OfflineTrack
                do {
                    let source:AVURLAsset
                    let hls:Bool
                    if current?.id==song.id,let existing=onlineAsset,!existing.url.isFileURL {
                        source=existing
                        hls=onlineHLS
                    }else{
                        let stream=try await Cloud.shared.stream(song.id,quality:selection)
                        source=AVURLAsset(url:stream.url)
                        hls=stream.hls
                    }
                    if hls {
                        let location=try await PlaybackCache.shared.fetch(source,title:song.title)
                        item=try await DownloadService.shared.savePackage(song,location:location)
                    }else{
                        item=try await DownloadService.shared.save(song,original:Original(url:source.url,ext:""))
                    }
                }catch{
                    try Task.checkCancellation()
                    let reason=error.localizedDescription
                    guard !lib.profile.isEmpty,let token=Vault.read(),
                          let original=try? await Cloud.shared.original(song.id,token:token) else {
                        throw Problem("Не удалось сохранить поток. "+reason)
                    }
                    item=try await DownloadService.shared.save(song,original:original)
                }
                downloads.insert(item,at:0)
                if current?.id==song.id {updateCover(song)}
                if song.art != nil && !FileManager.default.fileExists(atPath:OfflineStore.shared.cover(song.id).path) {
                    message="Трек сохранён. Обложку не удалось загрузить. При следующем запуске RustWave повторит попытку."
                }
            }catch{if !Task.isCancelled {message=error.localizedDescription}}
        }
    }
    func removeDownload(_ song:Song){
        guard stored(song) != nil else{return}
        do {
            try OfflineStore.shared.remove(song.id)
            downloads.removeAll{$0.id==song.id}
            if current?.id==song.id && streamLabel=="Офлайн" {
                if playing {load(from:playhead(),autoplay:true)}
                else {streamLabel="";load(from:elapsed,autoplay:false)}
            }
        }catch{message=error.localizedDescription}
    }
}

struct DownloadButton:View {
    @EnvironmentObject var p:Player
    let song:Song
    @LocalState private var confirm=false
    var body:some View {
        if song.file==nil {
            Group {
                if p.transfers[song.id] != nil {
                    Button{p.transfers[song.id]?.cancel()}label:{
                        ZStack{ProgressView().controlSize(.regular);Image(systemName:"stop.fill").font(.system(size:8))}
                    }.accessibilityLabel("Отменить загрузку")
                } else if p.stored(song) != nil {
                    Button{confirm=true}label:{Image(systemName:"checkmark.circle.fill").foregroundStyle(.green)}
                        .accessibilityLabel("Загружено. Удалить копию")
                        .confirmationDialog("Удалить загрузку с iPhone?",isPresented:$confirm,titleVisibility:.visible){
                            Button("Удалить загрузку",role:.destructive){p.removeDownload(song)}
                            Button("Отмена",role:.cancel){}
                        }message:{Text("Лайки и плейлисты сохранятся.")}
                }else {
                    Button{p.download(song)}label:{Image(systemName:"arrow.down.circle")}.accessibilityLabel("Загрузить с обложкой")
                }
            }.font(.title2).buttonStyle(.borderless).frame(width:36,height:44)
        }
    }
}
struct DownloadLibrary:View {
    @EnvironmentObject var p:Player
    var body:some View {
        let songs=p.downloads.map(\.song)
        List {
            if !p.transfers.isEmpty {Text("Загружается треков: \(p.transfers.count)").foregroundStyle(.secondary)}
            if songs.isEmpty {
                ContentUnavailableView("Загрузок пока нет",systemImage:"arrow.down.circle",description:Text("Нажмите стрелку рядом с треком. Дождитесь зелёной галочки. Музыка и обложка останутся внутри RustWave."))
            } else {
                PlayButtons(items:songs)
                Text("Треков: \(songs.count)  ·  "+ByteCountFormatter.string(fromByteCount:p.downloads.reduce(0){$0+$1.bytes},countStyle:.file)).font(.footnote).foregroundStyle(.secondary)
                Rows(items:songs)
            }
        }.navigationTitle("Загрузки").listStyle(.plain)
    }
}
