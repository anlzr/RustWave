import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Only complete, clear, single-rendition fMP4 VOD playlists. Other HLS goes to AVFoundation.
struct SegmentPlan {
    let parts:[URL]
    let duration:Double
    static func allowed(_ url:URL)->Bool {
        guard url.scheme=="https",url.user==nil,url.password==nil,let host=url.host?.lowercased() else{return false}
        return [".soundcloud.cloud",".sndcdn.com",".soundcloud.com"].contains{host.hasSuffix($0)}
    }
    static func parse(_ data:Data,base:URL)throws->SegmentPlan {
        let lines=String(decoding:data,as:UTF8.self).split(whereSeparator:\.isNewline).map{String($0).trimmingCharacters(in:.whitespaces)}
        let unsupported=Problem("Плейлист требует системной загрузки HLS.")
        guard lines.first=="#EXTM3U",lines.last=="#EXT-X-ENDLIST" else{throw unsupported}
        var parts=[URL](),duration=0.0,waiting=false
        func address(_ raw:String)throws->URL {
            guard let url=URL(string:raw,relativeTo:base)?.absoluteURL,allowed(url) else{throw unsupported}
            return url
        }
        for line in lines {
            if ["#EXT-X-KEY","#EXT-X-SESSION-KEY","#EXT-X-BYTERANGE","#EXT-X-DISCONTINUITY","#EXT-X-GAP","#EXT-X-STREAM-INF"].contains(where:{line.hasPrefix($0)}) {throw unsupported}
            if line.hasPrefix("#EXT-X-MAP:") {
                guard parts.isEmpty,!line.contains("BYTERANGE"),let start=line.range(of:"URI=\""),
                      let end=line[start.upperBound...].firstIndex(of:"\"") else{throw unsupported}
                parts.append(try address(String(line[start.upperBound..<end])))
            }else if line.hasPrefix("#EXTINF:") {
                guard !waiting,!parts.isEmpty,let value=Double(line.dropFirst(8).prefix(while:{$0 != ","})),value.isFinite,value>0 else{throw unsupported}
                duration+=value;waiting=true
            }else if !line.hasPrefix("#") && !line.isEmpty {
                guard waiting else {throw unsupported}
                parts.append(try address(line));waiting=false
            }
        }
        guard !waiting,parts.count>1,parts.count<10000,duration.isFinite else{throw unsupported}
        return SegmentPlan(parts:parts,duration:duration)
    }
    static func validate(_ data:Data,header:Bool)throws {
        var offset=0,types=Set<String>()
        while offset+8<=data.count {
            let size=data[offset..<(offset+4)].reduce(0){$0*256+Int($1)}
            guard size>=8,size<=data.count-offset else {break}
            types.insert(String(decoding:data[(offset+4)..<(offset+8)],as:UTF8.self))
            offset+=size
        }
        let required:Set<String>=header ? ["ftyp","moov"] : ["moof","mdat"]
        guard offset==data.count,required.isSubset(of:types) else {throw Problem("Неполный фрагмент AAC.")}
    }
}

struct SegmentCache {
    let session:URLSession
    private func read(_ url:URL,part:Int) async throws->Data {
        guard SegmentPlan.allowed(url) else {throw Problem("Неподдерживаемый источник HLS.")}
        for attempt in 0...2 {
            try Task.checkCancellation()
            do {
                let request=URLRequest(url:url,cachePolicy:attempt==0 ? .returnCacheDataElseLoad:.reloadIgnoringLocalCacheData,timeoutInterval:18)
                let (data,response)=try await session.data(for:request)
                let status=(response as? HTTPURLResponse)?.statusCode ?? 0
                if status != 200 {Diagnostics.shared.record(.segment,number:part,status:status)}
                guard status==200,let final=response.url,SegmentPlan.allowed(final) else {throw Problem("HTTP \(status)")}
                if part>=0 {try SegmentPlan.validate(data,header:part==0)}
                return data
            }catch {
                try Task.checkCancellation()
                if attempt==2 || error is Problem {
                    Diagnostics.shared.record(part<0 ? .playlist : part==0 ? .header:.segment,error,number:part)
                    let name=part<0 ? "Плейлист" : part==0 ? "Заголовок AAC":"Фрагмент \(part)"
                    throw Problem(name+". "+error.localizedDescription)
                }
                try await Task.sleep(nanoseconds:UInt64(attempt+1)*300_000_000)
            }
        }
        throw Problem("Не удалось получить данные.")
    }
    func assemble(_ source:URL,expected:Double,progress:@Sendable (Double) async -> Void) async throws->URL {
        let plan=try SegmentPlan.parse(try await read(source,part:-1),base:source)
        guard expected<=0 || abs(plan.duration-expected)<max(3,expected*0.02) else {throw Problem("Длительность потока не совпадает с треком.")}
        let dest=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".mp4")
        guard FileManager.default.createFile(atPath:dest.path,contents:nil) else{throw Problem("Нет места для загрузки.")}
        do {
            let file=try FileHandle(forWritingTo:dest)
            defer {try? file.close()}
            for (index,url) in plan.parts.enumerated(){
                let part=try await read(url,part:index)
                try Task.checkCancellation()
                try file.write(contentsOf:part)
                await progress(Double(index+1)/Double(plan.parts.count))
            }
            try file.synchronize()
            return dest
        } catch {try? FileManager.default.removeItem(at:dest);throw error}
    }
}
