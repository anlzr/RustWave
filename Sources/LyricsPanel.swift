import SwiftUI

struct LyricsPanel:View {
    @EnvironmentObject var p:Player
    let song:Song
    @LocalState private var query=LyricQuery(artist:"",title:"")
    @LocalState private var result:Lyrics?
    @LocalState private var error=""
    @LocalState private var web=false
    @LocalState private var working=true
    @LocalState private var editing=false
    @LocalState private var draft=LyricQuery(artist:"",title:"")
    @LocalState private var generation=0
    @LocalState private var geniusOnly=false
    @LocalState private var offset=0.0
    private var key:String {"lyrics.search."+song.id}
    private var timeKey:String {"lyrics.offset."+song.id}
    private func search() async {
        if generation==0 {
            query=UserDefaults.standard.data(forKey:key).flatMap{try? JSONDecoder().decode(LyricQuery.self,from:$0)} ?? LyricQuery.suggested(song)
            offset=UserDefaults.standard.double(forKey:timeKey)
        }
        let revision=generation
        working=true;error="";web=false
        let request=query
        do {
            let found=try await LyricService.shared.lookup(id:song.id,query:request,seconds:p.duration>0 ? p.duration:song.seconds,refresh:revision>0,onlyGenius:geniusOnly)
            try Task.checkCancellation()
            guard generation==revision else{return}
            result=found
            if request != LyricQuery.suggested(song){UserDefaults.standard.set(try? JSONEncoder().encode(request),forKey:key)}
        }catch{
            guard !Task.isCancelled,generation==revision else{return}
            if (result==nil || geniusOnly) && (error as? LyricService.Failure) != .missing {web=true}
            else {self.error=error.localizedDescription}
        }
        working=false
    }
    private func reload(_ genius:Bool=false){geniusOnly=genius;generation+=1}
    private func adjust(_ value:Double){
        offset=min(30,max(-30,value))
        UserDefaults.standard.set(offset,forKey:timeKey)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:5){
            HStack(spacing:8){
                if web {
                    Button("Поиск Genius"){web=false;if result==nil {error="Проверьте название и исполнителя."}}
                }else if let result {
                    Link(destination:result.link){
                        Label(result.source,systemImage:result.synced ? "waveform":"text.alignleft")
                            .font(.caption.bold()).padding(.horizontal,10).padding(.vertical,6)
                            .background(.white.opacity(0.13),in:Capsule())
                    }
                }else{Text("ТЕКСТ ПЕСНИ").font(.caption.bold()).tracking(1)}
                if working {ProgressView().controlSize(.small)}
                Spacer()
                if !web && result?.synced==true {
                    Menu{
                        Button("На 0,5 с раньше"){adjust(offset+0.5)}
                        Button("На 0,5 с позже"){adjust(offset-0.5)}
                        Button("Сбросить"){adjust(0)}
                    }label:{
                        Label(offset==0 ? "Сдвиг":String(format:"%+.1f с",offset),systemImage:"clock.arrow.2.circlepath").font(.caption.bold())
                    }
                }
                Menu {
                    Button("Исправить поиск",systemImage:"magnifyingglass"){draft=query;editing=true}
                    Button("Искать на Genius",systemImage:"text.alignleft"){reload(true)}
                    Button("Обновить",systemImage:"arrow.clockwise"){reload()}
                    Button("Сайт Genius в плеере"){web=true}
                    Link("Открыть Genius в браузере",destination:query.geniusSearch)
                    Button("Сбросить поиск"){UserDefaults.standard.removeObject(forKey:key);query=LyricQuery.suggested(song);result=nil;adjust(0);reload()}
                }label:{Image(systemName:"slider.horizontal.3").frame(width:38,height:36)}.accessibilityLabel("Настройки текста")
            }.buttonStyle(.plain)
            if !error.isEmpty && result != nil {Text(error).font(.caption).foregroundStyle(.secondary)}
            if web {
                GeniusBrowser(url:query.geniusSearch).id(query.geniusSearch).clipShape(RoundedRectangle(cornerRadius:14))
            }else if let result {
                if result.synced {
                    TimedWords(lyrics:result,offset:offset).id(generation)
                }else{
                    ScrollView{
                        Text(result.plain).font(.title3.weight(.semibold)).lineSpacing(7)
                            .frame(maxWidth:.infinity,alignment:.leading).textSelection(.enabled).padding(.vertical,10)
                    }.id(generation)
                }
            }else{
                Spacer()
                VStack(spacing:14){
                    if working {
                        Image(systemName:"text.quote").font(.largeTitle)
                        PulseLabel(title:"Ищем текст…").font(.headline)
                    }else{
                        Text(error).font(.subheadline).multilineTextAlignment(.center)
                        Button("Исправить поиск"){draft=query;editing=true}.buttonStyle(.bordered)
                        Button("Поиск на Genius"){web=true}.font(.subheadline.bold())
                    }
                }.frame(maxWidth:.infinity)
                Spacer()
            }
        }.task(id:generation){await search()}
        .alert("Поиск текста",isPresented:$editing){
            TextField("Исполнитель",text:$draft.artist)
            TextField("Название трека",text:$draft.title)
            Button("Найти"){
                query=LyricQuery(artist:draft.artist.trimmingCharacters(in:.whitespacesAndNewlines),title:draft.title.trimmingCharacters(in:.whitespacesAndNewlines))
                result=nil;adjust(0);reload()
            }.disabled(draft.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            Button("Отмена",role:.cancel){}
        }message:{Text("Укажите исполнителя и название без имени загрузившего трек пользователя.")}
    }
}

