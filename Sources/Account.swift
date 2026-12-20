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
    func connect(_ input:String?=nil) async throws {
        guard var value=input ?? Vault.read() else{return}
        value=value.trimmingCharacters(in:.whitespacesAndNewlines)
        if value.lowercased().hasPrefix("oauth "){value=String(value.dropFirst(6))}
        guard !value.isEmpty && !value.contains(where:{$0.isWhitespace}) else {throw Problem("Проверьте токен.")}
        let (id,name)=try await Cloud.shared.me(value)
        try Task.checkCancellation()
        if input != nil {try Vault.save(value)} else if value != Vault.read(){return}
        if lib.profile != id {resetLikes()}
        lib.profile=id;lib.name=name
        try await syncLikes()
    }
    func resetLikes(){
        accountEpoch=UUID();pendingLikes=[:];lib.cloudLikes=[];likesRevision+=1
        info()
    }
    func syncLikes() async throws {
        let id=lib.profile,revision=likesRevision
        guard !id.isEmpty else{return}
        var path:String?="users/\(id)/track_likes"
        var items=[Song](),seen=Set<String>(),visited=Set<String>()
        while let page=path,visited.insert(page).inserted {
            let (batch,next)=try await Cloud.shared.likesPage(page)
            try Task.checkCancellation()
            guard lib.profile==id && likesRevision==revision else{return}
            items += batch.filter{seen.insert($0.id).inserted}
            path=next
            if lib.cloudLikes.isEmpty && !items.isEmpty {lib.cloudLikes=items;info()}
        }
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
