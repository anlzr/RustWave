import Foundation
@main struct InteractionChecks {
    static func sheetTests(){
        for height:Double in [568,667,812,852,932] {
            let mini=CGRect(x:17,y:height-145,width:42,height:42)
            let full=CGRect(x:24,y:70,width:318,height:318)
            precondition(PlayerPan.artworkRect(mini:mini,full:full,offset:height,height:height)==mini)
            precondition(PlayerPan.artworkRect(mini:mini,full:full,offset:0,height:height)==full)
            for step in [0.125,0.5,2,12,75,137] {
                for d in stride(from:0.0,through:height,by:step) {
                    let down=PlayerPan.offset(origin:0,translation:d,height:height)
                    let up=PlayerPan.offset(origin:height,translation:-d,height:height)
                    let rect=PlayerPan.artworkRect(mini:mini,full:full,offset:down,height:height)
                    precondition(abs(rect.width-(318-276*d/height))<0.00001)
                    precondition(rect.width==rect.height && rect.minX>=16.999 && rect.maxY<=height)
                    precondition(abs(down-d)<0.00001 && abs(down+up-height)<0.00001)
                }
            }
            precondition(PlayerPan.offset(origin:0,translation:-100,height:height)==0)
            precondition(PlayerPan.offset(origin:height,translation:100,height:height)==height)
            let mid=height*0.52
            precondition(PlayerPan.offset(origin:mid,translation:0,height:height)==mid)
            precondition(PlayerPan.offset(origin:mid,translation:-20,height:height)==mid-20)
            precondition(PlayerPan.destination(open:false,origin:height,height:height,translation:-90,predicted:-height))
            precondition(!PlayerPan.destination(open:true,origin:0,height:height,translation:90,predicted:height))
            precondition(!PlayerPan.destination(open:false,origin:height,height:height,translation:-30,predicted:-30))
            precondition(PlayerPan.destination(open:true,origin:0,height:height,translation:40,predicted:0))
            precondition(!PlayerPan.destination(open:false,origin:height,height:height,translation:-8,predicted:-height))
        }
        print("PASS sheet translation, fractional steps, fast jumps, interruption and reversals")
    }

    static func feedbackTests(){
        var gate=FeedbackGate()
        let hits=(0..<1000).filter{gate.allow(at:Double($0)/1000)}
        precondition(hits.count==8 && hits.first==0 && hits.last==875)
        precondition(!gate.allow(at:0.999) && gate.allow(at:1))
        var scrubbing=FeedbackGate()
        let scrubHits=(0..<1000).filter{scrubbing.allow(at:Double($0)/1000,scrubbing:true)}
        precondition(scrubHits.count==12 && scrubHits.first==0)
        var marks=ScrubMarks()
        precondition(!marks.crossed(fraction:0.2) && marks.tapped)
        precondition(marks.crossed(fraction:0.662) && !marks.tapped)
        for _ in 0..<100 {
            precondition(!marks.crossed(fraction:0.656))
            precondition(!marks.crossed(fraction:0.657))
        }
        var sweep=ScrubMarks()
        let ticks=(0...1200).filter{sweep.crossed(fraction:Double($0)/1200)}
        precondition(ticks.count==64 && ticks.last==1200)
        precondition(!sweep.crossed(fraction:0.01))
        var back=ScrubMarks()
        let reverse=(0...1200).reversed().filter{back.crossed(fraction:Double($0)/1200)}
        precondition(reverse.count==64)
        for hz in [60,120] {
            var timeline=ScrubMarks(),gate=FeedbackGate()
            var count=0
            for i in 0...hz*8 {
                if timeline.crossed(fraction:Double(i)/Double(hz*8)),
                   gate.allow(at:Double(i)/Double(hz),scrubbing:true){count+=1}
            }
            precondition(count==64)
        }
        print("PASS 64 marks in both directions, 12 ticks/s, 8 button taps/s, jitter suppression")
    }

