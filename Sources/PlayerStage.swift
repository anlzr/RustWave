import SwiftUI

// The tab supplies the mini player's real resting position, including the keyboard and safe area.
struct PlayerDock:PreferenceKey {
    static var defaultValue:[Int:Anchor<CGRect>] {[:]}
    static func reduce(value:inout [Int:Anchor<CGRect>],nextValue:()->[Int:Anchor<CGRect>]){
        value.merge(nextValue()){_,new in new}
    }
}
struct DockSpace:View {
    @EnvironmentObject var p:Player
    let tab:Int
    var body:some View {
        if p.current != nil {
            Color.clear.frame(height:64).anchorPreference(key:PlayerDock.self,value:.bounds){[tab:$0]}
        }
    }
}

enum PlayerPart {case star,play,next}

struct Transport:View {
    @EnvironmentObject var p:Player
    @Environment(\.accessibilityReduceMotion) var reduce
    let part:PlayerPart
    var large=false
    var heart=false
    let song:Song
    private var size:CGFloat {
        switch part {
        case .star:return large ? 23:17
        case .play:return large ? 42:21
        case .next:return large ? 30:21
        }
    }
    private var label:String {
        switch part {
        case .star:return p.likeTitle(song)
        case .play:return p.playing || p.loading ? "Пауза":"Слушать"
        case .next:return "Следующий трек"
        }
    }
    var body:some View {
        Button{
            switch part {
            case .star:p.tapLike(song)
            case .play:p.toggle()
            case .next:PlayerHaptics.shared.button();p.next()
            }
        }label:{
            ZStack{
                switch part {
                case .star:
                    Image(systemName:heart ? (p.liked(song) ? "heart.fill":"heart"):(p.liked(song) ? "star.fill":"star"))
                        .foregroundStyle(p.liked(song) ? Color.yellow:Color.primary)
                        .symbolEffect(.bounce,value:reduce ? false:p.liked(song))
                case .play:
                    if p.loading {ProgressView()}
                    else {Image(systemName:p.playing ? "pause.fill":"play.fill")}
                case .next:Image(systemName:"forward.fill")
                }
            }.font(.system(size:size)).frame(width:max(44,size+12),height:max(44,size+12))
                .background(.white.opacity(large && part == .star ? 0.15:0),in:Circle())
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(label)
        .disabled(part == .star && p.pendingLikes[song.id] != nil)
    }
}

struct PlayerSurface:View {
    @EnvironmentObject private var interaction:PlayerInteraction
    @EnvironmentObject private var p:Player
    @LocalState private var panel=PlayerPanel.cover
    @LocalState private var focused=false
    let motion:PlayerMotion
    let edges:EdgeInsets
    var body:some View {
        Now(panel:$panel,focused:$focused,motion:motion)
            .padding(edges)
            .background{PlayerBackdrop(url:p.current?.cover)}
            .overlay {
                Color.black.opacity(focused ? 0.30:0)
                    .animation(.easeOut(duration:0.16),value:focused)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            .onChange(of:interaction.expanded){
                if !interaction.expanded {focused=false}
            }
            .task(id:interaction.expanded){
                if !interaction.expanded {
                    try? await Task.sleep(for:.milliseconds(340))
                    if !Task.isCancelled && !interaction.expanded {panel = .cover}
                }
            }
    }
}

struct PlayerStage:View {
    @EnvironmentObject var p:Player
    @EnvironmentObject private var interaction:PlayerInteraction
    @Environment(\.librarySizing) var sizing
    @Environment(\.accessibilityReduceMotion) var reduce
    let dock:Anchor<CGRect>?
    let onHome:Bool
    @LocalState private var motion=PlayerMotion()
    var body:some View {
        if let song=p.current {
            GeometryReader{geo in
                let base=dock.map{geo[$0]} ?? CGRect(x:0,y:geo.size.height-116,width:geo.size.width,height:64)
                let edges=geo.safeAreaInsets
                Mini(song:song,motion:motion,onHome:onHome)
                    .frame(width:base.width,height:base.height)
                    .modifier(PlayerTouch(motion:motion))
                    .position(x:base.midX,y:base.midY)
                    .allowsHitTesting(!interaction.expanded)
                    .accessibilityHidden(interaction.expanded)
                PlayerPresenter(motion:motion,player:p,interaction:interaction,sizing:sizing,edges:edges)
                    .frame(width:geo.size.width+edges.leading+edges.trailing,height:geo.size.height+edges.top+edges.bottom)
                    .offset(x:-edges.leading,y:-edges.top)
                    .allowsHitTesting(interaction.expanded)
                    .accessibilityHidden(!interaction.expanded)
            }
            .onChange(of:interaction.expanded){motion.show(interaction.expanded,reduce:reduce)}
            .onDisappear{interaction.tracking=false;interaction.expanded=false}
        }
    }
}

enum PlayerPanel {case cover,lyrics,queue}

struct Mini:View {
    @EnvironmentObject private var interaction:PlayerInteraction
    @EnvironmentObject var p:Player
    let song:Song
    let motion:PlayerMotion
    let onHome:Bool
    var body:some View {
        HStack(spacing:1){
            Button{interaction.expanded=true}label:{
                HStack(spacing:9){
                    PlayerArtwork(motion:motion,url:song.cover,small:true).frame(width:42,height:42).allowsHitTesting(false)
                    VStack(alignment:.leading,spacing:2){
                        Text(song.title).font(.subheadline.bold())
                        Text(song.artist).font(.caption).foregroundStyle(.secondary)
                    }.lineLimit(1).contentTransition(.opacity)
                    Spacer(minLength:0)
                }.frame(height:46).contentShape(Rectangle())
            }.accessibilityHint("Раскрыть плеер")
            Transport(part:.star,heart:onHome,song:song)
            Transport(part:.play,song:song)
            if !onHome {Transport(part:.next,song:song)}
        }
        .buttonStyle(.plain).padding(.horizontal,7).frame(height:56)
        .overlay(alignment:onHome ? .top:.bottom){
            TimelineView(.animation(minimumInterval:0.25,paused: !p.playing || interaction.expanded || interaction.tracking)){_ in
                GeometryReader{g in
                    Capsule().fill(onHome ? Color.yellow:Color.pink.opacity(0.85)).frame(width:g.size.width*min(1,max(0,p.playhead()/max(0.01,p.duration))))
                }
            }.frame(height:2).padding(.horizontal,16).allowsHitTesting(false)
        }
        .background(onHome ? Color(white:0.18):Color(uiColor:.secondarySystemBackground),in:RoundedRectangle(cornerRadius:onHome ? 13:18,style:.continuous))
        .shadow(color:.black.opacity(0.12),radius:8,y:2)
        .padding(.horizontal,onHome ? 16:10)
        .accessibilityAction(named:"Следующий трек"){p.swipe(.next)}
        .accessibilityAction(named:"Предыдущий трек"){p.swipe(.previous)}
    }
}
