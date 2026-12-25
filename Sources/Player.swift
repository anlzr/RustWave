import SwiftUI
import AVFoundation
import MediaPlayer

struct Library: Codable {
    var favorites=[Song](), recent=[Song](), files=[Song](), cloudLikes=[Song]()
    var lists=[String:[Song]]()
    var heard=Set<String>(), hidden=Set<String>()
    var profile="", name=""
    var avatar:URL?
    var gains = Array(repeating:Float(0),count:10)
    var presets=[String:[Float]]()
}
@MainActor final class Player: ObservableObject {
    static let home = URL.documentsDirectory
    private static let writer=DispatchQueue(label:"app.anlzr.rustwave.library",qos:.utility)
    @Published var downloads=[OfflineTrack]()
    @Published var downloadNote:String?
    @Published var progressByID=[String:Double]()
    @Published var batch=BatchState()
    var batchWorker:Task<Void,Never>?
    @Published var transfers=[String:Task<Void,Never>]()
    @Published var pendingLikes=[String:Bool]()
    var likesRevision=0,accountEpoch=UUID(),authAttempt=0
    private var seekID:UUID?
    @Published var lib:Library {
        didSet {
            let snapshot=lib,url=Self.home.appending(path:"library.json")
            Self.writer.async {if let data=try? JSONEncoder().encode(snapshot){try? data.write(to:url,options:.atomic)}}
        }
    }
    @Published var queue=[Song](); @Published var index=0; var elapsed=0.0; @Published var duration=0.0
    @Published var playing=false; @Published var loading=false; @Published var wave=false; @Published var shuffled=false; @Published var mode=0
    @Published var finding=false; @Published var message:String?; @Published var end:Date?; @Published var adding:Song?
    var current:Song? {queue.indices.contains(index) ? queue[index] : nil}
    var artwork:MPMediaItemArtwork?
    var coverTask:Task<Void,Never>?
    @Published var quality=Quality(rawValue:UserDefaults.standard.string(forKey:"quality") ?? "") ?? .automatic
    @Published var streamLabel=""
    func selectQuality(_ choice:Quality){
        guard choice != quality else{return}
        quality=choice;UserDefaults.standard.set(choice.rawValue,forKey:"quality")
        if let s=current,s.file==nil,stored(s)==nil {load(from:elapsed,autoplay:playing || loading)}
    }
    private var original=[Song]()
    var onlineAsset:AVURLAsset?
    var onlineHLS=false
    private let audio = AVPlayer()
    private let engine = AVAudioEngine(), node = AVAudioPlayerNode(), eq = AVAudioUnitEQ(numberOfBands:10)
    private var file:AVAudioFile?, offset=0.0
    private var timer:Timer?, task:Task<Void,Never>?, refill:Task<Void,Never>?
    private var generation=UUID(), sessionID=UUID()
    private var counted=false, listened=0.0, lastTime=0.0, ended=false
    static let hz:[Float] = [32,64,125,250,500,1000,2000,4000,8000,16000]
    init() {
        lib = (try? JSONDecoder().decode(Library.self,from:Data(contentsOf:Self.home.appending(path:"library.json")))) ?? Library()
        Diagnostics.shared.record(.launch)
        restoreDownloads()
        engine.attach(node); engine.attach(eq)
        applyEQ()
        let center = MPRemoteCommandCenter.shared()
        func command(_ c:MPRemoteCommand,_ action:@escaping @MainActor ()->Void) {
            c.isEnabled=true
            c.addTarget { _ in Task { @MainActor in action() };return .success }
        }
        center.likeCommand.localizedTitle="Лайк в SoundCloud"
        center.likeCommand.localizedShortTitle="★"
        command(center.likeCommand){[weak self] in if let self,let s=self.current {self.like(s)}}
        command(center.playCommand){[weak self] in self?.resume()}
        command(center.pauseCommand){[weak self] in self?.pause()}
        command(center.togglePlayPauseCommand){[weak self] in self?.toggle()}
        command(center.nextTrackCommand){[weak self] in self?.next()}
        command(center.previousTrackCommand){[weak self] in self?.previous()}
        center.changePlaybackPositionCommand.isEnabled=true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let e=event as? MPChangePlaybackPositionCommandEvent else {return .commandFailed}
            let time=e.positionTime
            Task { @MainActor in self?.seek(time) }
            return .success
        }
        timer=Timer.scheduledTimer(withTimeInterval:0.5,repeats:true){ [weak self] _ in Task { @MainActor in self?.tick() } }
        NotificationCenter.default.addObserver(forName:AVPlayerItem.didPlayToEndTimeNotification,object:nil,queue:.main){[weak self] n in
            Task { @MainActor in if let item=n.object as? AVPlayerItem,item === self?.audio.currentItem { self?.next(true) } }
        }
        NotificationCenter.default.addObserver(forName:AVAudioSession.interruptionNotification,object:nil,queue:.main){ [weak self] n in
            if (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue {Task { @MainActor in self?.pause() }}
        }
        NotificationCenter.default.addObserver(forName:AVAudioSession.routeChangeNotification,object:nil,queue:.main){[weak self] n in
            if (n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {Task { @MainActor in self?.pause() }}
        }
    }
    func applyEQ(){
        for (i,b) in eq.bands.enumerated() {
            b.filterType = .parametric; b.frequency=Self.hz[i]; b.bandwidth=1; b.gain=lib.gains[i]; b.bypass=false
        }
        eq.globalGain = -max(0,lib.gains.max() ?? 0)
    }
    func info(){
        guard let s=current else {return}
        var fields:[String:Any] = [MPMediaItemPropertyTitle:s.title,MPMediaItemPropertyArtist:s.artist,MPMediaItemPropertyPlaybackDuration:duration,MPNowPlayingInfoPropertyElapsedPlaybackTime:elapsed,MPNowPlayingInfoPropertyPlaybackRate:playing ? 1.0:0.0]
        fields[MPMediaItemPropertyArtwork]=artwork
        MPRemoteCommandCenter.shared().likeCommand.localizedTitle=likeTitle(s)
        MPRemoteCommandCenter.shared().likeCommand.isActive=liked(s)
        MPNowPlayingInfoCenter.default().nowPlayingInfo=fields
    }
    func tick(){
        if let stop=end,Date() >= stop {pause();end=nil}
        guard playing,let s=current else {return}
        if file != nil {
            if let time=node.lastRenderTime,let pos=node.playerTime(forNodeTime:time) { elapsed=offset+Double(pos.sampleTime)/pos.sampleRate }
        } else {
            if audio.currentItem?.status == .failed {Diagnostics.shared.record(.playerItem,audio.currentItem?.error);pause(); message="Сбой воспроизведения. Проверьте сеть или выберите другой трек.";return}
            let t=audio.currentTime().seconds
            if seekID==nil && t.isFinite {elapsed=max(0,t)}
            if let d=audio.currentItem?.duration.seconds,d.isFinite && d>0 && d != duration {duration=d}
        }
        if elapsed > lastTime {
            listened += min(0.6,elapsed-lastTime)
            if !counted {lib.recent=[s]+lib.recent.filter{$0.id != s.id}.prefix(149);counted=true}
            if listened >= 30 && !lib.heard.contains(s.id){lib.heard.insert(s.id)}
        }
        lastTime=elapsed
    }
    func start(_ tracks:[Song],_ i:Int=0,radio:Bool=false,mix:Bool=false) {
        guard tracks.indices.contains(i) else {return}
        sessionID=UUID();refill?.cancel();refill=nil
        finding=false;original=tracks;queue=mix ? tracks.shuffled():tracks;shuffled=mix;wave=radio;index=i;load()
    }
    func shuffle(){
        guard let s=current else{return}
        shuffled.toggle()
        if shuffled {queue=[s]+queue.enumerated().filter{$0.offset != index}.map(\.element).shuffled();index=0}
        else {queue=original;index=queue.firstIndex(of:s) ?? 0}
    }
    func enqueue(_ s:Song,first:Bool=false){
        guard current != nil else {start([s]);return}
        queue.insert(s,at:first ? index+1:queue.count);original.append(s)
    }
    func load(from position:Double=0,autoplay:Bool=true){
        Diagnostics.shared.record(.playback)
        seekID=nil;task?.cancel();generation=UUID();node.stop();engine.stop();file=nil
        onlineAsset=nil;onlineHLS=false
        audio.replaceCurrentItem(with:nil);playing=false;loading=false;elapsed=0;lastTime=0;counted=false;listened=0;ended=false
        guard let s=current else {return}
        duration=s.seconds;loading=true;streamLabel=s.file==nil ? "" : "На iPhone"
        updateCover(s);info()
        task=Task {
            defer {if !Task.isCancelled {loading=false}}
            do {
                let session=AVAudioSession.sharedInstance()
                try session.setCategory(.playback,mode:.default);try session.setActive(true)
                if let path=s.file {
                    let f=try AVAudioFile(forReading:Self.home.appending(path:path))
                    file=f;duration=Double(f.length)/f.processingFormat.sampleRate
                    engine.connect(node,to:eq,format:f.processingFormat)
                    engine.connect(eq,to:engine.mainMixerNode,format:f.processingFormat)
                    try engine.start();schedule(0)
                } else {
                    let stream:Stream
                    if let offline=stored(s),OfflineStore.shared.available(offline) {
                        stream=Stream(url:OfflineStore.shared.audio(offline),label:"Офлайн")
                        duration=offline.song.seconds
                    } else {
                        if stored(s) != nil {downloads.removeAll{$0.id==s.id}}
                        stream=try await availableStream(s.id,quality:quality)
                    }
                    try Task.checkCancellation()
                    streamLabel=stream.label
                    let asset=AVURLAsset(url:stream.url)
                    if !stream.url.isFileURL {onlineAsset=asset;onlineHLS=stream.hls}
                    audio.replaceCurrentItem(with:AVPlayerItem(asset:asset))
                    if position>0 {
                        elapsed=position;lastTime=position
                        await audio.seek(to:CMTime(seconds:position,preferredTimescale:600))
                        try Task.checkCancellation()
                    }
                }
                loading=false;if autoplay {resume()}else{info()}
                if wave && queue.count-index < 5 {extend()}
            } catch {if !Task.isCancelled {Diagnostics.shared.record(.playback,error);message=error.localizedDescription;ended=true}}
        }
    }
    private func schedule(_ time:Double){
        guard let file else{return}
        generation=UUID();let key=generation
        node.stop();offset=time
        let frame=AVAudioFramePosition(time*file.processingFormat.sampleRate)
        node.scheduleSegment(file,startingFrame:frame,frameCount:AVAudioFrameCount(clamping:file.length-frame),at:nil,completionCallbackType:.dataPlayedBack){[weak self] _ in
            Task { @MainActor in if self?.generation == key {self?.next(true)} }
        }
    }
    func playhead()->Double {
        guard playing,!loading,seekID==nil else{return elapsed}
        if file != nil {
            if let time=node.lastRenderTime,let pos=node.playerTime(forNodeTime:time),pos.sampleRate>0 {
                return max(offset,offset+Double(pos.sampleTime)/pos.sampleRate)
            }
            return elapsed
        }
        let t=audio.currentTime().seconds
        return t.isFinite ? max(0,t) : elapsed
    }
    func seek(_ t:Double){
        guard !loading && duration>0 else{return}
        objectWillChange.send()
        elapsed=max(0,min(duration-0.1,t));lastTime=elapsed
        if file != nil {schedule(elapsed);if playing {node.play()}}
        else {
            let key=UUID();seekID=key
            let tolerance=CMTime(seconds:0.08,preferredTimescale:600)
            audio.seek(to:CMTime(seconds:elapsed,preferredTimescale:600),toleranceBefore:tolerance,toleranceAfter:tolerance){[weak self] _ in
                Task { @MainActor in
                    guard let self,self.seekID==key else{return}
                    self.seekID=nil
                    let actual=self.audio.currentTime().seconds
                    if actual.isFinite {self.objectWillChange.send();self.elapsed=max(0,actual)}
                    self.info()
                }
            }
        }
        info()
    }
    func resume(){
        guard current != nil && !loading else{return}
        if ended || audio.currentItem?.status == .failed {load();return}
        do {
            try AVAudioSession.sharedInstance().setActive(true)
            if file != nil {if !engine.isRunning {try engine.start()};node.play()} else {audio.play()}
            playing=true;info()
        }catch{Diagnostics.shared.record(.playback,error);message=error.localizedDescription}
    }
    func pause(){if playing {elapsed=playhead()};if loading {task?.cancel();loading=false;ended=true};audio.pause();node.pause();playing=false;info()}
    func toggle(){if playing || loading {pause()} else {resume()}}
    func swipe(_ action:PlayerSwipe){
        switch action {
        case .previous:
            if index>0 {index-=1;load()}
            else if mode==1 && !queue.isEmpty {index=queue.count-1;load()}
            else {seek(0)}
        case .next:if index+1<queue.count || wave || mode==1 {next()}
        case .none:break
        }
    }
    func previous(){if elapsed>3 || index==0 {seek(0)} else {index-=1;load()}}
    func next(_ auto:Bool=false){
        if auto && mode==2 {load();return}
        if index+1<queue.count {index+=1;load()}
        else if wave {pause();ended=true;extend()}
        else if mode==1 {index=0;load()}
        else {pause();ended=true}
    }
    private(set) var stationTaste:WaveTaste?
    func recommendations(_ taste:WaveTaste,seed:Song?=nil,skip:Set<String>=[]) async throws -> [Song]{
        let likes=lib.favorites+lib.cloudLikes
        let seeds=Discovery.seeds(seed,lib.recent,likes,lib.heard,lib.hidden)
        let excluded=taste.exclude(hidden:lib.hidden,heard:lib.heard,known:lib.recent+likes).union(skip)
        return try await Cloud.shared.station(seeds,taste:taste,likes:likes,excluding:excluded)
    }
    func playStation(_ items:[Song],taste:WaveTaste?){
        guard !items.isEmpty else{return}
        stationTaste=taste
        start(items,radio:true)
    }
    func radio(_ seed:Song?=nil,taste:WaveTaste=WaveTaste()){
        sessionID=UUID();let key=sessionID;refill?.cancel();refill=nil
        wave=false;finding=true
        refill=Task {
            do {
                let items=try await recommendations(taste,seed:seed)
                guard key==sessionID else{return}
                guard !items.isEmpty else {throw Problem("Пока нет новых рекомендаций.")}
                playStation(items,taste:seed==nil ? taste:nil)
            }catch{if key==sessionID {finding=false;message=error.localizedDescription;refill=nil}}
        }
    }
    func extend(){
        guard refill==nil else{return}
        let key=sessionID, seen=Set(queue.map(\.id)).union(lib.hidden)
        refill=Task {
            defer {if sessionID==key {refill=nil}}
            do {
                let more=try await recommendations(stationTaste ?? WaveTaste(),seed:current,skip:seen)
                guard key==sessionID else{return}
                queue+=more;original+=more
                if ended && !more.isEmpty {next()} else if ended {message="Рекомендации закончились. Запустите новую волну."}
            }catch{if key==sessionID && ended {message=error.localizedDescription}}
        }
    }
    func saveLocal(_ s:Song){
        if saved(s){lib.favorites.removeAll{$0.id==s.id}}else{lib.favorites.insert(s,at:0)}
        if current?.id==s.id {info()}
    }
    func saved(_ s:Song)->Bool{lib.favorites.contains{$0.id==s.id}}
    func importFiles(_ urls:[URL]){
        for url in urls {
            let access=url.startAccessingSecurityScopedResource()
            defer {if access {url.stopAccessingSecurityScopedResource()}}
            do {
                let f=try AVAudioFile(forReading:url)
                let id=UUID().uuidString,path=id+"."+url.pathExtension
                try FileManager.default.copyItem(at:url,to:Self.home.appending(path:path))
                lib.files.append(Song(id:id,title:url.deletingPathExtension().lastPathComponent,artist:"На iPhone",file:path,seconds:Double(f.length)/f.processingFormat.sampleRate))
            }catch{Diagnostics.shared.record(.playback,error);message=error.localizedDescription}
        }
    }
}
