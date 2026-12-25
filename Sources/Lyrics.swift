import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct Verse:Codable,Equatable {
    var time:Double
    var text:String
}
struct Lyrics:Codable {
    let lines:[Verse]
    let plain:String
    let source:String
    let link:URL
    var synced:Bool {!lines.isEmpty}
    func index(at seconds:Double)->Int? {
        var a=0,b=lines.count
        while a<b {
            let mid=(a+b)/2
            if lines[mid].time<=seconds {a=mid+1} else {b=mid}
        }
        return a>0 ? a-1:nil
    }
    static func parse(_ lrc:String)->[Verse] {
        let pattern=try! NSRegularExpression(pattern:#"\[(\d{1,3}):([0-5]\d(?:[.,]\d{1,3})?)\]"#)
        var offset=0.0,entries=[Verse]()
        for line in lrc.components(separatedBy:.newlines) {
            let row=line.trimmingCharacters(in:.whitespaces)
            if row.lowercased().hasPrefix("[offset:"),row.hasSuffix("]") {
                if let ms=Int(row.dropFirst(8).dropLast()){offset=Double(ms)/1000}
                continue
            }
            let string=row as NSString
            let tags=pattern.matches(in:row,range:NSRange(location:0,length:string.length))
            guard let last=tags.last else {continue}
            let words=string.substring(from:NSMaxRange(last.range))
                .replacingOccurrences(of:#"<\d+:\d\d(?:[.,]\d+)?>"#,with:"",options:.regularExpression)
                .trimmingCharacters(in:.whitespaces)
            for tag in tags {
                if let m=Double(string.substring(with:tag.range(at:1))),
                   let s=Double(string.substring(with:tag.range(at:2)).replacingOccurrences(of:",",with:".")){
                    entries.append(Verse(time:m*60+s,text:words))
                }
            }
        }
        var result=[Verse]()
        for var entry in entries.sorted(by:{$0.time<$1.time}) {
            entry.time=max(0,entry.time-offset)
            if result.last?.time==entry.time {
                let i=result.count-1
                if result[i].text.isEmpty {result[i]=entry}
                else if !entry.text.isEmpty && entry.text != result[i].text {result[i].text+="\n"+entry.text}
            }else{result.append(entry)}
        }
        return result.filter{!$0.text.isEmpty}.count>=2 ? result:[]
    }
}

struct LyricQuery:Codable,Equatable {
    var artist:String,title:String
    static func clean(_ text:String)->String {
        text.replacingOccurrences(of:#"(?i)\s*[\[(]\s*(?:prod\.?|produced by|feat\.?|ft\.?|official|lyrics|lyric video|audio|music video|прод\.?)(?:\s+[^\])]*?)?[\])]"#,with:"",options:.regularExpression)
            .replacingOccurrences(of:#"(?i)\s+(?:prod\.?|produced by)\s+.*$"#,with:"",options:.regularExpression)
            .trimmingCharacters(in:.whitespacesAndNewlines)
    }
    static func suggested(_ song:Song)->Self {
        let name=clean(song.title)
        for dash in [" — "," – "," - "] {
            if let split=name.range(of:dash) {
                let a=String(name[..<split.lowerBound]),t=String(name[split.upperBound...])
                if !a.isEmpty && !t.isEmpty && !["remix","slowed","sped up","live","acoustic","instrumental","radio edit"].contains(where:{t.lowercased().contains($0)}) {
                    return Self(artist:a,title:t)
                }
            }
        }
        return Self(artist:song.file==nil ? song.artist:"",title:name)
    }
    static func norm(_ text:String)->String {
        text.lowercased().replacingOccurrences(of:"ё",with:"е").filter{$0.isLetter || $0.isNumber}
    }
    func matches(_ candidate:String,_ performer:String)->Bool {
        func equal(_ a:String,_ b:String)->Bool {
            let x=Self.norm(Self.clean(a)),y=Self.norm(Self.clean(b))
            if x.isEmpty || y.isEmpty {return false}
            if x==y {return true}
            // Genius frequently adds a second transliterated title or artist in parentheses.
            let main=Self.norm(b.components(separatedBy:" (")[0])
            let variants=["remix","live","spedup","slowed","acoustic","instrumental","cover","nightcore","karaoke","demo","edit","инструментал"]
            return main==x && !variants.contains{y.contains($0) && !x.contains($0)}
        }
        let performers=performer.components(separatedBy:", ")+performer.components(separatedBy:" & ")+[performer]
        return equal(title,candidate) && (artist.isEmpty || performers.contains{equal(artist,$0)})
    }
    func url(_ path:String,_ query:[String:String])->URL {
        var u=URLComponents(string:path)!
        u.queryItems=query.map{URLQueryItem(name:$0.key,value:$0.value)}
        u.percentEncodedQuery=u.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B")
        return u.url!
    }
    var geniusSearch:URL {url("https://genius.com/search",["q":artist+" "+title])}
}

enum GeniusText {
    static func decode(_ html:String)->String {
        let named=["amp":"&","lt":"<","gt":">","quot":"\"","apos":"'","nbsp":" ","hellip":"…","rsquo":"’","lsquo":"‘","mdash":"—","ndash":"–","laquo":"«","raquo":"»","rdquo":"”","ldquo":"“"]
        let rx=try! NSRegularExpression(pattern:#"&(#x[0-9a-fA-F]+|#\d+|[a-z]+);"#)
        let input=html as NSString
        var out="",cursor=0
        for m in rx.matches(in:html,range:NSRange(location:0,length:input.length)) {
            out+=input.substring(with:NSRange(location:cursor,length:m.range.location-cursor))
            let key=input.substring(with:m.range(at:1))
            if key.hasPrefix("#"),let n=UInt32(key.dropFirst(key.hasPrefix("#x") ? 2:1),radix:key.hasPrefix("#x") ? 16:10),let scalar=UnicodeScalar(n) {out.append(Character(scalar))}
            else {out+=named[key] ?? input.substring(with:m.range)}
            cursor=NSMaxRange(m.range)
        }
        return out+input.substring(from:cursor)
    }
    static func parse(_ html:String)->String {
        let rx=try! NSRegularExpression(pattern:#"(?is)<!--.*?-->|<(?:script|style)\b[^>]*>.*?</(?:script|style)>|<[^>]+>"#)
        let string=html as NSString
        var cursor=0,depth=0,skip=0,block="",blocks=[String]()
        for m in rx.matches(in:html,range:NSRange(location:0,length:string.length)) {
            let tag=string.substring(with:m.range).lowercased()
            if depth>0 && skip==0 && cursor<m.range.location {
                block+=string.substring(with:NSRange(location:cursor,length:m.range.location-cursor))
            }
            cursor=NSMaxRange(m.range)
            if tag.hasPrefix("<div ") || tag=="<div>" {
                if depth==0 {
                    if tag.contains("data-lyrics-container=\"true\"") || tag.contains("data-lyrics-container='true'"){depth=1;block=""}
                }else {
                    depth+=1
                    if skip==0 && (tag.contains("lyricsheader") || tag.contains("lyricsfooter") || tag.contains("adslot") || tag.contains("lyrics__header") || tag.contains("referentpreview")){skip=depth}
                }
            }else if depth>0 && tag.hasPrefix("</div") {
                if skip==depth {skip=0}
                depth-=1
                if depth==0 {
                    let value=decode(block).trimmingCharacters(in:.whitespacesAndNewlines)
                    if !value.isEmpty {blocks.append(value)}
                }
            }else if depth>0 && skip==0 && tag.hasPrefix("<br"){block+="\n"}
        }
        return blocks.joined(separator:"\n").replacingOccurrences(of:#"\n{3,}"#,with:"\n\n",options:.regularExpression)
    }
}

