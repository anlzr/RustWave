import SwiftUI
import UIKit

struct ProfileBadge:View {
    @EnvironmentObject var p:Player
    var size:CGFloat=28
    var body:some View {
        ZStack{
            Circle().fill(LinearGradient(colors:[.orange,.pink,.purple,.indigo],startPoint:.topLeading,endPoint:.bottomTrailing))
            if p.lib.name.isEmpty {
                Image(systemName:"person.fill").font(.system(size:size*0.52,weight:.bold))
            } else {
                Text(String(p.lib.name.prefix(1)).uppercased()).font(.system(size:size*0.53,weight:.heavy))
            }
            CoverPhoto(url:p.lib.avatar,small:true).frame(width:size-3,height:size-3).clipShape(Circle())
        }.foregroundStyle(.white).frame(width:size,height:size).accessibilityHidden(true)
    }
}

struct WaveHeader:View {
    @Binding var tab:Int
    var body:some View {
        HStack {
            NavigationLink{Account()}label:{ProfileBadge().frame(width:44,height:44)}.accessibilityLabel("Профиль")
            Spacer()
            HStack(spacing:3) {
                Text("Rust").font(.system(size:20,weight:.bold))
                Image(systemName:"waveform").font(.system(size:20,weight:.black))
                Text("Wave").font(.system(size:21,weight:.black)).fontWidth(.expanded)
            }.tracking(-0.65).foregroundStyle(Color(red:1,green:0.83,blue:0.12))
                .accessibilityElement(children:.ignore).accessibilityLabel("RustWave")
            Spacer()
            Button{tab=2}label:{Image(systemName:"magnifyingglass").font(.system(size:21,weight:.semibold)).frame(width:44,height:44)}
                .accessibilityLabel("Поиск")
        }.buttonStyle(.plain).padding(.horizontal,10).frame(height:48)
    }
}

// One precomputed light field. Core Animation interpolates only the layer transform.
private struct WaveLight:UIViewRepresentable {
    let moves:Bool
    func makeUIView(context:Context)->UIView {
        let host=UIView()
        let field=UIImageView(image:UIImage(named:"WaveLight"))
        field.frame=host.bounds
        field.autoresizingMask=[.flexibleWidth,.flexibleHeight]
        field.contentMode = .scaleToFill
        host.addSubview(field)
        return host
    }
    func updateUIView(_ host:UIView,context:Context){
        guard let layer=host.subviews.first?.layer else{return}
        if !moves {
            if layer.speed != 0,layer.animation(forKey:"drift") != nil {
                let t=layer.convertTime(CACurrentMediaTime(),from:nil)
                layer.speed=0;layer.timeOffset=t
            }
            return
        }
        if layer.speed==0 {
            let time=layer.timeOffset
            layer.speed=1;layer.timeOffset=0;layer.beginTime=0
            layer.beginTime=layer.convertTime(CACurrentMediaTime(),from:nil)-time
        }
        guard layer.animation(forKey:"drift")==nil else{return}
        let drift=CAKeyframeAnimation(keyPath:"transform")
        let points:[(CGFloat,CGFloat,CGFloat)]=[(1,1,0),(1.13,0.93,0.17),(0.96,1.08,-0.06),(1.08,1.02,-0.19),(1,1,0)]
        drift.values=points.map{sx,sy,angle in
            NSValue(caTransform3D:CATransform3DRotate(CATransform3DMakeScale(sx,sy,1),angle,0,0,1))
        }
        drift.duration=16
        drift.timingFunctions=Array(repeating:CAMediaTimingFunction(name:.easeInEaseOut),count:4)
        drift.repeatCount = .infinity
        layer.add(drift,forKey:"drift")
    }
}

