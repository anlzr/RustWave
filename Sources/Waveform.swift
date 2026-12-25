import AVFoundation
import Foundation

// Keep decoding, network requests and cache access off the main actor.
actor Waveform {
    static let shared=Waveform()

    private struct Metadata:Decodable {
        let samples:[Int]
    }

    private func remote(_ song:Song,backup:URL?) async -> [Double] {
        var address=TimelineMath.metadataURL(song.waveform) ?? TimelineMath.metadataURL(backup)
        if address==nil,OfflineStore.valid(song.id),!Task.isCancelled {
            address=TimelineMath.metadataURL(try? await Cloud.shared.waveformURL(song.id))
        }
        guard let url=address,!Task.isCancelled else{return []}
        var request=URLRequest(url:url,cachePolicy:.returnCacheDataElseLoad,timeoutInterval:6)
        request.httpShouldHandleCookies=false
        do {
            let (data,response)=try await URLSession.shared.data(for:request)
            guard (response as? HTTPURLResponse)?.statusCode==200,
                  TimelineMath.metadataURL(response.url) != nil,data.count<131072 else{return []}
            return TimelineMath.bars(try JSONDecoder().decode(Metadata.self,from:data).samples)
        }catch{return []}
    }

    func load(_ song:Song,offline:OfflineTrack?) async -> [Double] {
        guard OfflineStore.valid(song.id) || UUID(uuidString:song.id) != nil else{return []}
        let cache=URL.cachesDirectory.appending(path:"wave-v1-\(song.id).json")
        let path=offline==nil ? cache:OfflineStore.shared.folder(song.id).appending(path:"wave-v1.json")
        if let result=read(path){return result}
        var result=[Double]()
        if let file=song.file {
            result=(try? await decode(URL.documentsDirectory.appending(path:file))) ?? []
        }else if let offline {
            if let cached=read(cache) {result=cached}
            else {result=(try? await decode(OfflineStore.shared.audio(offline))) ?? []}
        }
        if result.isEmpty,song.file==nil,!Task.isCancelled {
            result=await remote(song,backup:offline?.song.waveform)
        }
        guard !Task.isCancelled,!result.isEmpty else{return []}
        if let data=try? JSONEncoder().encode(result){try? data.write(to:path,options:.atomic)}
        return result
    }

    private func read(_ path:URL)->[Double]? {
        guard let data=try? Data(contentsOf:path),
              let bars=try? JSONDecoder().decode([Double].self,from:data),
              !bars.isEmpty,bars.count<=TimelineMath.barCount,
              bars.allSatisfy({(0...1).contains($0)}) else{return nil}
        return bars
    }

    // Only read local media. Use presentation times for variable-size MP4 packets.
    private func decode(_ url:URL) async throws -> [Double] {
        guard url.isFileURL else{return []}
        let asset=AVURLAsset(url:url)
        guard try await asset.load(.isReadable),
              let track=try await asset.loadTracks(withMediaType:.audio).first else{return []}
        let seconds=try await asset.load(.duration).seconds
        guard seconds.isFinite,seconds>0 else{return []}
        try Task.checkCancellation()
        let reader=try AVAssetReader(asset:asset)
        let output=AVAssetReaderTrackOutput(track:track,outputSettings:[
            AVFormatIDKey:kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey:32,AVLinearPCMIsFloatKey:true,
            AVLinearPCMIsBigEndianKey:false,AVLinearPCMIsNonInterleaved:false
        ])
        output.alwaysCopiesSampleData=false
        guard reader.canAdd(output) else{return []}
        reader.add(output)
        guard reader.startReading() else{return []}
        defer {if reader.status == .reading {reader.cancelReading()}}
        var levels=WaveLevels()
        var samples=[Float]()
        while let buffer=output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let block=CMSampleBufferGetDataBuffer(buffer) else{continue}
            let length=CMBlockBufferGetDataLength(block)
            let count=length/MemoryLayout<Float>.size
            let frames=CMSampleBufferGetNumSamples(buffer)
            guard frames>0,count>=frames,count%frames==0,length==count*4 else{continue}
            if samples.count<count {samples=[Float](repeating:0,count:count)}
            let status=samples.withUnsafeMutableBytes { bytes in
                CMBlockBufferCopyDataBytes(block,atOffset:0,dataLength:length,destination:bytes.baseAddress!)
            }
            guard status==0 else{return []}
            let start=CMSampleBufferGetPresentationTimeStamp(buffer).seconds
            let duration=CMSampleBufferGetDuration(buffer).seconds
            samples.withUnsafeBufferPointer {
                levels.add(UnsafeBufferPointer(rebasing:$0[..<count]),channels:count/frames,
                           start:start/seconds,end:(start+duration)/seconds)
            }
        }
        return reader.status == .completed ? levels.bars:[]
    }
}