    static func main() throws {
        sheetTests()
        feedbackTests()
        precondition(PlayerPan.cornerRadius(lift:0)==0)
        precondition(PlayerPan.cornerRadius(lift:1)>0)
        precondition(PlayerPan.cornerRadius(lift:20)==34)
        for i in 1...900 {
            let r=PlayerPan.cornerRadius(lift:Double(i))
            precondition(r >= PlayerPan.cornerRadius(lift:Double(i-1)) && r<=34)
        }
        precondition(PlayerSwipe.horizontal(-45) == .none)
        precondition(PlayerSwipe.horizontal(-46) == .next)
        precondition(PlayerSwipe.horizontal(60) == .previous)
        precondition(PlayerPan.axis(x:54,y:53)==nil)
        precondition(PlayerPan.axis(x:3,y:-14) == .vertical)
        precondition(PlayerPan.axis(x:-50,y:10) == .horizontal)
        precondition(LibrarySizing().art==44 && LibrarySizing().minRow==50)
        precondition(LibrarySizing(-50).percent==85 && LibrarySizing(300).percent==135)
        precondition(LibrarySizing(.nan).percent==100)
        for i in 85...135 {
            let a=LibrarySizing(Double(i)),b=LibrarySizing(Double(i+1))
            precondition(a.minRow>=44 && a.minRow<=b.minRow && a.art<=b.art)
        }
        precondition(TimelineMath.position(-3,width:320,duration:190)==0)
        precondition(TimelineMath.position(180,width:320,duration:160)==90)
        precondition(TimelineMath.position(341,width:320,duration:160)==160)
        precondition(TimelineMath.position(34,width:0,duration:160)==0)
        precondition(TimelineMath.position(34,width:5,duration:.infinity)==0)
        precondition(TimelineMath.stamp(61.5)=="1:01")
        precondition(TimelineMath.stamp(3604.1)=="1:00:04")
        precondition(TimelineMath.bars([0,0]).isEmpty)
        let mixed=TimelineMath.bars([10,1,10,10],count:2)
        precondition(mixed.count==2 && mixed[0]<mixed[1] && mixed[1]==1)
        precondition(TimelineMath.bars([1,2],count:0).isEmpty)
        precondition(TimelineMath.bars([Int](repeating:1,count:500)).count==96)
        precondition(TimelineMath.heights([.nan,0,-1]).isEmpty)
        // Compare one block with irregular packet boundaries, including opposite channel phases.
        let mono=[Float](repeating:0,count:32)+[Float](repeating:0.2,count:32)+[Float](repeating:0.8,count:32)
        var whole=WaveLevels(),packets=WaveLevels()
        mono.withUnsafeBufferPointer{whole.add($0,channels:1,start:0,end:1)}
        for start in stride(from:0,to:96,by:13) {
            let end=min(96,start+13)
            let stereo=mono[start..<end].flatMap{[$0,-$0]}
            stereo.withUnsafeBufferPointer {
                packets.add($0,channels:2,start:Double(start)/96,end:Double(end)/96)
            }
        }
        let heights=whole.bars
        precondition(heights==packets.bars && heights.count==96)
        precondition(heights[31]==0 && heights[32]>0 && heights[63]<heights[64] && heights[95]==1)
        precondition(WaveLevels().bars.isEmpty)
        precondition(TimelineMath.metadataURL(URL(string:"https://wave.sndcdn.com/test.png"))?.path=="/test.json")
        print("PASS 96 waveform bars, quiet/loud sections, stereo, irregular packets, metadata")
        precondition(TimelineMath.bars([2,-1])==[1,0])
        precondition(TimelineMath.metadataURL(URL(string:"https://wave.sndcdn.com/test.json")) != nil)
        precondition(TimelineMath.metadataURL(URL(string:"https://wave.sndcdn.com.other.test/1.json")) == nil)
        precondition(TimelineMath.metadataURL(URL(string:"http://wave.sndcdn.com/test.json")) == nil)
        let old=Data(#"{"id":"34","title":"Test","artist":"Example","seconds":160}"#.utf8)
        let song=try JSONDecoder().decode(Song.self,from:old)
        precondition(song.waveform==nil && song.seconds==160)
        print("PASS rounded edges, pan, reversal, flick, horizontal skip, 51 sizes, timeline, legacy songs")
    }
}
