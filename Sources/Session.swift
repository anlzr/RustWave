import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
private final class NoRedirect:NSObject,URLSessionTaskDelegate {
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping @Sendable (URLRequest?)->Void){completionHandler(nil)}
}
extension Cloud {
    private func account(_ token:String,_ path:String,_ method:String) async throws -> Data {
        try await prepare()
        guard let url=URL(string:"https://api-v2.soundcloud.com/\(path)?client_id=\(client)") else {throw Problem("Ошибка адреса SoundCloud.")}
        var request=URLRequest(url:url,timeoutInterval:15)
        request.httpMethod=method
        request.setValue("OAuth "+token,forHTTPHeaderField:"Authorization")
        let (data,response)=try await session.data(for:request,delegate:NoRedirect())
        let code=(response as? HTTPURLResponse)?.statusCode ?? 0
        if code>=400 {Diagnostics.shared.record(.account,status:code)}
        if path.hasSuffix("/download"),let http=response as? HTTPURLResponse {
            if [301,302,303,307,308].contains(code),let location=http.value(forHTTPHeaderField:"Location") {
                return try JSONSerialization.data(withJSONObject:["redirectUri":location])
            }
            if [403,404].contains(code){throw Problem("SoundCloud не разрешил загрузку оригинала. Проверьте доступность скачивания на странице трека.")}
        }
        guard (200...299).contains(code) else {throw Problem(code==401 ? "SoundCloud отклонил токен. Подключите аккаунт заново." : "Ошибка SoundCloud (\(code)).")}
        return data
    }
    func profileStream(_ id:String,token:String,quality:Quality) async throws->Stream {
        guard OfflineStore.valid(id) else {throw StreamIssue.badMetadata}
        let data=try await account(token,"tracks/"+id,"GET")
        guard let track=try JSONSerialization.jsonObject(with:data) as? JSON else{throw StreamIssue.badMetadata}
        return try await resolveTrack(track,quality:quality)
    }
    func original(_ id:String,token:String) async throws->Original {
        guard OfflineStore.valid(id) else {throw Problem("Неверный номер трека.")}
        let info=try await account(token,"tracks/"+id,"GET")
        guard let meta=try JSONSerialization.jsonObject(with:info) as? JSON else {throw Problem("Не удалось проверить доступность загрузки.")}
        try Original.permitted(meta)
        let data=try await account(token,"tracks/"+id+"/download","GET")
        return try Original.resolve(data,metadata:meta)
    }
    func me(_ token:String) async throws -> (String,String,URL?) {
        let data=try await account(token,"me","GET")
        guard let j=try JSONSerialization.jsonObject(with:data) as? JSON,let id=j["id"] as? NSNumber,let name=j["username"] as? String else {throw Problem("Не удалось проверить профиль.")}
        return (id.stringValue,name,(j["avatar_url"] as? String).flatMap(URL.init(string:)))
    }
    func social(_ token:String,_ user:String,_ id:String,_ repost:Bool,_ remove:Bool) async throws {
        guard UInt64(user) != nil && UInt64(id) != nil else{throw Problem("Профиль не подключён.")}
        _=try await account(token,repost ? "me/track_reposts/"+id : "users/\(user)/track_likes/"+id,remove ? "DELETE":"PUT")
    }
}
