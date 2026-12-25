import SwiftUI
import AVFoundation
import MediaPlayer

actor Covers {
    static let shared=Covers()
    private let images=NSCache<NSURL,UIImage>()
    private var running=[URL:Task<UIImage?,Never>]()
    private let session:URLSession
    init(){
        images.totalCostLimit=36*1024*1024
        let config=URLSessionConfiguration.default
        config.urlCache=URLCache(memoryCapacity:4*1024*1024,diskCapacity:128*1024*1024,directory:URL.cachesDirectory.appending(path:"Artwork"))
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.timeoutIntervalForRequest=7
        config.httpShouldSetCookies=false
        session=URLSession(configuration:config)
    }
    private func fetch(_ url:URL) async -> UIImage? {
        if let hit=images.object(forKey:url as NSURL){return hit}
        if let job=running[url]{return await job.value}
        let job=Task.detached { [session] () -> UIImage? in
            var data:Data?
            if url.isFileURL && url.lastPathComponent=="cover.jpg" {data=try? Data(contentsOf:url)}
            else if url.isFileURL {
                let asset=AVURLAsset(url:url)
                if let meta=try? await asset.load(.commonMetadata),
                   let item=AVMetadataItem.metadataItems(from:meta,filteredByIdentifier:.commonIdentifierArtwork).first {
                    data=try? await item.load(.dataValue)
                }
            }else if url.scheme=="https",let (body,response)=try? await session.data(from:url),
                     (response as? HTTPURLResponse)?.statusCode==200 {data=body}
            guard let data,let raw=UIImage(data:data) else{return nil}
            return raw.preparingThumbnail(of:CGSize(width:500,height:500)) ?? raw
        }
        running[url]=job
        let result=await job.value
        running[url]=nil
        if let result {images.setObject(result,forKey:url as NSURL,cost:Int(result.size.width*result.size.height)*4)}
        return result
    }
    // A tiny colour map is enough for the soft backdrop. Prepare it off the main actor.
    func backdrop(_ url:URL) async -> UIImage? {
        guard let image=await image(url),!Task.isCancelled else{return nil}
        return image.preparingThumbnail(of:CGSize(width:7,height:7))
    }
    func preview(_ url:URL)->UIImage? {
        guard let thumb=URL(string:url.absoluteString.replacingOccurrences(of:"-t500x500.",with:"-large.")) else{return nil}
        return images.object(forKey:thumb as NSURL)
    }
    func image(_ url:URL,small:Bool=false) async -> UIImage? {
        if let hit=images.object(forKey:url as NSURL){return hit}
        if url.isFileURL {return await fetch(url)}
        for size in small ? ["large","t300x300","t500x500"] : ["t500x500","t300x300","large"] {
            guard !Task.isCancelled,let u=URL(string:url.absoluteString.replacingOccurrences(of:"-t500x500.",with:"-"+size+".")) else{return nil}
            if let result=await fetch(u){return result}
            if u==url && !url.absoluteString.contains("-t500x500.") {break}
        }
        return nil
    }
}
extension Song {
    var cover:URL? {
        if let file {return URL.documentsDirectory.appending(path:file)}
        if OfflineStore.valid(id) {
            let url=OfflineStore.shared.cover(id)
            if FileManager.default.fileExists(atPath:url.path){return url}
        }
        return art
    }
}
struct CoverPhoto:View {
    let url:URL?
    var small=false
    @LocalState private var photo:UIImage?
    @LocalState private var source:URL?
    var body:some View {
        ZStack {
            if source==url,let photo {Image(uiImage:photo).resizable().scaledToFill()}
            else {Color.clear}
        }.animation(.easeInOut(duration:0.24),value:source).task(id:url){
            guard let url else{photo=nil;source=nil;return}
            if !small,let preview=await Covers.shared.preview(url),!Task.isCancelled {
                source=url;photo=preview
            }
            let result=await Covers.shared.image(url,small:small)
            guard !Task.isCancelled else{return}
            source=url;photo=result
        }
    }
}
extension Player {
    func updateCover(_ s:Song) {
        coverTask?.cancel()
        artwork=nil
        if let icon=UIImage(named:"WaveCover"){setCover(icon)}
        coverTask=Task {
            if let url=s.cover,let preview=await Covers.shared.preview(url),!Task.isCancelled,current?.id==s.id {
                setCover(preview);info()
            }
            if let url=s.cover,let image=await Covers.shared.image(url),!Task.isCancelled,current?.id==s.id {
                setCover(image);info()
            }
            guard !Task.isCancelled else{return}
            for item in queue.dropFirst(index+1).prefix(2) {
                guard !Task.isCancelled else{return}
                if let url=item.cover {_ = await Covers.shared.image(url)}
            }
        }
    }
    private func setCover(_ image:UIImage) {
        artwork=MPMediaItemArtwork(boundsSize:image.size){size in
            guard size.width>0,size.height>0 else{return image}
            return image.preparingThumbnail(of:size) ?? image
        }
    }
}

struct PlayerBackdrop:View {
    let url:URL?
    @LocalState private var colors:UIImage?
    var body:some View {
        ZStack {
            Color.indigo
            if let colors {
                Image(uiImage:colors).resizable().interpolation(.high).scaledToFill()
            }
            LinearGradient(colors:[.black.opacity(0.28),.black.opacity(0.82)],startPoint:.top,endPoint:.bottom)
        }
        .clipped()
        .task(id:url){
            guard let url else{colors=nil;return}
            let map=await Covers.shared.backdrop(url)
            guard !Task.isCancelled else{return}
            withAnimation(.easeInOut(duration:0.25)){colors=map}
        }
    }
}
