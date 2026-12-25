import SwiftUI
import UniformTypeIdentifiers
struct LikesDestination:View {
    @EnvironmentObject private var p:Player
    var body:some View {
        if p.lib.profile.isEmpty {Account()} else {LikesLibrary()}
    }
}

struct ShelfLabel:View {
    @Environment(\.librarySizing) private var sizing
    let name:String
    let icon:String
    let color:Color
    var count:Int?
    init(_ name:String,_ icon:String,_ color:Color,count:Int?=nil) {
        self.name=name;self.icon=icon;self.color=color;self.count=count
    }
    var body:some View {
        HStack(spacing:12){
            Image(systemName:icon).font(.system(size:15*sizing.factor,weight:.semibold))
                .foregroundStyle(.white).frame(width:29*sizing.factor,height:29*sizing.factor)
                .background(color.gradient,in:RoundedRectangle(cornerRadius:8*sizing.factor))
                .accessibilityHidden(true)
            Text(name).foregroundStyle(Color.primary).lineLimit(2)
            Spacer(minLength:0)
            if let count {Text("\(count)").monospacedDigit().foregroundStyle(Color.secondary).font(.subheadline)}
        }.contentShape(Rectangle())
    }
}

struct Shelf:View {
    @Environment(\.librarySizing) var sizing
    @ScaledMetric(relativeTo:.body) private var menuSize:CGFloat=17
    @LocalState private var scaling=false
    @AppStorage(PlayerHaptics.key) private var haptics=true
    @EnvironmentObject var p:Player
    @LocalState var importing=false
    @LocalState var create=false
    @LocalState var title=""
    var body:some View {
        List {
            Section {
                NavigationLink{Account()}label:{
                    HStack(spacing:14) {
                        ProfileBadge(size:49*sizing.factor)
                        VStack(alignment:.leading,spacing:4){
                            Text(p.lib.name.isEmpty ? "Профиль":p.lib.name).fontWeight(.bold).lineLimit(1)
                            Text(p.lib.profile.isEmpty ? "Подключить SoundCloud":"SoundCloud")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical,4)
                }
            }
            Section {
                NavigationLink{LikesDestination()}label:{
                    ShelfLabel("Лайки","heart.fill",.pink,count:p.lib.profile.isEmpty ? nil:p.lib.cloudLikes.count)
                        .fontWeight(.semibold)
                }
                if !p.lib.profile.isEmpty {BatchButton(title:"Скачать все лайки")}
                BatchPanel()
            }
            Section {
                NavigationLink{CollectionView(title:"Избранное",items:p.lib.favorites)}label:{
                    ShelfLabel("Избранное","bookmark.fill",.orange,count:p.lib.favorites.count)
                }
                NavigationLink{CollectionView(title:"История",items:p.lib.recent)}label:{
                    ShelfLabel("История","clock.arrow.circlepath",.indigo,count:p.lib.recent.count)
                }
                NavigationLink{DownloadLibrary()}label:{
                    ShelfLabel("Загрузки","arrow.down.circle.fill",.green,count:p.downloads.count)
                }
                NavigationLink{CollectionView(title:"На iPhone",items:p.lib.files)}label:{
                    ShelfLabel("На iPhone","iphone",.blue,count:p.lib.files.count)
                }
                Button{importing=true}label:{ShelfLabel("Импорт из «Файлов»","folder.fill",.cyan)}
            }
            if !p.lib.profile.isEmpty {
                Section("SoundCloud"){
                    NavigationLink{Catalog(title:"Репосты",path:"stream/users/\(p.lib.profile)/reposts")}label:{
                        ShelfLabel("Репосты","arrow.2.squarepath",.orange)
                    }
                    NavigationLink{Catalog(title:"Мои треки",path:"users/\(p.lib.profile)/tracks")}label:{
                        ShelfLabel("Мои треки","waveform",.purple)
                    }
                    NavigationLink{Catalog(title:"Мои подборки",path:"users/\(p.lib.profile)/playlists",hits:true)}label:{
                        ShelfLabel("Мои подборки","square.stack.fill",.teal)
                    }
                }
            }
            Section("Плейлисты на устройстве"){
                Button{create=true}label:{ShelfLabel("Создать плейлист","plus",.pink)}
                ForEach(p.lib.lists.keys.sorted(),id:\.self){name in
                    HStack {
                        NavigationLink{CollectionView(title:name,items:[],playlist:true)}label:{
                            ShelfLabel(name,"music.note.list",.indigo)
                        }
                        BatchButton(tracks:p.lib.lists[name] ?? [],title:"Скачать плейлист",compact:true,collectionName:name)
                    }
                }.onDelete{offsets in let names=p.lib.lists.keys.sorted();for i in offsets {p.lib.lists.removeValue(forKey:names[i])}}
            }
            Section("Настройки") {
                Button{scaling=true}label:{
                    HStack{
                        ShelfLabel("Масштаб медиатеки","textformat.size",.blue)
                        Text("\(Int(sizing.percent)) %").foregroundStyle(Color.secondary).monospacedDigit()
                    }
                }
                Toggle(isOn:$haptics){ShelfLabel("Тактильный отклик","hand.tap.fill",.purple)}
                QualityOptions(inShelf:true)
                NavigationLink{Equalizer()}label:{ShelfLabel("Эквалайзер","slider.horizontal.3",.mint)}
                if !p.lib.hidden.isEmpty {
                    Button{p.lib.hidden=[]}label:{ShelfLabel("Вернуть скрытые треки в волну","eye.fill",.orange)}
                }
                NavigationLink{LogView()}label:{ShelfLabel("Лог ошибок","doc.text.magnifyingglass",.gray)}
                Link(destination:URL(string:"https://github.com/xqeiks1337/rustsound")!){
                    ShelfLabel("RustSound · GPL v3","chevron.left.forwardslash.chevron.right",.gray)
                }
            }
        }.navigationTitle("Медиатека").navigationBarTitleDisplayMode(.inline)
        .font(.system(size:menuSize*sizing.factor))
        .environment(\.defaultMinListRowHeight,max(44,44*sizing.factor))
        .fullScreenCover(isPresented:$scaling){LibraryScaleSettings(value:sizing.percent)}
        .fileImporter(isPresented:$importing,allowedContentTypes:[.audio],allowsMultipleSelection:true){result in
            do{p.importFiles(try result.get())}catch{p.message=error.localizedDescription}
        }.alert("Новый плейлист",isPresented:$create){TextField("Название",text:$title);Button("Создать"){p.lib.lists[title]=[];title=""}.disabled(title.isEmpty || p.lib.lists[title] != nil);Button("Отмена",role:.cancel){}}
    }
}
struct CollectionView:View {
    @EnvironmentObject var p:Player
    let title:String,items:[Song]
    var playlist=false
    var body:some View {
        let tracks=playlist ? p.lib.lists[title] ?? [] : title=="Избранное" ? p.lib.favorites : items
        List {
            if tracks.isEmpty {Text("Здесь пока нет музыки").foregroundStyle(.secondary)}
            else {PlayButtons(items:tracks)}
            if playlist {
                if !tracks.isEmpty {BatchButton(tracks:tracks,title:"Скачать плейлист")}
                BatchPanel()
                ForEach(Array(tracks.enumerated()),id:\.offset){i,s in Button{p.start(tracks,i)}label:{TrackLine(song:s)}.buttonStyle(.plain).contextMenu{Actions(s:s)}.compactTrackInsets()}
                .onDelete{p.lib.lists[title]?.remove(atOffsets:$0)}.onMove{p.lib.lists[title]?.move(fromOffsets:$0,toOffset:$1)}
            }else {Rows(items:tracks)}
        }.listStyle(.plain).navigationBarTitleDisplayMode(.inline).navigationTitle(title).toolbar{if playlist {EditButton()}}
    }
}
struct Add:View {
    @EnvironmentObject var p:Player
    let song:Song
    @LocalState var name=""
    var body:some View {
        NavigationStack{
            List{
                TextField("Новый плейлист",text:$name)
                Button("Создать и добавить"){p.lib.lists[name]=[song];p.adding=nil}.disabled(name.isEmpty || p.lib.lists[name] != nil)
                ForEach(p.lib.lists.keys.sorted(),id:\.self){key in
                    Button(key){p.lib.lists[key]?.append(song);p.adding=nil}.disabled(p.lib.lists[key]?.contains(where:{$0.id==song.id})==true)
                }
            }.navigationTitle("В плейлист").toolbar{Button("Готово"){p.adding=nil}}
        }.presentationDetents([.medium,.large])
    }
}
struct Account:View {
    @EnvironmentObject var p:Player
    @LocalState var value=""
    @LocalState var busy=false
    @LocalState var status=""
    @LocalState var browser=false
    var body:some View {
        Form {
            if !p.lib.profile.isEmpty {
                Section("Подключённый профиль"){
                    Label(p.lib.name,systemImage:"person.crop.circle.badge.checkmark")
                    Text("В волне учитываются лайки SoundCloud (\(p.lib.cloudLikes.count)).")
                    Button("Обновить"){login(nil)}
                    Button("Выйти",role:.destructive){
                        do{try Vault.clear();p.lib.profile="";p.lib.name="";p.lib.avatar=nil;p.resetLikes();status=""}catch{status=error.localizedDescription}
                    }.disabled(busy)
                }
            }
            Section {
                Button{browser=true}label:{Label(p.lib.profile.isEmpty ? "Войти в SoundCloud":"Войти заново",systemImage:"person.crop.circle.badge.plus")}
                Text("Откроется страница SoundCloud. Войдите на ней. Для входа через Google появится отдельное всплывающее окно. Когда появится Ваша лента, окна закроются сами, а профиль подключится.")
            } header:{Text("Вход в SoundCloud")} footer:{Text("Страница открывается внутри RustWave. Пароль не сохраняется в приложении. Для Google должно открыться отдельное окно подтверждения.")}
            Section {
                SecureField("OAuth-токен",text:$value).autocorrectionDisabled().textInputAutocapitalization(.never).privacySensitive()
                Button("Подключить"){login(value);value=""}.disabled(value.isEmpty || busy)
                if busy {ProgressView()}
                if !status.isEmpty {Text(status)}
            }header:{Text("Вход вручную")}footer:{Text("Запасной способ, если обычный вход не сработал. Вставьте свой OAuth-токен один раз. Он отправляется только SoundCloud и сохраняется в связке ключей этого iPhone. Когда срок действия закончится, понадобится новый токен.")}
            Text("Для поиска и прослушивания публичной музыки вход не нужен.").font(.footnote).foregroundStyle(.secondary)
        }.navigationTitle("Аккаунт")
        .fullScreenCover(isPresented:$browser){SoundCloudLogin(onToken:{token in browser=false;p.acceptWebToken(token)},onCancel:{browser=false})}
    }
    func login(_ token:String?){
        busy=true;status=""
        Task{defer{busy=false};do{let connected=try await p.connect(token);if connected {status="Профиль обновлён"}}catch{status=error.localizedDescription}}
    }
}
struct Equalizer:View {
    @EnvironmentObject var p:Player
    @LocalState var name=""
    var body:some View {
        Form {
            Section("Только для файлов на iPhone"){
                ForEach(0..<10,id:\.self){i in
                    HStack{
                        Text("\(Int(Player.hz[i]))").frame(width:48,alignment:.leading)
                        Slider(value:$p.lib.gains[i],in:-12...12,step:1)
                        Text("\(Int(p.lib.gains[i]))").frame(width:30)
                    }.font(.caption.monospacedDigit())
                }
                Button("Сбросить"){p.lib.gains=Array(repeating:0,count:10)}
            }
            Section("Пресеты"){
                TextField("Название",text:$name)
                Button("Сохранить"){p.lib.presets[name]=p.lib.gains;name=""}.disabled(name.isEmpty)
                ForEach(p.lib.presets.keys.sorted(),id:\.self){key in Button(key){if let g=p.lib.presets[key]{p.lib.gains=g}}}
            }
        }.navigationTitle("Эквалайзер").onChange(of:p.lib.gains){p.applyEQ()}
    }
}
struct LikesLibrary:View {
    @EnvironmentObject var p:Player
    @LocalState var busy=false
    func refresh() async {
        guard !busy else{return}
        busy=true
        defer{busy=false}
        do{try await p.syncLikes()}catch{if !Task.isCancelled {p.message=error.localizedDescription}}
    }
    var body:some View {
        List {
            if !p.lib.cloudLikes.isEmpty {
                BatchButton(title:"Скачать все лайки")
                BatchPanel()
                PlayButtons(items:p.lib.cloudLikes)
                Rows(items:p.lib.cloudLikes)
            } else if busy {ProgressView()}
            else {Text("Здесь появятся треки, которым вы поставили лайк в SoundCloud.").foregroundStyle(.secondary)}
        }.listStyle(.plain).navigationBarTitleDisplayMode(.inline).navigationTitle("Лайки").refreshable{await refresh()}
        .task{if p.lib.cloudLikes.isEmpty {await refresh()}}
    }
}
