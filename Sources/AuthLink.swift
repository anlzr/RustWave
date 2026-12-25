import Foundation

// Принимает токен только из собственной URL-схемы rustwave и только после проверки SoundCloud.
enum AuthLinkError: Equatable {
    case wrongPage, noToken, badLink, unknown

    var message: String {
        switch self {
        case .wrongPage:
            return "Откройте SoundCloud в Safari и запустите команду на странице soundcloud.com."
        case .noToken:
            return "Вход в SoundCloud не найден. Войдите на сайте, обновите ленту и повторите команду."
        case .badLink:
            return "Команда не передала токен. Проверьте её настройки."
        case .unknown:
            return "Не удалось прочитать ответ команды. Запустите её ещё раз."
        }
    }
}

enum AuthLink: Equatable {
    case token(String)
    case failure(AuthLinkError)

    static let scheme = "rustwave"
    static let maximumTokenLength = 4096

    static func normalizedToken(_ input: String) -> String? {
        var value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.lowercased().hasPrefix("oauth") {
            let rest = value.dropFirst(5)
            if rest.isEmpty || rest.first?.isWhitespace == true {
                value = rest.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        guard !value.isEmpty, value.count <= maximumTokenLength,
              value.unicodeScalars.allSatisfy({ $0.value >= 0x21 && $0.value <= 0x7E }) else { return nil }
        return value
    }

    static func soundCloudToken(_ cookies: [(name: String, domain: String, value: String)]) -> String? {
        for cookie in cookies where cookie.name == "oauth_token" {
            let domain = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            guard domain == "soundcloud.com" || domain.hasSuffix(".soundcloud.com") else { continue }
            if let token = normalizedToken(cookie.value) { return token }
        }
        return nil
    }

    static func route(for url: URL) -> AuthLink? {
        guard url.scheme?.lowercased() == scheme else { return nil }
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return .failure(.badLink) }
        let host = parts.host?.lowercased() ?? ""
        let items = parts.queryItems ?? []
        func value(_ name: String) -> String? { items.first(where: { $0.name == name })?.value }
        switch host {
        case "auth":
            guard let raw = value("token"), let token = normalizedToken(raw) else { return .failure(.badLink) }
            return .token(token)
        case "error":
            switch value("code") {
            case "wrong_page": return .failure(.wrongPage)
            case "no_token": return .failure(.noToken)
            default: return .failure(.unknown)
            }
        default:
            return .failure(.unknown)
        }
    }
}
