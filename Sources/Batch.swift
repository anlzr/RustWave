import SwiftUI

struct BatchState {
    var running=false
    var total=0,saved=0,skipped=0
    var failures=[Song]()
    var unavailable=[Song]()
    var reasons=[String:String]()
    var current:Song?
    var stopped=false
    var done:Int {saved+skipped+failures.count+unavailable.count}
}
extension Player {
    func pending(_ songs:[Song])->[Song] {
        DownloadPlan.make(songs,excluding:Set(downloads.map(\.id)).union(transfers.keys))
    }
    func startBatch(_ songs:[Song]){
        guard !batch.running else{return}
        let queue=pending(songs)
        guard !queue.isEmpty else {downloadNote="Все доступные треки уже на устройстве или загружаются.";return}
        batch=BatchState(running:true,total:queue.count)
        Diagnostics.shared.record(.batchStart,number:queue.count)
        batchWorker=Task {
            defer {
                batch.stopped=Task.isCancelled
                batch.current=nil
                batch.running=false
                batchWorker=nil
                Diagnostics.shared.record(.batchUnavailable,number:batch.unavailable.count)
                Diagnostics.shared.record(.batchFailed,number:batch.failures.count)
                Diagnostics.shared.record(.batchSkipped,number:batch.skipped)
                Diagnostics.shared.record(batch.stopped ? .batchStop:.batchEnd,number:batch.saved)
            }
            for song in queue {
                if Task.isCancelled {break}
                if stored(song) != nil || transfers[song.id] != nil {batch.skipped+=1;continue}
                batch.current=song
                download(song,grouped:true)
                if let job=transfers[song.id] {await job.value}
                if stored(song) != nil {batch.saved+=1}
                else if !Task.isCancelled && batch.unavailable.last?.id != song.id {batch.failures.append(song)}
                batch.current=nil
                if !Task.isCancelled {try? await Task.sleep(nanoseconds:180_000_000)}
            }
        }
    }
    func cancelBatch(){
        batchWorker?.cancel()
        if let id=batch.current?.id {transfers[id]?.cancel()}
    }
}
struct BatchButton:View {
    @EnvironmentObject var p:Player
    // nil means SoundCloud likes only. A non-nil list never reads from likes.
    var tracks:[Song]?=nil
    var title="Скачать медиатеку"
    var remotePath:String?=nil
    var compact=false
    var collectionName:String?=nil
    private var likesOnly:Bool {tracks==nil && remotePath==nil}
    @LocalState private var choices=[Song]()
    @LocalState private var show=false
    @LocalState private var preparing=false
    @LocalState private var notice=""
    var body:some View {
        Button {
            preparing=true
            Task {
                defer {preparing=false}
                notice=""
                var input=tracks ?? []
                if let path=remotePath {
                    do{input=try await Cloud.shared.list(path)}
                    catch{Diagnostics.shared.record(.playlist,error);p.message=error.localizedDescription;return}
                } else if likesOnly {
                    let profile=p.lib.profile
                    guard !profile.isEmpty else {p.message="Подключите SoundCloud, чтобы скачать лайки.";return}
                    do{try await p.syncLikes()}catch{
                        Diagnostics.shared.record(.likes,error)
                        if p.lib.cloudLikes.isEmpty {p.message=error.localizedDescription;return}
                        notice="Не удалось обновить лайки. Используется сохранённый список. "
                    }
                    guard profile==p.lib.profile else{return}
                    input=p.lib.cloudLikes
                }
                guard !p.batch.running else{return}
                choices=p.pending(input)
                if input.isEmpty {p.message="В списке пока нет доступных треков.";return}
                if choices.isEmpty {p.message="Все доступные треки уже на устройстве или загружаются.";return}
                show=true
            }
        }label:{
            HStack{
                if compact {
                    if preparing {ProgressView()}
                    else {Image(systemName:"arrow.down.circle").font(.title2).frame(width:40,height:44)}
                }else {
                    Label(title,systemImage:"arrow.down.circle")
                    if preparing {Spacer();ProgressView()}
                }
            }
        }.buttonStyle(.borderless).accessibilityLabel(title+" "+(collectionName ?? "")).disabled(preparing || p.batch.running)
        .confirmationDialog(likesOnly ? "Скачать лайки SoundCloud?" : (collectionName.map{"Скачать «\($0)»?"} ?? "Скачать треки этого списка?"),isPresented:$show,titleVisibility:.visible){
            Button("Скачать (\(choices.count))"){p.startBatch(choices);choices=[]}
            Button("Отмена",role:.cancel){choices=[]}
        }message:{
            Text(notice+"Будет загружено до \(choices.count) треков с обложками. Возможен расход мобильного трафика. Оставьте RustWave открытым.")
        }
    }
}
struct BatchPanel:View {
    @EnvironmentObject var p:Player
    var body:some View {
        let b=p.batch
        if b.total>0 {
            VStack(alignment:.leading,spacing:9){
                HStack{
                    Text(b.running ? "Загрузка \(b.done) из \(b.total)" : b.stopped ? "Загрузка остановлена":"Загрузка завершена").font(.headline)
                    Spacer()
                    if b.running {Button("Остановить",role:.destructive){p.cancelBatch()}}
                    else {Button{p.batch=BatchState()}label:{Image(systemName:"xmark.circle.fill")}.accessibilityLabel("Скрыть итог")}
                }
                if b.running {
                    if let s=b.current {Text(s.title).lineLimit(1)}
                    ProgressView(value:min(Double(b.total),Double(b.done)+(p.progressByID[b.current?.id ?? ""] ?? 0)),total:Double(b.total))
                }
                Text("Сохранено \(b.saved) · Ошибок \(b.failures.count)"+(b.skipped>0 ? " · Пропущено \(b.skipped)":"")).foregroundStyle(.secondary).font(.footnote)
                if !b.unavailable.isEmpty {
                    DisclosureGroup("Недоступно для загрузки (\(b.unavailable.count))"){
                        ForEach(b.unavailable){song in
                            VStack(alignment:.leading,spacing:4){
                                Text(song.title+" — "+song.artist).font(.subheadline)
                                Text(b.reasons[song.id] ?? "Недоступно").font(.caption).foregroundStyle(.secondary)
                                if let link=song.link,link.scheme=="https",let host=link.host,host=="soundcloud.com" || host.hasSuffix(".soundcloud.com") {
                                    Link("Открыть в SoundCloud",destination:link).font(.caption.bold())
                                }
                            }.frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,4)
                        }
                    }
                }
                if !b.running && !b.failures.isEmpty {
                    DisclosureGroup("Не удалось скачать"){
                        ForEach(b.failures){s in
                            VStack(alignment:.leading,spacing:4){
                                Text(s.title+" — "+s.artist).font(.subheadline).lineLimit(2)
                                Text(b.reasons[s.id] ?? "Загрузка прервана").font(.caption).foregroundStyle(.secondary)
                            }.frame(maxWidth:.infinity,alignment:.leading)
                        }
                    }
                    Button("Повторить неудачные",systemImage:"arrow.clockwise"){p.startBatch(b.failures)}
                }
                if !b.running && (!b.unavailable.isEmpty || !b.failures.isEmpty) {ShareLog()}
            }.buttonStyle(.borderless)
        }
    }
}
