import SwiftUI

struct Scrubber:View {
    @EnvironmentObject var p:Player
    @Environment(\.accessibilityReduceMotion) var reduce
    @GestureState private var tracking=false
    @LocalState private var preview:Double?
    private func time(_ seconds:Double)->String {
        let n=Int(max(0,seconds))
        return String(format:"%d:%02d",n/60,n%60)
    }
    private func target(_ x:CGFloat,_ width:CGFloat)->Double {
        min(1,max(0,Double(x/max(width,1))))*p.duration
    }
    var body:some View {
        TimelineView(.animation(minimumInterval:reduce ? 0.1 : 1.0/60,paused: !p.playing || tracking)) { _ in
            let position=min(p.duration,max(0,preview ?? p.playhead()))
            let fraction=position/max(0.01,p.duration)
            VStack(spacing:0){
                GeometryReader{g in
                    let width=g.size.width
                    ZStack(alignment:.leading){
                        Capsule().fill(.white.opacity(0.25))
                        Capsule().fill(.white.opacity(tracking ? 1:0.85)).frame(width:width*fraction)
                    }
                    .frame(height:tracking ? 11:6)
                    .animation(reduce ? nil:.smooth(duration:0.22),value:tracking)
                    .frame(height:40).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance:0)
                        .updating($tracking){_,active,_ in active=true}
                        .onChanged{v in preview=target(v.location.x,width)}
                        .onEnded{v in
                            p.seek(target(v.location.x,width))
                            preview=nil
                        })
                }.frame(height:40)
                HStack{
                    Text(time(position));Spacer();Text("−"+time(p.duration-position))
                }.font(.caption.monospacedDigit().weight(.medium)).opacity(tracking ? 1:0.74)
            }
            .accessibilityElement(children:.ignore).accessibilityLabel("Позиция трека")
            .accessibilityValue(time(position)+" из "+time(p.duration))
            .accessibilityAdjustableAction{direction in
                switch direction {
                case .increment:p.seek(position+10)
                case .decrement:p.seek(position-10)
                @unknown default:break
                }
            }
        }.onChange(of:tracking){if !tracking {preview=nil}}
        .allowsHitTesting(!p.loading && p.duration>0)
    }
}
