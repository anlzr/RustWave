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
struct Mini:View {
    @Environment(\.accessibilityReduceMotion) var reduce
    @EnvironmentObject var p:Player
    var body:some View {
        VStack(spacing:0){
        if let s=p.current {
            HStack(spacing:4){
                Button{p.expanded=true}label:{
                    HStack{Art(url:s.cover,size:43);VStack(alignment:.leading){Text(s.title).font(.subheadline.bold());Text(s.artist).font(.caption).foregroundStyle(.secondary)}.lineLimit(1).contentTransition(.opacity).animation(.easeInOut(duration:0.22),value:s.id);Spacer()}.contentShape(Rectangle())
                }
                Button{p.like(s)}label:{
                    Image(systemName:p.liked(s) ? "star.fill":"star")
                        .foregroundStyle(p.liked(s) ? Color.yellow:Color.secondary)
                        .frame(width:40,height:44).symbolEffect(.bounce,value:p.liked(s))
                }.accessibilityLabel(p.likeTitle(s))
                Play(size:21)
                Button{p.next()}label:{Image(systemName:"forward.fill").font(.title3).frame(width:44,height:44)}
            }.buttonStyle(.plain).padding(8).background(.regularMaterial,in:RoundedRectangle(cornerRadius:20)).shadow(color:.black.opacity(0.12),radius:9,y:2).padding(.horizontal,10).padding(.vertical,4)
            .transition(reduce ? .opacity:.move(edge:.bottom).combined(with:.opacity))
        }
        }.animation(reduce ? nil:.smooth(duration:0.33),value:p.current != nil)
    }
}
struct Now:View {
    @EnvironmentObject var p:Player
    @LocalState var showQueue=false
    @LocalState var equalizer=false
    var body:some View {
        if let s=p.current {
            GeometryReader{geo in
                let side=max(145,min(geo.size.width-60,geo.size.height*0.46))
                ZStack{
                    Color.indigo
                    CoverPhoto(url:s.cover).frame(width:geo.size.width,height:geo.size.height).clipped().blur(radius:55)
                    LinearGradient(colors:[.black.opacity(0.28),.black.opacity(0.82)],startPoint:.top,endPoint:.bottom)
                }.ignoresSafeArea()
                ScrollView(showsIndicators:false){
                    VStack(spacing:16){
                        HStack{
                            Button{p.expanded=false}label:{Image(systemName:"chevron.down")}
                            Spacer();Text(p.wave ? "МОЯ ВОЛНА":"СЕЙЧАС ИГРАЕТ").font(.caption.bold()).tracking(1);Spacer()
                            Menu{
                                Button("В плейлист",systemImage:"plus"){p.adding=s}
                                if s.file != nil {Button("Эквалайзер",systemImage:"slider.horizontal.3"){equalizer=true}}
                                else {
                                    Button("Волна по треку",systemImage:"waveform"){p.radio(s)}
                                    Button("Скрыть из волны",systemImage:"minus.circle"){p.lib.hidden.insert(s.id);p.next()}
                                }
                                if let link=s.link {ShareLink(item:link)}
                            }label:{Image(systemName:"ellipsis.circle.fill").symbolRenderingMode(.hierarchical).font(.title2)}
                        }
                        Spacer(minLength:4)
                        Group {
                        if showQueue {
                            ScrollView{
                                LazyVStack{ForEach(Array(p.queue.enumerated()),id:\.offset){i,item in
                                    Button{p.index=i;p.load()}label:{TrackLine(song:item).opacity(p.index==i ? 1:0.68)}
                                }}
                            }.frame(height:side)
                        }else{
                            Art(url:s.cover,size:side).id(s.id).transition(.opacity).shadow(color:.black.opacity(0.33),radius:18,y:12).scaleEffect(p.playing ? 1:0.87).animation(.spring(duration:0.35),value:p.playing)
                        }
                        }.animation(.easeInOut(duration:0.28),value:s.id)
                        Spacer(minLength:6)
                        HStack{
                            VStack(alignment:.leading,spacing:4){Text(s.title).font(.title2.bold());Text(s.artist).font(.title3).opacity(0.7)}.lineLimit(1).contentTransition(.opacity).animation(.smooth(duration:0.25),value:s.id)
                            Spacer()
                            DownloadButton(song:s)
                            Button{p.like(s)}label:{Image(systemName:p.liked(s) ? "star.fill":"star").font(.title3.bold()).foregroundStyle(p.liked(s) ? Color.yellow : Color.white).frame(width:44,height:44).background(.white.opacity(0.15),in:Circle()).symbolEffect(.bounce,value:p.liked(s))}.accessibilityLabel(p.likeTitle(s))
                        }
                        VStack(spacing:2){
                            if p.streamLabel=="Офлайн" {Label("Офлайн",systemImage:"checkmark.circle.fill").font(.caption.bold())}
                            else if s.file==nil {
                                Menu{QualityOptions()}label:{
                                    Label(p.streamLabel.isEmpty ? p.quality.rawValue:p.streamLabel,systemImage:"waveform")
                                        .font(.caption.bold()).padding(.horizontal,12).padding(.vertical,6).background(.white.opacity(0.16),in:Capsule())
                                }
                            }
                            Scrubber().id(s.id)
                        }
                        HStack{
                            Button{p.shuffle()}label:{Image(systemName:"shuffle").opacity(p.shuffled ? 1:0.45)}
                            Spacer();Button{p.previous()}label:{Image(systemName:"backward.fill").font(.title)}
                            Spacer();Play(size:44);Spacer()
                            Button{p.next()}label:{Image(systemName:"forward.fill").font(.title)};Spacer()
                            Button{p.mode=(p.mode+1)%3}label:{Image(systemName:p.mode==2 ? "repeat.1":"repeat").opacity(p.mode==0 ? 0.45:1)}
                        }.padding(.vertical,4)
                        HStack {
                            Menu{
                                ForEach([5,15,30,45,60],id:\.self){m in Button("\(m) мин"){p.end=Date().addingTimeInterval(Double(m*60))}}
                                if p.end != nil {Button("Выключить таймер"){p.end=nil}}
                            }label:{if let end=p.end {Text(end,style:.timer).font(.caption)}else{Image(systemName:"moon.zzz.fill").symbolRenderingMode(.hierarchical)}}
                            Spacer();Route().frame(width:44,height:44);Spacer()
                            Button{withAnimation(.smooth(duration:0.32)){showQueue.toggle()}}label:{Image(systemName:showQueue ? "list.bullet.circle.fill":"list.bullet")}
                        }.font(.title2).padding(.horizontal,24)
                    }.padding(.horizontal,28).padding(.vertical,24).frame(minHeight:geo.size.height)
                }
            }.foregroundStyle(.white).tint(.white).preferredColorScheme(.dark)
            .overlay(alignment:.top){DownloadNote()}
            .sheet(item:$p.adding){Add(song:$0)}.sheet(isPresented:$equalizer){NavigationStack{Equalizer()}}.modifier(Notice())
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
                                    Button{p.like(s)}label:{Image(systemName:p.liked(s) ? "star.fill":"star")}.accessibilityLabel(p.likeTitle(s))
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
    @EnvironmentObject var p:Player
    var body:some View {
        Picker("Качество",selection:Binding(get:{p.quality},set:{p.selectQuality($0)})){
            ForEach(Quality.allCases,id:\.self){q in
                Label(q.rawValue,systemImage:q == .automatic ? "antenna.radiowaves.left.and.right" : q == .best ? "waveform" : "leaf.fill").tag(q)
            }
        }
    }
}
