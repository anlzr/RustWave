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
        return try await install(song,local:local,ext:ext)
    }
    func saveStream(_ song:Song,url:URL,progress:@Sendable (Double) async -> Void) async throws->OfflineTrack {
        let local=try await SegmentCache(session:session).assemble(url,expected:song.seconds,progress:progress)
        return try await install(song,local:local,ext:"mp4")
    }
    private func install(_ song:Song,local:URL,ext:String) async throws->OfflineTrack {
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
        catch {Diagnostics.shared.record(.storage,error);message="Не удалось открыть список загрузок."}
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
    func availableStream(_ id:String,quality:Quality) async throws->Stream {
        do {return try await Cloud.shared.stream(id,quality:quality)}
        catch {
            try Task.checkCancellation()
            guard let issue=error as? StreamIssue else{throw error}
            switch issue {
            case .absent,.preview,.blocked,.protectedOnly,.unsupported,.http(403),.missingURL:break
            default:throw issue
            }
            guard !lib.profile.isEmpty,let token=Vault.read() else{throw issue}
            Diagnostics.shared.record(.profileStream,issue)
            do {return try await Cloud.shared.profileStream(id,token:token,quality:quality)}
            catch {
                try Task.checkCancellation()
                Diagnostics.shared.record(.profileStream,error)
                if let profileIssue=error as? StreamIssue {throw profileIssue}
                throw issue
            }
        }
    }
    func download(_ song:Song,grouped:Bool=false) {
        guard song.file==nil,stored(song)==nil,transfers[song.id]==nil else{return}
        let selection=quality
        Diagnostics.shared.record(.download,number:selection == .automatic ? 0 : selection == .economy ? 1:2)
        if !grouped {downloadNote=nil}
        transfers[song.id]=Task {
            defer {if Task.isCancelled {Diagnostics.shared.record(.cancelled)};transfers[song.id]=nil;progressByID[song.id]=nil}
            do {
                let item:OfflineTrack
                do {
                    let source:AVURLAsset
                    let hls:Bool
                    if current?.id==song.id,let existing=onlineAsset,!existing.url.isFileURL {
                        source=existing
                        hls=onlineHLS
                    }else{
                        let stream=try await availableStream(song.id,quality:selection)
                        source=AVURLAsset(url:stream.url)
                        hls=stream.hls
                    }
                    if hls {
                        item=try await cacheHLS(song,source:source,selection:selection)
                    }else{
                        item=try await DownloadService.shared.save(song,original:Original(url:source.url,ext:""))
                    }
                }catch{
                    try Task.checkCancellation()
                    Diagnostics.shared.record(.stream,error)
                    let primary=error
                    if case StreamIssue.http(429)=primary {throw primary}
                    guard !lib.profile.isEmpty,let token=Vault.read() else{throw primary}
                    let original:Original
                    do {original=try await Cloud.shared.original(song.id,token:token)}
                    catch {
                        try Task.checkCancellation()
                        Diagnostics.shared.record(.originalFallback,error)
                        throw primary
                    }
                    Diagnostics.shared.record(.original)
                    item=try await DownloadService.shared.save(song,original:original)
                }
                Diagnostics.shared.record(.saved)
                downloads.insert(item,at:0)
                // System HLS packages may be playable but cannot always be decoded for analysis.
                if item.package != nil {
                    Task(priority:.utility){_ = await Waveform.shared.load(song,offline:item)}
                }
                if current?.id==song.id {updateCover(song)}
                if song.art != nil && !FileManager.default.fileExists(atPath:OfflineStore.shared.cover(song.id).path) {
                    Diagnostics.shared.record(.cover)
                    if !grouped {downloadNote="Трек сохранён. Обложку не удалось загрузить. При следующем запуске RustWave повторит попытку."}
                }
            }catch{if !Task.isCancelled {
                let unavailable=(error as? StreamIssue)?.unavailable==true
                Diagnostics.shared.record(unavailable ? .unavailable:.failed,error,number:Int((progressByID[song.id] ?? 0)*100))
                if grouped && unavailable {batch.unavailable.append(song)}
                if grouped {batch.reasons[song.id]=Self.report(error)}
                else {downloadNote=Self.report(error)}
            }}
        }
    }
    static func report(_ error:Error)->String {
        if let problem=error as? Problem {return problem.localizedDescription}
        let ns=error as NSError
        let cause=(ns.userInfo[NSUnderlyingErrorKey] as? NSError).map{" / \($0.domain) \($0.code)"} ?? ""
        return "\(ns.localizedDescription) (\(ns.domain) \(ns.code)\(cause))"
    }
    private func cacheHLS(_ song:Song,source:AVURLAsset,selection:Quality) async throws->OfflineTrack {
        let update:@Sendable (Double) async->Void = { [weak self] value in
            await self?.recordProgress(song.id,value)
        }
        var detail=""
        do {
            return try await DownloadService.shared.saveStream(song,url:source.url,progress:update)
        }catch {
            try Task.checkCancellation()
            Diagnostics.shared.record(.aac,error)
            detail=Self.report(error)
        }
        // A live player's signed URL may expire. Resolve a fresh fixed-quality rendition.
        do {
            let fresh=try await availableStream(song.id,quality:selection == .automatic ? .best:selection)
            if fresh.hls && fresh.url != source.url {
                return try await DownloadService.shared.saveStream(song,url:fresh.url,progress:update)
            }
        }catch {try Task.checkCancellation();Diagnostics.shared.record(.retry,error);detail=Self.report(error)}
        progressByID[song.id]=nil
        do {
            let location=try await PlaybackCache.shared.fetch(source,title:song.title)
            return try await DownloadService.shared.savePackage(song,location:location)
        }catch{
            Diagnostics.shared.record(.hls,error)
            throw Problem("AAC — "+detail+"\nHLS — "+Self.report(error))
        }
    }
    private func recordProgress(_ id:String,_ value:Double){
        if let old=progressByID[id],value>=old,value-old<0.015 && value<1{return}
        progressByID[id]=value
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
        }catch{Diagnostics.shared.record(.storage,error);downloadNote=Self.report(error)}
    }
}

