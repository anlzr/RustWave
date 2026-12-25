import SwiftUI

struct QueuePanel:View {
    @Environment(\.librarySizing) var sizing
    @EnvironmentObject var p:Player
    @Environment(\.accessibilityReduceMotion) var reduce
    var body:some View {
        ScrollViewReader{proxy in
            ScrollView(showsIndicators:false){
                LazyVStack(spacing:2*sizing.inset){
                    ForEach(Array(p.queue.enumerated()),id:\.offset){i,item in
                        let selected=p.index==i
                        Button{
                            guard p.queue.indices.contains(i),p.queue[i].id==item.id else{return}
                            if selected {p.toggle()} else {p.index=i;p.load()}
                        }label:{
                            HStack {
                                TrackLine(song:item)
                                if selected {
                                    Image(systemName:p.playing ? "waveform":"play.fill")
                                        .symbolEffect(.variableColor.iterative,isActive:p.playing && !reduce)
                                }
                            }.padding(.horizontal,7).padding(.vertical,1).background(.white.opacity(selected ? 0.16:0),in:RoundedRectangle(cornerRadius:13))
                        }.buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected:[])
                        .contextMenu{Actions(s:item)}.id(i)
                    }
                }.padding(.vertical,4)
            }
            .onAppear{proxy.scrollTo(p.index,anchor:.center)}
            .onChange(of:p.index){
                withAnimation(reduce ? nil:.smooth(duration:0.3)){proxy.scrollTo(p.index,anchor:.center)}
            }
        }
    }
}

struct PulseLabel:View {
    let title:String
    @Environment(\.accessibilityReduceMotion) var reduce
    var body:some View {
        Text(title).phaseAnimator(reduce ? [true]:[true,false]){content,bright in
            content.opacity(bright ? 1:0.52)
        } animation:{_ in .easeInOut(duration:0.9)}
    }
}