private struct TimedWords:View {
    @EnvironmentObject var p:Player
    @Environment(\.accessibilityReduceMotion) private var reduce
    let lyrics:Lyrics
    let offset:Double
    @LocalState private var active:Int?=nil
    @LocalState private var follow=true
    var body:some View {
        GeometryReader { g in
            ScrollViewReader{reader in
                ScrollView(showsIndicators:false){
                    VStack(alignment:.leading,spacing:0) {
                        ForEach(lyrics.lines.indices,id:\.self){i in
                            let line=lyrics.lines[i]
                            Button {
                                p.seek(max(0,line.time-offset))
                                follow=true;active=i
                                move(reader,i)
                            }label:{
                                Text(line.text.isEmpty ? "•••" : line.text)
                                    .font(.system(.title2,design:.rounded,weight:.bold))
                                    .lineSpacing(4).multilineTextAlignment(.leading)
                                    .frame(maxWidth:.infinity,alignment:.leading)
                                    .padding(.vertical,10)
                                    .foregroundStyle(.white.opacity(i==active ? 1:follow ? 0.47:0.72))
                                    .scaleEffect(i==active ? 1:0.94,anchor:.leading)
                                    .animation(reduce ? nil:.smooth(duration:0.28),value:active)
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain).id(i)
                        }
                    }.padding(.top,g.size.height*0.23).padding(.bottom,g.size.height*0.60)
                }.mask(LinearGradient(colors:[.clear,.black,.black,.clear],startPoint:.top,endPoint:.bottom).overlay(
                    Rectangle().padding(.vertical,g.size.height*0.12).blur(radius:8)))
                .simultaneousGesture(DragGesture(minimumDistance:12).onChanged{_ in follow=false})
                .overlay(alignment:.bottomTrailing){
                    if !follow {
                        Button {
                            follow=true;move(reader,active ?? 0)
                        }label:{
                            Label("К текущей строке",systemImage:"waveform").font(.caption.bold()).padding(10).background(.ultraThinMaterial,in:Capsule())
                        }
                    }
                }
                .task(id:offset){
                    while !Task.isCancelled {
                        let next=lyrics.index(at:p.playhead()+offset)
                        if next != active {
                            active=next
                            if follow {move(reader,next ?? 0)}
                        }
                        do {try await Task.sleep(nanoseconds:p.playing ? 80_000_000:200_000_000)} catch {return}
                    }
                }
            }
        }
    }
    private func move(_ proxy:ScrollViewProxy,_ i:Int){
        withAnimation(reduce ? nil:.smooth(duration:0.36)){
            proxy.scrollTo(i,anchor:UnitPoint(x:0.5,y:0.30))
        }
    }
}
