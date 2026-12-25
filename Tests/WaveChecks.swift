import Foundation

@main struct WaveChecks {
    static func main() throws {
        func song(_ n:Int,_ title:String="Track",_ artist:String="Other")->Song {
            Song(id:String(n),title:title,artist:artist)
        }
        let a=song(1,"Снег","A"),b=song(2,"Snow","B"),c=song(3,"Река","B")
        var t=WaveTaste()
        precondition(t.query.isEmpty && t.accepts(a) && t.accepts(b))
        precondition(t.select([a,a,b,c],excluding:["2"],likes:[]) == [a,c])
        t.character = .new
        let excluded=t.exclude(hidden:["10"],heard:["1","3"],known:[b,c])
        precondition(excluded==["1","2","3","10"])
        precondition(t.select([a,b,c],excluding:excluded,likes:[]).isEmpty)
        t.character = .favorite
        precondition(t.select([a,b,c],excluding:[],likes:[c]) == [b,c,a])
        t.language = .russian
        precondition(t.accepts(a) && !t.accepts(b))
        t.language = .foreign
        precondition(!t.accepts(a) && t.accepts(b))
        t.character = .popular
        t.mood = .calm
        t.activity = .work
        precondition(t.query=="chill focus")
        let restored=try JSONDecoder().decode(WaveTaste.self,from:JSONEncoder().encode(t))
        precondition(t==restored)
        let batch=(0..<60).map{song($0)}
        let current=t.select(batch,excluding:[],likes:[])
        let next=t.select(batch,excluding:Set(current.map(\.id)),likes:[])
        precondition(current.count==24 && next.count==24 && Set(current).isDisjoint(with:next))
        for activity in WaveTaste.Activity.allCases {
            for mood in WaveTaste.Mood.allCases {
                t.activity=activity;t.mood=mood;t.language = .russian
                precondition(t.query.contains(activity.keyword) && t.query.contains(mood.keyword) && t.query.contains("русская"))
            }
        }
        print("PASS station filters, saved choices, artist priority, history, hidden tracks, pagination")
    }
}
