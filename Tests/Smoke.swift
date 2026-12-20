import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@main struct Test {
 static func main() async {
 let cloud = Cloud.shared
 do {
 let tracks = try await cloud.list("search/tracks",query:"electronic")
 print("tracks",tracks.count)
 guard let t = tracks.first else {return}
 let seeds = Discovery.seeds(t,tracks,Array(tracks.prefix(3)),Set(tracks.map(\.id)),[tracks.last!.id])
 precondition(seeds.count == 4 && seeds.first == t.id)
 do {
 for quality in Quality.allCases {
 let chosen=try await cloud.stream(t.id,quality:quality)
 let url=chosen.url
 print(quality.rawValue,chosen.label)
 let (data,response) = try await URLSession.shared.data(from:url)
 print("stream",(response as? HTTPURLResponse)?.statusCode ?? 0,data.count,data.starts(with:Data("#EXTM3U".utf8)))

 if quality != .automatic,let line=String(decoding:data,as:UTF8.self).split(separator:"\n").first(where:{!$0.hasPrefix("#")}),let segment=URL(string:String(line),relativeTo:url),segment.scheme=="https" {
 print("host",segment.host ?? "-")
 guard segment.host=="playback.media-streaming.soundcloud.cloud" || segment.host?.hasSuffix(".sndcdn.com")==true || segment.host?.hasSuffix(".soundcloud.com")==true else {throw Problem("unverified CDN")}

 let (chunk,response)=try await URLSession.shared.data(from:segment)
 print("audio bytes",chunk.count,(response as? HTTPURLResponse)?.statusCode ?? 0)
 }
 }
 } catch {print(error.localizedDescription)}
 let result = try await cloud.wave(seeds,excluding:[tracks.last!.id])
 precondition(Set(result.map(\.id)).isDisjoint(with:seeds+[tracks.last!.id]))
 print("wave",result.count)
 print("artists",try await cloud.hits("search/users","electronic").count)

 let hits=try await cloud.hits("search/playlists","electronic")
 print("playlists",hits.count)
 if let first=hits.first {print("playlist tracks",try await cloud.list(first.path).count)}
 }catch{print(error.localizedDescription)}
 }
}