struct StationHero:View {
    @EnvironmentObject private var p:Player
    @EnvironmentObject private var interaction:PlayerInteraction
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.scenePhase) private var phase
    @LocalState private var onscreen=false
    let taste:WaveTaste
    let play:()->Void
    let tune:()->Void
    private var running:Bool {p.wave && p.stationTaste==taste && (p.playing || p.loading)}
    var body:some View {
        GeometryReader { geo in
            let w=geo.size.width,h=geo.size.height
            ZStack{
                WaveLight(moves:onscreen && phase == .active && !reduce && !interaction.expanded && !interaction.tracking)
                    .frame(width:min(w*1.21,h*1.32),height:h*1.04)
                    .position(x:w/2,y:h*0.53)
                    .opacity(0.87).allowsHitTesting(false).accessibilityHidden(true)
                Button(action:play){
                    HStack(spacing:10){
                        if p.finding {ProgressView().tint(.white).controlSize(.large)}
                        else {Image(systemName:running ? "pause.fill":"play.fill").font(.system(size:30,weight:.bold))}
                        Text("Моя волна").font(.system(size:35,weight:.black)).tracking(-1.3).lineLimit(1).minimumScaleFactor(0.73)
                    }.frame(width:w*0.9,height:min(h*0.48,60)).contentShape(Rectangle())
                }.disabled(p.finding).accessibilityLabel(p.finding ? "Подбираем треки":running ? "Приостановить мою волну":"Включить мою волну")
                    .position(x:w/2,y:h*0.47)
                Button(action:tune){
                    HStack(spacing:7){
                        Image(systemName:"line.3.horizontal.decrease")
                        Text("Настроить")
                        if taste != WaveTaste(){Circle().frame(width:6,height:6)}
                    }.font(.system(size:15,weight:.semibold))
                        .padding(.horizontal,18).frame(height:40)
                        .background(.white.opacity(0.17),in:Capsule()).frame(minHeight:44)
                }.position(x:w/2,y:h*0.47+53)
            }.buttonStyle(.plain).foregroundStyle(.white)
                .frame(width:w,height:h).clipped()
        }.onScrollVisibilityChange(threshold:0.03){onscreen=$0}
    }
}

struct WaveTuning:View {
    @Environment(\.dismiss) private var dismiss
    @LocalState var draft:WaveTaste
    let apply:(WaveTaste)->Void
    private func group<T>(_ title:String,_ options:[T],_ value:Binding<T?>)->some View where T:Hashable & RawRepresentable,T.RawValue==String {
        VStack(alignment:.leading,spacing:12) {
            Text(title).font(.title3.bold())
            ViewThatFits(in:.horizontal){
                HStack(spacing:7){choices(options,value)}.fixedSize()
                LazyVGrid(columns:[GridItem(.adaptive(minimum:143),spacing:8)],alignment:.leading,spacing:8){choices(options,value)}
            }
        }
    }
    private func choices<T>(_ options:[T],_ value:Binding<T?>)->some View where T:Hashable & RawRepresentable,T.RawValue==String {
        ForEach(options,id:\.self){option in
            let selected=value.wrappedValue==option
            Button{value.wrappedValue=selected ? nil:option}label:{
                Text(option.rawValue).font(.subheadline.weight(.semibold))
                    .foregroundStyle(selected ? Color.black:Color.white)
                    .padding(.horizontal,13).frame(minHeight:42)
                    .background(selected ? Color.yellow:Color.white.opacity(0.11),in:Capsule())
            }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected:[])
        }
    }
    var body:some View {
        VStack(spacing:12){
            HStack{
                Text("Настроить волну").font(.title2.bold())
                Spacer()
                Button{dismiss()}label:{Image(systemName:"xmark.circle.fill").symbolRenderingMode(.hierarchical).font(.title).frame(width:44,height:44)}
                    .accessibilityLabel("Закрыть")
            }
            ScrollView(showsIndicators:false){
                VStack(alignment:.leading,spacing:24){
                    group("Занятие",WaveTaste.Activity.allCases,$draft.activity)
                    group("Характер",WaveTaste.Character.allCases,$draft.character)
                    group("Настроение",WaveTaste.Mood.allCases,$draft.mood)
                    group("Язык",WaveTaste.Language.allCases,$draft.language)
                }.frame(maxWidth:.infinity,alignment:.leading)
            }
            HStack(spacing:12){
                Button("Сбросить"){draft=WaveTaste()}.disabled(draft==WaveTaste()).frame(maxWidth:.infinity)
                Button{apply(draft);dismiss()}label:{
                    Text("Готово").foregroundStyle(.black).frame(maxWidth:.infinity,minHeight:50).background(.yellow,in:Capsule())
                }
            }.font(.headline)
        }.padding(18).foregroundStyle(.white).presentationDetents([.fraction(0.82),.large])
            .presentationDragIndicator(.visible).presentationBackground(Color(white:0.09))
    }
}
