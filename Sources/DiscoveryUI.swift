import SwiftUI

enum MixSource:String,CaseIterable {
    case suggested="Для вас", likes="Лайки", favorites="Избранное", local="Офлайн"
    var tint:Color {
        switch self {
        case .suggested:return .pink
        case .likes:return .orange
        case .favorites:return .indigo
        case .local:return .teal
        }
    }
    var empty:String {
        switch self {
        case .suggested:return "Обновите подборку, потянув вниз."
        case .likes:return "Здесь появятся ваши лайки SoundCloud."
        case .favorites:return "Добавляйте треки в избранное через меню трека."
        case .local:return "Здесь появятся загрузки и музыка из «Файлов»."
        }
    }
}

struct MixPicker:View {
    @Binding var source:MixSource
    @Environment(\.accessibilityReduceMotion) var reduce
    @Namespace private var space
    var body:some View {
        ScrollViewReader{proxy in
            ScrollView(.horizontal,showsIndicators:false){
                HStack(spacing:6){
                    ForEach(MixSource.allCases,id:\.self){item in
                        let selected=item==source
                        Button{
                            withAnimation(reduce ? nil:.smooth(duration:0.3)){
                                source=item
                                proxy.scrollTo(item,anchor:.center)
                            }
                        }label:{
                            Text(item.rawValue).font(.subheadline.weight(.semibold))
                                .foregroundStyle(selected ? Color(uiColor:.systemBackground):.primary)
                                .padding(.horizontal,14).padding(.vertical,8)
                                .background{
                                    if selected {
                                        Capsule().fill(.primary).matchedGeometryEffect(id:"filter",in:space)
                                    }else{Capsule().fill(.secondary.opacity(0.10))}
                                }.frame(minHeight:44).contentShape(Rectangle())
                        }.buttonStyle(.plain).id(item).accessibilityAddTraits(selected ? .isSelected:[])
                    }
                }
            }
        }
    }
}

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