struct DownloadButton:View {
    @EnvironmentObject var p:Player
    let song:Song
    var iconScale:CGFloat=1
    @LocalState private var confirm=false
    var body:some View {
        if song.file==nil {
            Group {
                if p.transfers[song.id] != nil {
                    Button{p.transfers[song.id]?.cancel()}label:{
                        ZStack{
                            if let value=p.progressByID[song.id] {
                                Circle().stroke(.secondary.opacity(0.3),lineWidth:2)
                                Circle().trim(from:0,to:value).stroke(style:StrokeStyle(lineWidth:2.5,lineCap:.round)).rotationEffect(.degrees(-90)).animation(.linear(duration:0.18),value:value)
                            }else{ProgressView().controlSize(.regular)}
                            Image(systemName:"stop.fill").font(.system(size:8))
                        }.frame(width:24,height:24)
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
            }.font(.system(size:19*iconScale)).buttonStyle(.borderless).frame(width:36,height:44)
        }
    }
}
struct DownloadLibrary:View {
    @EnvironmentObject var p:Player
    var body:some View {
        let songs=p.downloads.map(\.song)
        List {
            BatchPanel()
            if !p.transfers.isEmpty && !p.batch.running {Text("Загружается треков: \(p.transfers.count)").foregroundStyle(.secondary)}
            if songs.isEmpty {
                ContentUnavailableView("Загрузок пока нет",systemImage:"arrow.down.circle",description:Text("Нажмите стрелку рядом с треком. Дождитесь зелёной галочки. Музыка и обложка останутся внутри RustWave."))
            } else {
                PlayButtons(items:songs)
                Text("Треков: \(songs.count)  ·  "+ByteCountFormatter.string(fromByteCount:p.downloads.reduce(0){$0+$1.bytes},countStyle:.file)).font(.footnote).foregroundStyle(.secondary)
                Rows(items:songs)
            }
        }.navigationTitle("Загрузки").listStyle(.plain).navigationBarTitleDisplayMode(.inline)
    }
}


struct DownloadNote:View {
    @EnvironmentObject var p:Player
    var body:some View {
        if let note=p.downloadNote {
            HStack(alignment:.top,spacing:10){
                Image(systemName:"arrow.down.circle")
                VStack(alignment:.leading,spacing:9){
                    Text(note).font(.footnote.weight(.medium)).frame(maxWidth:.infinity,alignment:.leading)
                    ShareLog().font(.footnote.bold()).tint(.white)
                }
                Button{p.downloadNote=nil}label:{Image(systemName:"xmark.circle.fill").font(.title2)}
                    .accessibilityLabel("Закрыть сообщение")
            }.padding(14).foregroundStyle(.white).background(.black.opacity(0.88),in:RoundedRectangle(cornerRadius:18))
            .padding(.horizontal,14).padding(.top,12)
        }
    }
}
