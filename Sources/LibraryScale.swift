import SwiftUI

private struct LibraryScaleKey:EnvironmentKey {
    static let defaultValue=LibrarySizing()
}
extension EnvironmentValues {
    var librarySizing:LibrarySizing {
        get {self[LibraryScaleKey.self]}
        set {self[LibraryScaleKey.self]=newValue}
    }
}

struct RowInsets:ViewModifier {
    @Environment(\.librarySizing) var sizing
    func body(content:Content)->some View {
        content.listRowInsets(EdgeInsets(top:sizing.inset,leading:14,bottom:sizing.inset,trailing:9))
    }
}

struct LibraryScaleSettings:View {
    @EnvironmentObject private var p:Player
    @Environment(\.dismiss) private var dismiss
    @AppStorage(LibrarySizing.key) private var saved=100.0
    @LocalState private var draft:Double
    @LocalState private var selected=0
    @LocalState private var groups:[Sample]=[]

    private struct Sample {
        let title:String
        let tracks:[Song]
    }
    init(value:Double){
        _draft=LocalState(initialValue:LibrarySizing(value).percent)
    }
    private func snapshot()->[Sample] {
        let lists=p.lib.lists.keys.sorted().map{Sample(title:$0,tracks:p.lib.lists[$0] ?? [])}
        let sources=[
            Sample(title:"Лайки",tracks:p.lib.cloudLikes),
            Sample(title:"Избранное",tracks:p.lib.favorites),
            Sample(title:"История",tracks:p.lib.recent),
            Sample(title:"Загрузки",tracks:p.downloads.map(\.song)),
            Sample(title:"На iPhone",tracks:p.lib.files)
        ]+lists
        var seen=Set<String>()
        let all=sources.flatMap(\.tracks).filter{seen.insert($0.id).inserted}
        if all.isEmpty {
            let names=["Северный ветер","Линия прилива","Первые лучи","Сквозь стекло","За горизонтом","Тишина","Вечерний город","По пути домой","Маяк","Утренний рейс","Переправа","На берегу"]
            let songs=names.enumerated().map{i,name in
                Song(id:"preview-\(i)",title:name,artist:["Берег","Июль","Орбита"][i%3])
            }
            return [Sample(title:"Пример списка",tracks:songs)]
        }
        return [Sample(title:"Все треки",tracks:all)]+sources.filter{!$0.tracks.isEmpty}
    }

    private var footer:some View {
        VStack(spacing:4){
            HStack {
                Text("Масштаб").font(.headline)
                Text("\(Int(draft)) %").monospacedDigit().foregroundStyle(.secondary)
                Spacer()
                Button("Сбросить"){draft=100}.disabled(draft==100)
            }
            HStack(spacing:13) {
                Text("А").font(.caption.bold()).accessibilityHidden(true)
                Slider(value:$draft,in:LibrarySizing.limits,step:1)
                    .accessibilityLabel("Масштаб медиатеки")
                    .accessibilityValue("\(Int(draft)) процентов")
                Text("А").font(.title2.bold()).accessibilityHidden(true)
            }
            Text("Размер обложек, текста и отступов в списках")
                .font(.footnote).foregroundStyle(.secondary).frame(maxWidth:.infinity,alignment:.leading)
        }.padding(.horizontal,20).padding(.vertical,13)
            .background(.regularMaterial).overlay(alignment:.top){Divider()}
    }

    var body:some View {
        NavigationStack {
            VStack(spacing:0){
                if groups.indices.contains(selected) {
                    let group=groups[selected]
                    HStack {
                        Menu {
                            Picker("Раздел",selection:$selected){
                                ForEach(groups.indices,id:\.self){i in Text(groups[i].title).tag(i)}
                            }
                        } label:{
                            HStack {
                                Text(group.title).font(.headline).lineLimit(1)
                                if groups.count>1 {Image(systemName:"chevron.down").font(.caption.bold())}
                            }
                        }.disabled(groups.count==1)
                        Spacer()
                        Text("Предпросмотр").font(.caption).foregroundStyle(.secondary)
                    }.padding(.horizontal,16).frame(minHeight:44)
                    List {
                        Rows(items:group.tracks,preview:true)
                    }.id(selected).listStyle(.plain)
                        .environment(\.librarySizing,LibrarySizing(draft))
                }else{Spacer()}
            }
            .navigationTitle("Медиатека").navigationBarTitleDisplayMode(.inline)
            .toolbar{
                ToolbarItem(placement:.cancellationAction){Button("Отмена"){dismiss()}}
                ToolbarItem(placement:.confirmationAction){Button("Готово"){saved=draft;dismiss()}}
            }
            .safeAreaInset(edge:.bottom,spacing:0){footer}
        }.onAppear{if groups.isEmpty {groups=snapshot()}}
    }
}
