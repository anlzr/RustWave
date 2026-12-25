import Foundation

enum TimelineMath {
    static func position(_ x:Double, width:Double, duration:Double) -> Double {
        guard width > 0, duration > 0, duration.isFinite, x.isFinite else {return 0}
        return min(1,max(0,x/width))*duration
    }
    static func stamp(_ seconds:Double) -> String {
        let n=seconds.isFinite ? Int(min(359999999,max(0,seconds))) : 0
        return n>=3600 ? String(format:"%d:%02d:%02d",n/3600,n/60%60,n%60) : String(format:"%d:%02d",n/60,n%60)
    }
    static let barCount=96
    static func bars(_ samples:[Int], count:Int=barCount) -> [Double] {
        guard count>0,!samples.isEmpty else{return []}
        let n=min(count,samples.count)
        let levels=(0..<n).map { i -> Double in
            let range=(i*samples.count/n)..<((i+1)*samples.count/n)
            let sum=samples[range].reduce(0.0){$0+Double(max(0,$1))}
            return sum/Double(range.count)
        }
        return heights(levels)
    }

    // Expand the range of loud masters without turning small variations into full-scale peaks.
    static func heights(_ levels:[Double])->[Double] {
        let sorted=levels.filter{$0.isFinite && $0>0}.sorted()
        guard let high=sorted.last else{return []}
        let top=sorted.count>=50 ? sorted[sorted.count*98/100]:high
        let floor=min(0.85*top,sorted[sorted.count/10]*0.92)
        return levels.map { level in
            guard level.isFinite,level>0 else{return 0}
            return min(1,0.2*level/top+0.8*max(0,level-floor)/(top-floor))
        }
    }

    static func metadataURL(_ url:URL?) -> URL? {
        guard let url,url.scheme=="https",url.host=="wave.sndcdn.com",url.user==nil,
              url.password==nil,url.port==nil else{return nil}
        if url.pathExtension=="png" {return url.deletingPathExtension().appendingPathExtension("json")}
        return url.pathExtension=="json" ? url:nil
    }
}



// PCM is interleaved. Sum channel energy so opposite stereo phases never cancel.
struct WaveLevels {
    private var energy=[Double](repeating:0,count:TimelineMath.barCount)
    private var sizes=[Int](repeating:0,count:TimelineMath.barCount)

    mutating func add(_ pcm:UnsafeBufferPointer<Float>,channels:Int,start:Double,end:Double) {
        guard channels>0,start.isFinite,end.isFinite,end>start,start<1,end>0 else{return}
        let frames=pcm.count/channels
        let scale=Double(energy.count)
        let first=Int(max(0,start)*scale)
        let last=min(energy.count,Int(ceil(min(1,end)*scale)))
        var lower=0
        if start<0 {lower=Int((-start/(end-start)*Double(frames)).rounded())}
        for i in first..<last {
            let upper=Int((min(1,(Double(i+1)/scale-start)/(end-start))*Double(frames)).rounded())
            guard upper>lower else{continue}
            var sum=0.0
            for j in (lower*channels)..<(upper*channels) {
                let v=Double(pcm[j])
                sum+=v*v
            }
            energy[i]+=sum
            sizes[i]+=(upper-lower)*channels
            lower=upper
        }
    }

    var bars:[Double] {
        TimelineMath.heights(energy.indices.map{sqrt(energy[$0]/Double(max(1,sizes[$0])))})
    }
}

enum PlayerSwipe:Equatable {
    case previous,next,none
    static func horizontal(_ x:Double)->Self {
        guard abs(x)>=46 else{return .none}
        return x<0 ? .next:.previous
    }
}

enum PlayerPan {
    enum Axis {case horizontal,vertical}
    static func axis(x:Double,y:Double)->Axis? {
        if abs(x)>abs(y)*1.15 {return .horizontal}
        if abs(y)>abs(x)*1.15 {return .vertical}
        return nil
    }
    static func offset(origin:Double,translation:Double,height:Double)->Double {
        min(max(0,height),max(0,origin+translation))
    }
    static func destination(open:Bool,origin:Double,height:Double,translation:Double,predicted:Double)->Bool {
        guard height>0,abs(translation)>=12 else{return open}
        let current=offset(origin:origin,translation:translation,height:height)
        let ahead=offset(origin:origin,translation:predicted,height:height)
        return (current*0.35+ahead*0.65)<height*(open ? 0.37:0.63)
    }
    static func artworkRect(mini:CGRect,full:CGRect,offset:Double,height:Double)->CGRect {
        let t=height>0 ? max(0,min(1,1-offset/height)):0
        let side=mini.width+(full.width-mini.width)*t
        let x=mini.midX+(full.midX-mini.midX)*t
        let y=mini.midY+(full.midY-mini.midY)*t
        return CGRect(x:x-side/2,y:y-side/2,width:side,height:side)
    }
    static func cornerRadius(lift:Double)->Double {
        min(34,max(0,lift*1.8))
    }
}

struct LibrarySizing:Equatable {
    static let limits=85.0...135.0
    static let key="libraryScalePercent"
    let percent:Double
    init(_ raw:Double=100){
        percent=raw.isFinite ? min(Self.limits.upperBound,max(Self.limits.lowerBound,raw)):100
    }
    var factor:Double {percent/100}
    var art:Double {(44*factor).rounded()}
    var inset:Double {max(1,(3+12*(factor-1)).rounded())}
    var minRow:Double {max(44,art)+2*inset}
}

struct FeedbackGate {
    private var last = -Double.infinity
    mutating func allow(at time:Double,scrubbing:Bool=false)->Bool {
        let interval=scrubbing ? 1.0/12.0:0.125
        guard time.isFinite,time-last+1e-9>=interval else{return false}
        last=time
        return true
    }
}

struct ScrubMarks {
    static let steps=64
    private var bin:Int?
    private var count=0
    var tapped:Bool {count==0}

    // One light click per crossed interval, never replay skipped marks after a flick.
    mutating func crossed(fraction:Double)->Bool {
        guard fraction.isFinite,count<Self.steps else{return false}
        let value=max(0,min(1,fraction))*Double(Self.steps)
        let now=Int(value)
        guard let old=bin else{bin=now;return false}
        guard now != old else{return false}
        if now>old && value<Double(old+1)+0.08 && now<Self.steps {return false}
        if now<old && value>Double(old)-0.08 {return false}
        bin=now
        count+=1
        return true
    }
}
