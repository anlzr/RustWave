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
        guard (200...299).contains(code) else {throw Problem(code==401 ? "SoundCloud отклонил токен. Подключите аккаунт заново." : "Ошибка SoundCloud (\(code)).")}
        return data
    }
    func me(_ token:String) async throws -> (String,String) {
        let data=try await account(token,"me","GET")
        guard let j=try JSONSerialization.jsonObject(with:data) as? JSON,let id=j["id"] as? NSNumber,let name=j["username"] as? String else {throw Problem("Не удалось проверить профиль.")}
        return (id.stringValue,name)
    }
    func social(_ token:String,_ user:String,_ id:String,_ repost:Bool,_ remove:Bool) async throws {
        guard UInt64(user) != nil && UInt64(id) != nil else{throw Problem("Профиль не подключён.")}
        _=try await account(token,repost ? "me/track_reposts/"+id : "users/\(user)/track_likes/"+id,remove ? "DELETE":"PUT")
    }
}


