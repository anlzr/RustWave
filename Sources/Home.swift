import SwiftUI

private enum Feed:String,CaseIterable {
    case suggested="Для вас", trends="Тренды", likes="Лайки", favorites="Избранное", local="Офлайн"
    var symbol:String {
        switch self {
        case .suggested:return "waveform"
        case .trends:return "chart.line.uptrend.xyaxis"
        case .likes:return "heart.fill"
        case .favorites:return "bookmark.fill"
        case .local:return "arrow.down.circle.fill"
        }
    }
    var empty:String {
        switch self {
        case .suggested:return "Измените настройки волны или обновите подборку."
        case .trends:return "Не удалось получить чарт SoundCloud."
        case .likes:return "Здесь появятся ваши лайки SoundCloud."
        case .favorites:return "Добавляйте треки в избранное через меню трека."
        case .local:return "Здесь появятся загрузки и музыка из «Файлов»."
        }
    }
}

private struct FeedLabel:View {
    let feed:Feed
    let tracks:[Song]
    let selected:Bool
    private var sample:[Song] {
        var seen=Set<String>()
        return Array(tracks.prefix(15).filter{seen.insert($0.artist).inserted}.prefix(2))
    }
    var body:some View {
        let preview=sample
        HStack(spacing:10){
            HStack(spacing:-9){
                ForEach(0..<2,id:\.self){i in
                    ZStack {
                        Circle().fill(i==0 ? Color(white:0.23):Color(white:0.16))
                        Image(systemName:i==0 ? feed.symbol:"music.note").font(.subheadline.bold()).foregroundStyle(.yellow)
                        if i<preview.count {CoverPhoto(url:preview[i].cover,small:true)}
                    }.frame(width:36,height:36).clipShape(Circle())
                        .overlay(Circle().stroke(.black.opacity(0.35),lineWidth:1))
                }
            }.accessibilityHidden(true)
            VStack(alignment:.leading,spacing:1) {
                Text(feed.rawValue).font(.system(size:20,weight:.heavy)).tracking(-0.4)
                Text(preview.isEmpty ? (feed == .trends ? "SoundCloud":feed == .suggested ? "Моя волна":"Медиатека"):preview.map(\.artist).joined(separator:", "))
                    .font(.system(size:14,weight:.medium)).opacity(0.56)
            }.frame(width:112,alignment:.leading).lineLimit(1)
        }.padding(.horizontal,12).frame(height:62)
            .background(.white.opacity(selected ? 0.095:0),in:Capsule())
            .opacity(selected ? 1:0.56).contentShape(Capsule())
            .accessibilityElement(children:.combine).accessibilityAddTraits(selected ? .isSelected:[])
    }
}

private struct ShortcutTile:View {
    let title:String
    let symbol:String
    let tint:Color
    let track:Song?
    var body:some View {
        HStack(spacing:12){
            ZStack{
                RoundedRectangle(cornerRadius:5).fill(tint.opacity(0.25)).offset(x:7,y:-7)
                RoundedRectangle(cornerRadius:5).fill(tint.gradient)
                Image(systemName:symbol).font(.title2.bold())
                if let track {CoverPhoto(url:track.cover,small:true).frame(width:52,height:52).clipShape(RoundedRectangle(cornerRadius:5))}
            }.frame(width:52,height:52).padding(.trailing,7).padding(.top,7)
            VStack(alignment:.leading,spacing:3){
                Text(title).font(.system(size:17,weight:.semibold)).lineLimit(2)
                if let track {Text(track.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)}
            }
        }.frame(width:174,alignment:.leading).contentShape(Rectangle())
    }
}

