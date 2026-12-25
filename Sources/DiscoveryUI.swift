import SwiftUI

struct HistoryCarousel:View {
    @Environment(\.librarySizing) var sizing
    @ScaledMetric(relativeTo:.subheadline) private var titleSize:CGFloat=14
    @EnvironmentObject var p:Player
    @Environment(\.accessibilityReduceMotion) var reduce
    var body:some View {
        ScrollView(.horizontal,showsIndicators:false){
            LazyHStack(alignment:.top,spacing:11){
                ForEach(p.lib.recent.prefix(12)){song in
                    Button{p.start([song])}label:{
                        VStack(alignment:.leading,spacing:3){
                            Art(url:song.cover,size:124*sizing.factor).padding(.bottom,2)
                            Text(song.title).font(.system(size:titleSize*sizing.factor,weight:.semibold))
                            Text(song.artist).font(.system(size:titleSize*sizing.factor*0.88)).foregroundStyle(.secondary)
                        }.lineLimit(1).frame(width:124*sizing.factor,alignment:.leading)
                    }.buttonStyle(.plain).contextMenu{Actions(s:song)}
                    .scrollTransition(.interactive,axis:.horizontal){[reduce] view,phase in
                        let amount:Double=reduce ? 0:phase.value
                        return view.scaleEffect(CGFloat(1-abs(amount)*0.065))
                            .rotation3DEffect(.degrees(-amount*13),axis:(x:0,y:1,z:0),perspective:0.45)
                    }
                }
            }.scrollTargetLayout()
        }.scrollTargetBehavior(.viewAligned)
    }
}
