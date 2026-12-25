import SwiftUI
import AVKit
struct Route:UIViewRepresentable {
    func makeUIView(context:Context)->AVRoutePickerView {let v=AVRoutePickerView();v.tintColor = .white;return v}
    func updateUIView(_ uiView:AVRoutePickerView,context:Context){}
}
struct Play:View {
    @EnvironmentObject var p:Player
    var size:CGFloat
    var body:some View {
        Button{p.toggle()}label:{
            ZStack{
                if p.loading {ProgressView()}
                else {Image(systemName:p.playing ? "pause.fill":"play.fill").font(.system(size:size)).contentTransition(.symbolEffect(.replace)).animation(.smooth(duration:0.2),value:p.playing)}
            }.frame(width:max(44,size+12),height:max(44,size+12))
        }.accessibilityLabel(p.playing ? "Пауза":"Слушать")
    }
}
enum PlayerLayout {
    static func side(_ size:CGSize)->CGFloat {max(144,min(size.width-48,size.height-392))}
}
struct Now:View {
    @EnvironmentObject private var interaction:PlayerInteraction
    @EnvironmentObject var p:Player
    @Binding var panel:PlayerPanel
    @Binding var focused:Bool
    @Environment(\.accessibilityReduceMotion) var reduce
    var showQueue:Bool {panel == .queue}
    var showLyrics:Bool {panel == .lyrics}
    private func toggle(_ choice:PlayerPanel){
        withAnimation(reduce ? nil:.smooth(duration:0.35)){panel = panel == choice ? .cover:choice}
    }
    let motion:PlayerMotion
    @LocalState var equalizer=false
    var body:some View {
        if let s=p.current {
            GeometryReader{geo in
                let side=PlayerLayout.side(geo.size)
                ScrollView(showsIndicators:false){
                    VStack(spacing:10){
                        HStack{
                            Button{interaction.expanded=false}label:{Image(systemName:"chevron.down").frame(width:44,height:44)}.accessibilityLabel("Свернуть плеер")
                            if panel != .cover {Art(url:s.cover,size:38)}
                            Spacer()
                            Text(showLyrics ? "ТЕКСТ ПЕСНИ":showQueue ? "ОЧЕРЕДЬ  ·  \(p.index+1)/\(p.queue.count)":p.wave ? "МОЯ ВОЛНА":"СЕЙЧАС ИГРАЕТ")
                                .font(.caption.bold()).tracking(1).lineLimit(1)
                            Spacer()
                            Menu{
                                Button("В плейлист",systemImage:"plus"){p.adding=s}
                                if s.file != nil {Button("Эквалайзер",systemImage:"slider.horizontal.3"){equalizer=true}}
                                else {
                                    Button("Волна по треку",systemImage:"waveform"){p.radio(s)}
                                    Button("Скрыть из волны",systemImage:"minus.circle"){p.lib.hidden.insert(s.id);p.next()}
                                }
                                if let link=s.link {ShareLink(item:link)}
                            }label:{Image(systemName:"ellipsis.circle.fill").symbolRenderingMode(.hierarchical).font(.title2).frame(width:44,height:44)}
                        }.modifier(PlayerTouch(motion:motion))
                        Spacer(minLength:2)
                        Group {
                            switch panel {
                            case .lyrics:LyricsPanel(song:s).id(s.id)
                            case .queue:QueuePanel()
                            case .cover:
                                ZStack {
                                    PlayerArtwork(motion:motion,url:s.cover,small:false)
                                        .allowsHitTesting(false)
                                }.frame(width:side,height:side)
                                    .modifier(PlayerTouch(motion:motion))
                                    .accessibilityHidden(true)
                            }
                        }.frame(height:side).id(panel)
                        .transition(reduce ? .opacity:.opacity.combined(with:.offset(y:12)))
                        Spacer(minLength:6)
                        HStack{
                            VStack(alignment:.leading,spacing:4){Text(s.title).font(.title2.bold());Text(s.artist).font(.title3).opacity(0.7)}.lineLimit(1).contentTransition(.opacity).animation(.smooth(duration:0.25),value:s.id)
                            Spacer()
                            DownloadButton(song:s)
                            Transport(part:.star,large:true,song:s)
                        }
                        VStack(spacing:2){
                            if p.streamLabel=="Офлайн" {Label("Офлайн",systemImage:"checkmark.circle.fill").font(.caption.bold())}
                            else if s.file==nil {
                                Menu{QualityOptions()}label:{
                                    Label(p.streamLabel.isEmpty ? p.quality.rawValue:p.streamLabel,systemImage:"waveform")
                                        .font(.caption.bold()).padding(.horizontal,12).padding(.vertical,6).background(.white.opacity(0.16),in:Capsule())
                                }
                            }
                            Scrubber(focused:$focused,visible:interaction.expanded).id(s.id)
                        }
                        HStack{
                            Button{p.shuffle()}label:{Image(systemName:"shuffle").opacity(p.shuffled ? 1:0.45)}
                            Spacer();Button{PlayerHaptics.shared.button();p.previous()}label:{Image(systemName:"backward.fill").font(.title)}
                            Spacer();Transport(part:.play,large:true,song:s);Spacer()
                            Transport(part:.next,large:true,song:s);Spacer()
                            Button{p.mode=(p.mode+1)%3}label:{Image(systemName:p.mode==2 ? "repeat.1":"repeat").opacity(p.mode==0 ? 0.45:1)}
                        }.padding(.vertical,4)
                        HStack {
                            Menu{
                                ForEach([5,15,30,45,60],id:\.self){m in Button("\(m) мин"){p.end=Date().addingTimeInterval(Double(m*60))}}
                                if p.end != nil {Button("Выключить таймер"){p.end=nil}}
                            }label:{if let end=p.end {Text(end,style:.timer).font(.caption)}else{Image(systemName:"moon.zzz.fill").symbolRenderingMode(.hierarchical)}}
                            Spacer()
                            Button{toggle(.lyrics)}label:{
                                Image(systemName:showLyrics ? "quote.bubble.fill":"quote.bubble").frame(width:44,height:44)
                                    .background(.white.opacity(showLyrics ? 0.18:0),in:Circle())
                            }.accessibilityLabel(showLyrics ? "Скрыть текст":"Текст песни")
                            Spacer();Route().frame(width:44,height:44);Spacer()
                            Button{toggle(.queue)}label:{Image(systemName:showQueue ? "list.bullet.circle.fill":"list.bullet").frame(width:44,height:44).background(.white.opacity(showQueue ? 0.18:0),in:Circle())}.accessibilityLabel(showQueue ? "Скрыть очередь":"Очередь")
                        }.font(.title2).padding(.horizontal,24)
                    }.padding(.horizontal,24).padding(.vertical,10).frame(minHeight:geo.size.height)
                }.scrollBounceBehavior(.basedOnSize)
            }.foregroundStyle(.white).tint(.white).environment(\.colorScheme,.dark)
            .accessibilityAction(.escape){interaction.expanded=false}
            .sheet(isPresented:$equalizer){NavigationStack{Equalizer()}}
        }
    }
}
struct Reels:View {
    @EnvironmentObject var p:Player
    @Environment(\.dismiss) var dismiss
    @LocalState var items:[Song]
    @LocalState var position:String?
    @LocalState var fetching=false
    var body:some View {
        GeometryReader{g in
            ScrollView(.vertical,showsIndicators:false){
                LazyVStack(spacing:0){
                    ForEach(items){s in
                        ZStack{
                            Color.indigo
                            CoverPhoto(url:s.cover).frame(width:g.size.width,height:g.size.height).clipped().blur(radius:35)
                            Color.black.opacity(0.5)
                            VStack(spacing:20){
                                Art(url:s.cover,size:min(g.size.width*0.8,g.size.height*0.5))
                                Text(s.title).font(.title2.bold()).lineLimit(2)
                                Text(s.artist).opacity(0.75)
                                HStack(spacing:42){
                                    Button{p.lib.hidden.insert(s.id);if let i=items.firstIndex(of:s),i+1<items.count{withAnimation{position=items[i+1].id}}}label:{Image(systemName:"minus.circle")}
                                    Play(size:36)
                                    Button{p.tapLike(s)}label:{Image(systemName:p.liked(s) ? "star.fill":"star")}.accessibilityLabel(p.likeTitle(s))
                                }.font(.title)
                            }.padding()
                        }.frame(width:g.size.width,height:g.size.height).clipped().id(s.id)
                    }
                }.scrollTargetLayout()
            }.scrollTargetBehavior(.paging).scrollPosition(id:$position)
            .onAppear{position=items.first?.id}
            .onChange(of:position){if let i=items.firstIndex(where:{$0.id==position}){
                p.start(items,i)
                if i>=items.count-4 && !fetching {
                    fetching=true
                    Task{
                        defer{fetching=false}
                        do{items += try await Cloud.shared.wave([items[i].id],excluding:Set(items.map(\.id)).union(p.lib.hidden))}
                        catch{p.message=error.localizedDescription}
                    }
                }
            }}
            .onChange(of:p.current?.id){if let id=p.current?.id,id != position,items.contains(where:{$0.id==id}) {position=id}}
        }.overlay(alignment:.topTrailing){Button{dismiss()}label:{Image(systemName:"xmark.circle.fill").font(.largeTitle).padding()}}.background(.black).foregroundStyle(.white).tint(.white).modifier(Notice())
    }
}



struct QualityOptions:View {
    var inShelf=false
    @EnvironmentObject var p:Player
    var body:some View {
        Picker(selection:Binding(get:{p.quality},set:{p.selectQuality($0)})){
            ForEach(Quality.allCases,id:\.self){q in
                Label(q.rawValue,systemImage:q == .automatic ? "antenna.radiowaves.left.and.right" : q == .best ? "waveform" : "leaf.fill").tag(q)
            }
        } label:{
            if inShelf {ShelfLabel("Качество","hifispeaker.fill",.blue)} else {Text("Качество")}
        }
    }
}
