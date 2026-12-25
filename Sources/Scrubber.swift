import SwiftUI

private struct WaveKey:Equatable {
    let id:String
    let waveform:URL?
    let saved:Date?
}

struct TimeTip:View {
    let seconds:Double
    let x:CGFloat
    let width:CGFloat
    var body:some View {
        Text(TimelineMath.stamp(seconds)).font(.subheadline.monospacedDigit().bold())
            .foregroundStyle(.white).padding(.horizontal,12).padding(.vertical,7)
            .background(Color(red:0.78,green:0.06,blue:0.33),in:Capsule())
            .shadow(color:.black.opacity(0.25),radius:5,y:2)
            .position(x:max(50,min(width-50,x)),y:-18)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct WaveShape:Shape {
    static let ticks=(0..<TimelineMath.barCount).map { $0%8==0 ? 0.32:0.14 }
    let bars:[Double]
    func path(in rect:CGRect)->Path {
        var path=Path()
        guard !bars.isEmpty else{return path}
        let step=rect.width/CGFloat(bars.count)
        for (i,value) in bars.enumerated() {
            let h=max(3,value*rect.height)
            let bar=CGRect(x:step*(CGFloat(i)+0.15),y:rect.midY-h/2,width:step*0.70,height:h)
            path.addRoundedRect(in:bar,cornerSize:CGSize(width:1,height:1))
        }
        return path
    }
}

struct Scrubber:View {
    @EnvironmentObject private var interaction:PlayerInteraction
    @EnvironmentObject var p:Player
    @Environment(\.accessibilityReduceMotion) var reduce
    @GestureState private var preview:Double?
    @LocalState private var bars=[Double]()
    @LocalState private var marks=ScrubMarks()
    @Binding var focused:Bool
    let visible:Bool

    private func rail(_ width:CGFloat,_ position:Double) -> some View {
        let active=preview != nil
        let x=width*position/max(0.01,p.duration)
        return ZStack(alignment:.leading){
            WaveShape(bars:bars.isEmpty ? WaveShape.ticks:bars)
                .fill(LinearGradient(stops:[
                    .init(color:.white,location:0),
                    .init(color:.white,location:x/max(1,width)),
                    .init(color:.white.opacity(0.35),location:x/max(1,width)),
                    .init(color:.white.opacity(0.35),location:1)
                ],startPoint:.leading,endPoint:.trailing))
            if active {TimeTip(seconds:position,x:x,width:width)}
        }
        .frame(width:width,height:active ? 44:34,alignment:.leading)
        .frame(height:44).contentShape(Rectangle())
        .animation(reduce ? nil:.smooth(duration:0.18),value:active)
        .gesture(DragGesture(minimumDistance:0)
            .updating($preview){v,state,_ in state=TimelineMath.position(v.location.x,width:width,duration:p.duration)}
            .onChanged{v in
                guard width>0,p.duration>0,!p.loading else{return}
                if marks.crossed(fraction:v.location.x/width) {PlayerHaptics.shared.tick()}
            }
            .onEnded{v in
                if marks.tapped && abs(v.translation.width)<3 {PlayerHaptics.shared.button()}
                p.seek(TimelineMath.position(v.location.x,width:width,duration:p.duration))
                marks=ScrubMarks()
            })
    }

    var body:some View {
        let song=visible ? p.current:nil
        let offline=song.flatMap{p.stored($0)}
        let key=song.map{WaveKey(id:$0.id,waveform:$0.waveform,saved:offline?.date)}
        TimelineView(.animation(minimumInterval:reduce ? 0.1:1.0/30,paused: !visible || !p.playing || preview != nil || interaction.tracking)){_ in
            let position=min(p.duration,max(0,preview ?? p.playhead()))
            VStack(spacing:0){
                GeometryReader{g in rail(g.size.width,position)}.frame(height:44)
                HStack{
                    Text(TimelineMath.stamp(position));Spacer();Text("−"+TimelineMath.stamp(p.duration-position))
                }.font(.caption.monospacedDigit().weight(.medium)).opacity(preview != nil ? 1:0.74)
            }
            .accessibilityElement(children:.ignore).accessibilityLabel("Позиция трека")
            .accessibilityValue(TimelineMath.stamp(position)+" из "+TimelineMath.stamp(p.duration))
            .accessibilityAdjustableAction{direction in
                switch direction {
                case .increment:PlayerHaptics.shared.button();p.seek(position+10)
                case .decrement:PlayerHaptics.shared.button();p.seek(position-10)
                @unknown default:break
                }
            }
        }
        .onChange(of:preview != nil){
            focused=preview != nil
            if !focused {marks=ScrubMarks()}
        }
        .onDisappear{focused=false}
        .allowsHitTesting(!p.loading && p.duration>0)
        .task(id:key,priority:.utility){
            guard let song,bars.isEmpty else{return}
            let result=await Waveform.shared.load(song,offline:offline)
            if !Task.isCancelled,p.current?.id==song.id {bars=result}
        }
    }
}
