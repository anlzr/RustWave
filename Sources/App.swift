import SwiftUI
import UniformTypeIdentifiers
@main struct RustWave: App {
    @StateObject var p=Player()
    @LocalState private var interaction=PlayerInteraction()
    @AppStorage(LibrarySizing.key) var libraryScale=100.0
    var body: some Scene {
        WindowGroup { Root().environmentObject(p).environmentObject(interaction).environment(\.librarySizing,LibrarySizing(libraryScale)).tint(.pink).onOpenURL{p.receiveAuthLink($0)} }
    }
}
private struct LibraryInteraction:ViewModifier {
    @EnvironmentObject private var interaction:PlayerInteraction
    func body(content:Content)->some View {
        content.allowsHitTesting(!interaction.expanded)
            .accessibilityHidden(interaction.expanded)
            .onChange(of:interaction.expanded){
                if interaction.expanded {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil)
                }
            }
    }
}
struct Root:View {
    @EnvironmentObject var p:Player
    @LocalState var tab=0
    var body:some View {
        TabView(selection:$tab){
            NavigationStack{Home()}.safeAreaInset(edge:.bottom,spacing:0){DockSpace(tab:0)}.tabItem{Label("Главная",systemImage:"house.fill")}.tag(0)
            NavigationStack{Shelf()}.safeAreaInset(edge:.bottom,spacing:0){DockSpace(tab:1)}.tabItem{Label("Медиатека",systemImage:"music.note.list")}.tag(1)
            NavigationStack{Search()}.safeAreaInset(edge:.bottom,spacing:0){DockSpace(tab:2)}.tabItem{Label("Поиск",systemImage:"magnifyingglass")}.tag(2)
        }
        .modifier(LibraryInteraction())
        .overlayPreferenceValue(PlayerDock.self){bounds in PlayerStage(dock:bounds[tab])}
        .overlay(alignment:.top){DownloadNote()}
        .sheet(item:$p.adding){s in Add(song:s)}
        .modifier(Notice())
        .task{
            do{try await p.connect()}
            catch let error as URLError where [.notConnectedToInternet,.networkConnectionLost,.cannotFindHost,.timedOut].contains(error.code) {
                if p.downloads.isEmpty && p.lib.files.isEmpty {p.message=error.localizedDescription}
            }catch{p.message=error.localizedDescription}
        }
    }
}
struct Notice:ViewModifier {
    @EnvironmentObject var p:Player
    func body(content:Content)->some View {
        content.alert("RustWave",isPresented:Binding(get:{p.message != nil},set:{if !$0 {p.message=nil}})){Button("ОК"){p.message=nil}} message:{Text(p.message ?? "")}
    }
}
struct Art:View {
    var url:URL?
    var size:CGFloat
    var body:some View {
        ZStack {
            LinearGradient(colors:[.pink,.indigo],startPoint:.topLeading,endPoint:.bottomTrailing)
            Image(systemName:"waveform").symbolRenderingMode(.hierarchical).font(.system(size:size*0.4)).foregroundStyle(.white.opacity(0.85))
            CoverPhoto(url:url,small:size<=64)
        }.frame(width:size,height:size).clipShape(RoundedRectangle(cornerRadius:min(18,size*0.14)))
    }
}
struct TrackLine:View {
    @Environment(\.librarySizing) var sizing
    @ScaledMetric(relativeTo:.body) private var titleSize:CGFloat=16
    @ScaledMetric(relativeTo:.footnote) private var artistSize:CGFloat=13
    let song:Song
    var body:some View {
        HStack(spacing:10*sizing.factor){
            Art(url:song.cover,size:sizing.art)
            VStack(alignment:.leading,spacing:2*sizing.factor){
                Text(song.title).font(.system(size:titleSize*sizing.factor,weight:.medium))
                Text(song.artist).font(.system(size:artistSize*sizing.factor)).foregroundStyle(.secondary)
            }.lineLimit(1)
            Spacer()
        }.frame(minHeight:44).contentShape(Rectangle())
    }
}
struct Actions:View {
    @EnvironmentObject var p:Player
    let s:Song
    var body:some View {
        Button(p.likeTitle(s),systemImage:"star"){p.tapLike(s)}.disabled(p.pendingLikes[s.id] != nil)
        if s.file==nil {
            Button(p.saved(s) ? "Убрать из избранного на iPhone":"В избранное на iPhone",systemImage:"bookmark"){p.saveLocal(s)}
        }
        Button("Далее",systemImage:"text.insert"){p.enqueue(s,first:true)}
        Button("В конец очереди",systemImage:"text.append"){p.enqueue(s)}
        Button("В плейлист",systemImage:"plus"){p.adding=s}
        if s.file==nil {
            Button("Волна по треку",systemImage:"waveform"){p.radio(s)}
            Button("Скрыть из волны",systemImage:"minus.circle"){p.lib.hidden.insert(s.id);if p.wave && p.current==s {p.next()}}
            if !p.lib.profile.isEmpty {
                Button("Сделать репост в SoundCloud",systemImage:"arrow.2.squarepath"){p.social(s,true,false)}
            }
            if let url=s.link {Link("Открыть в SoundCloud",destination:url);ShareLink(item:url)}
        }
    }
}
struct Rows:View {
    @EnvironmentObject var p:Player
    @Environment(\.librarySizing) var sizing
    let items:[Song]
    var preview=false
    var body:some View {
        ForEach(items.indices,id:\.self){i in
            let s=items[i]
            HStack(spacing:3) {
                if preview {TrackLine(song:s)}
                else {Button{p.start(items,i)}label:{TrackLine(song:s)}.buttonStyle(.plain)}
                if p.current?.id==s.id {Image(systemName:"waveform").font(.caption).foregroundStyle(.pink)}
                if preview {
                    if s.file==nil {
                        let stored=p.stored(s) != nil
                        Image(systemName:stored ? "checkmark.circle.fill":"arrow.down.circle")
                            .foregroundStyle(stored ? Color.green:Color.pink)
                            .font(.system(size:19*sizing.factor)).frame(width:36,height:44)
                    }
                    Image(systemName:"ellipsis.circle.fill").symbolRenderingMode(.hierarchical)
                        .font(.system(size:18*sizing.factor)).foregroundStyle(.pink).frame(width:36,height:44)
                }else{
                    DownloadButton(song:s,iconScale:sizing.factor)
                    Menu{Actions(s:s)}label:{
                        Image(systemName:"ellipsis.circle.fill").symbolRenderingMode(.hierarchical)
                            .font(.system(size:18*sizing.factor)).frame(width:36,height:44)
                    }.buttonStyle(.borderless)
                }
            }.contextMenu{if !preview {Actions(s:s)}}.compactTrackInsets()
        }
    }
}
struct Banner:View {
    @EnvironmentObject private var interaction:PlayerInteraction
    @EnvironmentObject var p:Player
    @Environment(\.accessibilityReduceMotion) var reduce
    var body:some View {
        Button{if p.wave && p.playing {interaction.expanded=true}else if !p.finding {p.radio()}}label:{
            ZStack(alignment:.bottomLeading){
                LinearGradient(colors:[Color(red:0.21,green:0.04,blue:0.34),.purple,.pink,.orange],startPoint:.bottomLeading,endPoint:.topTrailing)
                TimelineView(.animation(minimumInterval:1/25,paused:reduce || interaction.expanded || interaction.tracking)){ t in
                    Canvas {ctx,size in
                        let phase=t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:20)*0.94
                        for i in 0..<38 {
                            var line=Path()
                            let a=Double(i)/38
                            for x in stride(from:0.0,through:Double(size.width)+3,by:3){
                                let r=x/Double(size.width)
                                let y=89+sin(5*r+phase+2*a)*42+cos(9*r-phase+3*a)*19+a*38
                                let point=CGPoint(x:x,y:y)
                                if x==0 {line.move(to:point)} else {line.addLine(to:point)}
                            }
                            ctx.stroke(line,with:.color(.white.opacity(0.22+a*0.46)),lineWidth:1)
                        }
                    }
                }
                LinearGradient(colors:[.clear,.black.opacity(0.52)],startPoint:.center,endPoint:.bottom)
                HStack{
                    VStack(alignment:.leading){Text("Моя волна").font(.title.bold());Text(p.finding ? "Подбираем треки…" : p.wave ? "Сейчас играет":"По вашим лайкам и истории").font(.footnote.weight(.medium))}
                    Spacer();Image(systemName:p.wave ? "waveform.circle.fill":"play.circle.fill").font(.system(size:48))
                }.foregroundStyle(.white).padding(18)
            }.frame(height:218).clipShape(RoundedRectangle(cornerRadius:22))
        }.buttonStyle(.plain)
    }
}
struct Home:View {
    @Environment(\.librarySizing) var sizing
    @EnvironmentObject var p:Player
    @LocalState var picks=[Song]()
    @LocalState var error=""
    @LocalState var reels=false
    @LocalState var source=MixSource.suggested
    @LocalState var fetching=true
    private var tracks:[Song] {
        switch source {
        case .suggested:return picks.filter{!p.lib.hidden.contains($0.id)}
        case .likes:return p.lib.cloudLikes
        case .favorites:return p.lib.favorites
        case .local:return p.downloads.map(\.song)+p.lib.files
        }
    }
    func refresh() async {
        fetching=true
        defer{fetching=false}
        do {picks=try await Cloud.shared.wave(Discovery.seeds(nil,p.lib.recent,p.lib.favorites+p.lib.cloudLikes,p.lib.heard,p.lib.hidden),excluding:p.lib.hidden);error=""}
        catch {self.error=error.localizedDescription}
    }
    var body:some View {
        ScrollView{
            LazyVStack(alignment:.leading,spacing:10){
                Banner()
                Button{reels=true}label:{Label("Рилсы",systemImage:"rectangle.stack.fill").font(.headline).frame(maxWidth:.infinity).padding(.vertical,7)}.buttonStyle(.bordered).disabled(!picks.contains{!p.lib.hidden.contains($0.id)})
                if !p.lib.recent.isEmpty {
                    Text("Недавно слушали").font(.title3.bold())
                    HistoryCarousel()
                }
                MixPicker(source:$source)
                let items=tracks
                if items.isEmpty {
                    if source == .suggested && fetching {
                        PulseLabel(title:"Подбираем треки…").frame(maxWidth:.infinity)
                    }else if source == .suggested && !error.isEmpty {
                        Text(error);Button("Повторить"){Task{await refresh()}}
                    }else{Text(source.empty).font(.subheadline).foregroundStyle(.secondary)}
                }else{
                    LazyVStack(spacing:2*sizing.inset){Rows(items:items)}.id(source).transition(.opacity)
                }
            }.padding(.horizontal).padding(.bottom)
        }
        .background(LinearGradient(colors:[source.tint.opacity(0.13),.clear],startPoint:.topLeading,endPoint:.bottom).ignoresSafeArea())
        .navigationTitle("Главная").refreshable{
            if source == .likes && !p.lib.profile.isEmpty {
                do{try await p.syncLikes()}catch{p.message=error.localizedDescription}
            }else if source == .suggested {await refresh()}
        }.task{if picks.isEmpty {await refresh()}}
        .toolbar{NavigationLink{Account()}label:{Image(systemName:"person.crop.circle").font(.title2)}}
        .fullScreenCover(isPresented:$reels){Reels(items:picks.filter{!p.lib.hidden.contains($0.id)})}
    }
}
struct Search:View {
    @LocalState var text=""
    @LocalState var scope=0
    @LocalState var key=""
    var body:some View {
        VStack {
            Picker("Тип",selection:$scope){Text("Треки").tag(0);Text("Артисты").tag(1);Text("Плейлисты").tag(2)}.pickerStyle(.segmented).padding(.horizontal)
            if key.isEmpty {ContentUnavailableView("Поиск в SoundCloud",systemImage:"magnifyingglass",description:Text("Введите название и нажмите «Найти»."))}
            else {Catalog(title:"Поиск",path:["search/tracks","search/users","search/playlists"][scope],query:key,hits:scope>0).id("\(scope)"+key)}
        }.searchable(text:$text,prompt:"Песни, артисты и плейлисты").onSubmit(of:.search){key=text.trimmingCharacters(in:.whitespacesAndNewlines)}.onChange(of:text){if text.isEmpty {key=""}}.navigationTitle("Поиск")
    }
}
struct Catalog:View {
    @Environment(\.librarySizing) var sizing
    @ScaledMetric(relativeTo:.body) private var hitSize:CGFloat=16
    @EnvironmentObject var p:Player
    var title:String
    var path:String
    var query:String?=nil
    var hits=false
    @LocalState var songs=[Song]()
    @LocalState var results=[Hit]()
    @LocalState var footer="Загрузка…"
    func refresh()async {
        do{
            if hits {results=try await Cloud.shared.hits(path,query)}
            else {songs=try await Cloud.shared.list(path,query:query)}
            footer="Ничего не найдено"
        }catch{Diagnostics.shared.record(.playlist,error);footer=error.localizedDescription}
    }
    var body:some View {
        List {
            if path.hasPrefix("users/") && path.hasSuffix("/tracks") {
                NavigationLink("Плейлисты"){Catalog(title:"Плейлисты",path:String(path.dropLast(6))+"playlists",hits:true)}
            }
            if songs.isEmpty && results.isEmpty {if footer=="Загрузка…" {PulseLabel(title:footer)} else {Text(footer).foregroundStyle(.secondary)}}
            ForEach(results){hit in
                HStack {
                    NavigationLink{Catalog(title:hit.title,path:hit.path)}label:{HStack{Art(url:hit.art,size:sizing.art);Text(hit.title).font(.system(size:hitSize*sizing.factor,weight:.medium)).lineLimit(2)}}
                    if hit.path.hasPrefix("playlists/") {
                        BatchButton(title:"Скачать подборку",remotePath:hit.path,compact:true,collectionName:hit.title)
                    }
                }.compactTrackInsets()
            }
            if path.hasPrefix("playlists/") && !songs.isEmpty {
                BatchButton(tracks:songs,title:"Скачать подборку")
                BatchPanel()
            }
            if !songs.isEmpty {PlayButtons(items:songs);Rows(items:songs)}
        }.listStyle(.plain).navigationBarTitleDisplayMode(.inline).navigationTitle(title).task{await refresh()}.refreshable{await refresh()}
    }
}
struct PlayButtons:View {
    @EnvironmentObject var p:Player
    var items:[Song]
    var body:some View {
        HStack{
            Button{p.start(items)}label:{Label("Слушать",systemImage:"play.fill").frame(maxWidth:.infinity)}
            Button{p.start(items,mix:true)}label:{Label("Микс",systemImage:"shuffle").frame(maxWidth:.infinity)}
        }.buttonStyle(.bordered).disabled(items.isEmpty)
    }
}

typealias LocalState<Value> = SwiftUI.State<Value>


extension View {
    func compactTrackInsets()->some View {
        modifier(RowInsets())
    }
}