struct Home:View {
    @Binding var tab:Int
    @Environment(\.librarySizing) private var sizing
    @Environment(\.accessibilityReduceMotion) private var reduce
    @EnvironmentObject private var p:Player
    @LocalState private var taste=WaveTaste.saved
    @LocalState private var tune=false
    @LocalState private var reels=false
    @LocalState private var feed=Feed.suggested
    @LocalState private var picks=[Song]()
    @LocalState private var trends=[Song]()
    @LocalState private var fetched:WaveTaste?
    @LocalState private var errors=[Feed:String]()
    @LocalState private var pending=[Feed:UUID]()
    @LocalState private var retuneFrom:WaveTaste?
    private func tracks(_ source:Feed)->[Song] {
        switch source {
        case .suggested:return fetched==taste ? picks.filter{!p.lib.hidden.contains($0.id)}:[]
        case .trends:return trends.filter{!p.lib.hidden.contains($0.id)}
        case .likes:return p.lib.cloudLikes
        case .favorites:return p.lib.favorites
        case .local:return p.downloads.map(\.song)+p.lib.files
        }
    }
    private func refresh(_ source:Feed) async {
        let id=UUID(),options=taste
        pending[source]=id
        errors[source]=nil
        defer{if pending[source]==id {pending[source]=nil}}
        do {
            switch source {
            case .suggested:
                let songs=try await p.recommendations(options)
                guard !Task.isCancelled,pending[source]==id,options==taste else{return}
                picks=songs;fetched=options
                if let original=retuneFrom,p.wave,p.stationTaste==original,p.playing || p.loading {
                    if songs.isEmpty {p.message="По этим настройкам треков не нашлось."}
                    else {p.playStation(songs,taste:options)}
                }
                retuneFrom=nil
            case .trends:
                let songs=try await Cloud.shared.list("charts")
                guard !Task.isCancelled,pending[source]==id else{return}
                trends=songs
            case .likes:if !p.lib.profile.isEmpty {try await p.syncLikes()}
            default:break
            }
        } catch {
            if !Task.isCancelled,pending[source]==id {
                errors[source]=error.localizedDescription
                if source == .suggested,retuneFrom != nil {retuneFrom=nil;p.message=error.localizedDescription}
            }
        }
    }
    private func play(){
        if p.wave && p.stationTaste==taste {p.toggle();return}
        let songs=tracks(.suggested)
        if songs.isEmpty {p.radio(taste:taste)} else {p.playStation(songs,taste:taste)}
    }
    private func apply(_ value:WaveTaste) {
        feed = .suggested
        guard taste != value else{return}
        retuneFrom=p.wave && (p.playing || p.loading) && (p.stationTaste==taste || p.stationTaste==retuneFrom) ? p.stationTaste:nil
        taste=value;value.save()
        if p.finding {p.radio(taste:value)}
    }
    private var feeds:some View {
        ScrollViewReader{proxy in
            ScrollView(.horizontal,showsIndicators:false){
                HStack(spacing:1){
                    ForEach(Feed.allCases,id:\.self){item in
                        Button{feed=item}label:{
                            FeedLabel(feed:item,tracks:tracks(item),selected:feed==item)
                        }.buttonStyle(.plain).id(item)
                    }
                }.padding(.horizontal,6)
            }.onChange(of:feed){
                withAnimation(reduce ? nil:.easeInOut(duration:0.25)){proxy.scrollTo(feed,anchor:.center)}
            }
        }
    }
    private var shortcuts:some View {
        ScrollView(.horizontal,showsIndicators:false){
            HStack(spacing:16) {
                NavigationLink{LikesDestination()}label:{
                    ShortcutTile(title:"Мне нравится",symbol:"heart.fill",tint:.red,track:p.lib.cloudLikes.first)
                }
                NavigationLink{CollectionView(title:"История",items:p.lib.recent)}label:{
                    ShortcutTile(title:"История",symbol:"clock.arrow.circlepath",tint:.orange,track:p.lib.recent.first)
                }
                Button{reels=true}label:{
                    ShortcutTile(title:"Рилсы",symbol:"rectangle.stack.fill",tint:.purple,track:tracks(.suggested).first)
                }.disabled(tracks(.suggested).isEmpty)
                NavigationLink{DownloadLibrary()}label:{
                    ShortcutTile(title:"Загрузки",symbol:"arrow.down.circle.fill",tint:.teal,track:p.downloads.first?.song)
                }
            }.buttonStyle(.plain).padding(.horizontal,16)
        }
    }
    @ViewBuilder private var results:some View {
        let songs=tracks(feed)
        if songs.isEmpty {
            VStack(spacing:12) {
                if pending[feed] != nil {PulseLabel(title:"Подбираем треки…")}
                else if feed == .likes && p.lib.profile.isEmpty {
                    NavigationLink{Account()}label:{Label("Подключить SoundCloud",systemImage:"person.circle")}
                }else{
                    Text(errors[feed] ?? feed.empty).font(.subheadline).foregroundStyle(.secondary)
                    if feed == .suggested || feed == .trends || errors[feed] != nil {
                        Button("Обновить"){Task{await refresh(feed)}}.buttonStyle(.bordered)
                    }
                }
            }.multilineTextAlignment(.center).frame(maxWidth:.infinity,minHeight:84)
        }else{
            LazyVStack(alignment:.leading,spacing:2*sizing.inset) {
                HStack{
                    Text(feed.rawValue).font(.title2.bold())
                    Spacer()
                    Button{p.start(songs)}label:{Image(systemName:"play.fill").frame(width:44,height:44)}
                        .accessibilityLabel("Слушать подборку")
                }
                Rows(items:songs)
            }.id(feed)
        }
    }
    var body:some View {
        GeometryReader { geo in
            ScrollView(showsIndicators:false){
                LazyVStack(alignment:.leading,spacing:0) {
                    WaveHeader(tab:$tab)
                    StationHero(taste:taste,play:play,tune:{tune=true})
                        .frame(height:max(262,min(geo.size.width*1.17,geo.size.height-155)))
                    feeds
                    if feed == .suggested {
                        shortcuts.padding(.top,26)
                        if !p.lib.recent.isEmpty {
                            Text("Недавно слушали").font(.title2.bold()).padding(.top,24).padding(.horizontal,16)
                            HistoryCarousel().contentMargins(.horizontal,16,for:.scrollContent).padding(.top,12)
                        }
                    }
                    results.padding(.horizontal,16).padding(.vertical,16)
                }
            }.refreshable{await refresh(feed)}
        }
        .background(Color.black.ignoresSafeArea()).foregroundStyle(.white)
        .toolbar(.hidden,for:.navigationBar)
        .task(id:taste){
            if fetched != taste || picks.isEmpty || retuneFrom != nil {await refresh(.suggested)}
            if !Task.isCancelled,trends.isEmpty,pending[.trends]==nil {await refresh(.trends)}
        }
        .onChange(of:feed){
            if feed == .trends && trends.isEmpty && pending[.trends]==nil {Task{await refresh(.trends)}}
        }
        .sheet(isPresented:$tune){WaveTuning(draft:taste,apply:apply)}
        .fullScreenCover(isPresented:$reels){Reels(items:tracks(.suggested))}
    }
}
