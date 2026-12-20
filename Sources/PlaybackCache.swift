import AVFoundation
import Foundation

// Keep AVFoundation's package in its original location. Only persist its relative path.
final class PlaybackCache:NSObject, AVAssetDownloadDelegate, @unchecked Sendable {
    static let shared=PlaybackCache()
    private struct Job {
        var continuation:CheckedContinuation<URL,Error>
        var location:URL?
    }
    // Both registration and delegate callbacks run on the main queue.
    private var jobs=[Int:Job]()
    private lazy var session:AVAssetDownloadURLSession = {
        let config=URLSessionConfiguration.background(withIdentifier:"app.anlzr.rustwave.offline.v1")
        config.isDiscretionary=false
        config.allowsCellularAccess=true
        return AVAssetDownloadURLSession(configuration:config,assetDownloadDelegate:self,delegateQueue:.main)
    }()
    @MainActor func fetch(_ asset:AVURLAsset,title:String) async throws -> URL {
        try Task.checkCancellation()
        let config=AVAssetDownloadConfiguration(asset:asset,title:title)
        let task=session.makeAssetDownloadTask(downloadConfiguration:config)
        return try await withTaskCancellationHandler(operation:{
            try await withCheckedThrowingContinuation { (continuation:CheckedContinuation<URL,Error>) in
                jobs[task.taskIdentifier]=Job(continuation:continuation)
                task.resume()
                if Task.isCancelled {task.cancel()}
            }
        },onCancel:{task.cancel()})
    }
    func urlSession(_ session:URLSession,assetDownloadTask task:AVAssetDownloadTask,willDownloadTo location:URL){
        jobs[task.taskIdentifier]?.location=location
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,didCompleteWithError error:Error?){
        guard let job=jobs.removeValue(forKey:task.taskIdentifier) else{return}
        if let error {
            if let local=job.location,OfflineStore.packagePath(local) != nil {try? FileManager.default.removeItem(at:local)}
            job.continuation.resume(throwing:error)
        }else if let local=job.location,OfflineStore.packagePath(local) != nil {
            job.continuation.resume(returning:local)
        }else{
            job.continuation.resume(throwing:Problem("iOS не вернула сохранённый аудиопоток."))
        }
    }
}
