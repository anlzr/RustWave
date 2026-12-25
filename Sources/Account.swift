import Foundation
import Security
enum Vault {
    static var key:[String:Any] { [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"app.anlzr.rustwave.soundcloud",kSecAttrAccount as String:"active"] }
    static func read()->String? {
        var q=key
        q[kSecReturnData as String]=true
        var item:CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&item)==errSecSuccess,let d=item as? Data else{return nil}
        return String(data:d,encoding:.utf8)
    }
    static func save(_ value:String)throws {
        let fields=[kSecValueData as String:Data(value.utf8) as Any,kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly as Any]
        var status=SecItemUpdate(key as CFDictionary,fields as CFDictionary)
        if status==errSecItemNotFound {status=SecItemAdd(key.merging(fields){_,new in new} as CFDictionary,nil)}
        guard status==errSecSuccess else{throw Problem("Не удалось сохранить вход в связке ключей.")}
    }
    static func clear() throws {
        let status=SecItemDelete(key as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {throw Problem("Разблокируйте iPhone и повторите выход.")}
    }
}
@MainActor extension Player {
    @discardableResult
    func connect(_ input:String?=nil) async throws -> Bool {
        guard let raw=input ?? Vault.read() else{return false}
        guard let value=AuthLink.normalizedToken(raw) else {throw Problem("Проверьте токен.")}
        authAttempt+=1
        let attempt=authAttempt
        do {
            let (id,name,avatar)=try await Cloud.shared.me(value)
            try Task.checkCancellation()
            guard attempt==authAttempt else{return false}
            if input != nil {try Vault.save(value)} else if value != Vault.read(){return false}
            if lib.profile != id {resetLikes()}
            lib.profile=id;lib.name=name;lib.avatar=avatar
            try await syncLikes(attempt:attempt)
            return attempt==authAttempt
        } catch {
            if attempt != authAttempt {return false}
            throw error
        }
    }
    func receiveAuthLink(_ url:URL) {
        guard let link=AuthLink.route(for:url) else{return}
        switch link {
        case .failure(let error):
            message=error.message
        case .token(let token):
            authorize(token)
        }
    }
    func acceptWebToken(_ raw:String) {
        guard let token=AuthLink.normalizedToken(raw) else {
            message="Не удалось прочитать данные входа. Попробуйте войти ещё раз."
            return
        }
        authorize(token)
    }
    private func authorize(_ token:String) {
        Task {
            do {
                if try await connect(token) {message="SoundCloud подключён: \(lib.name)"}
            }catch{message=error.localizedDescription}
        }
    }
    func resetLikes(){
        accountEpoch=UUID();pendingLikes=[:];lib.cloudLikes=[];likesRevision+=1
        info()
    }
    func syncLikes(attempt:Int?=nil) async throws {
        let id=lib.profile,revision=likesRevision
        guard !id.isEmpty else{return}
        var path:String?="users/\(id)/track_likes"
        var items=[Song](),seen=Set<String>(),visited=Set<String>()
        while let page=path,visited.insert(page).inserted {
            let (batch,next)=try await Cloud.shared.likesPage(page)
            try Task.checkCancellation()
            guard lib.profile==id && likesRevision==revision && (attempt==nil || authAttempt==attempt) else{return}
            items += batch.filter{seen.insert($0.id).inserted}
            path=next
            if lib.cloudLikes.isEmpty && !items.isEmpty {lib.cloudLikes=items;info()}
        }
        guard attempt==nil || authAttempt==attempt else{return}
        lib.cloudLikes=items
        info()
    }
    func likeTitle(_ s:Song)->String {
        if s.file != nil {return liked(s) ? "Убрать из избранного":"В избранное"}
        return liked(s) ? "Снять лайк SoundCloud":"Лайк в SoundCloud"
    }
    func liked(_ s:Song)->Bool {
        if s.file != nil {return saved(s)}
        return pendingLikes[s.id] ?? lib.cloudLikes.contains{$0.id==s.id}
    }
    func like(_ s:Song){
        if s.file != nil {saveLocal(s);return}
        guard pendingLikes[s.id]==nil else{return}
        social(s,false,liked(s))
    }
    func social(_ song:Song,_ repost:Bool,_ remove:Bool) {
        let user=lib.profile,epoch=accountEpoch
        guard !user.isEmpty,let token=Vault.read() else {
            message="Для лайков и репостов подключите SoundCloud в медиатеке."
            return
        }
        if !repost {pendingLikes[song.id] = !remove;info()}
        Task {
            defer {
                if epoch==accountEpoch && !repost {pendingLikes[song.id]=nil;info()}
            }
            do {
                try await Cloud.shared.social(token,user,song.id,repost,remove)
                guard epoch==accountEpoch && lib.profile==user else{return}
                if repost {message="Трек опубликован в профиле.";return}
                likesRevision+=1
                let rest=lib.cloudLikes.filter{$0.id != song.id}
                lib.cloudLikes=remove ? rest : [song]+rest
            }catch{if epoch==accountEpoch {message=error.localizedDescription}}
        }
    }
}
