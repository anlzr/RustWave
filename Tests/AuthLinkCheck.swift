import Foundation

@main struct AuthLinkChecks {
    static func main() {
        var passed = 0
        func check(_ condition: Bool, _ name: String) {
            guard condition else { print("FAIL: \(name)"); exit(1) }
            passed += 1
        }

        let sample = "2-123456-7890123-AbCdEfGhIjKlMn"
        check(AuthLink.normalizedToken(sample) == sample, "sample token")
        check(AuthLink.normalizedToken("  OAuth \(sample)\n") == sample, "OAuth prefix and whitespace")
        check(AuthLink.normalizedToken("oauth \(sample)") == sample, "lowercase prefix")
        check(AuthLink.normalizedToken(sample + "+/=._~-") == sample + "+/=._~-", "URL punctuation")
        check(AuthLink.normalizedToken("") == nil, "empty")
        check(AuthLink.normalizedToken("OAuth ") == nil, "prefix only")
        check(AuthLink.normalizedToken("2-123 456") == nil, "inner space")
        check(AuthLink.normalizedToken("2-123\t456") == nil, "inner tab")
        check(AuthLink.normalizedToken("2-123\n456") == nil, "inner newline")
        check(AuthLink.normalizedToken("2-123\u{7F}456") == nil, "delete control")
        check(AuthLink.normalizedToken("2-123-абв") == nil, "non-ASCII")
        check(AuthLink.normalizedToken(String(repeating: "a", count: 4096)) != nil, "maximum length")
        check(AuthLink.normalizedToken(String(repeating: "a", count: 4097)) == nil, "over maximum length")

        func cookie(name: String = "oauth_token", domain: String = ".soundcloud.com", value: String = sample) -> (name: String, domain: String, value: String) {
            (name: name, domain: domain, value: value)
        }
        check(AuthLink.soundCloudToken([cookie()]) == sample, "cookie with leading dot")
        check(AuthLink.soundCloudToken([cookie(domain: "soundcloud.com")]) == sample, "cookie exact domain")
        check(AuthLink.soundCloudToken([cookie(domain: ".M.SoundCloud.com")]) == sample, "cookie subdomain and case")
        check(AuthLink.soundCloudToken([cookie(name: "sc_anonymous_id"), cookie()]) == sample, "cookie among others")
        check(AuthLink.soundCloudToken([cookie(name: "sc_anonymous_id", domain: "evil.example", value: sample)]) == nil, "no SoundCloud token")
        check(AuthLink.soundCloudToken([cookie(domain: ".evil.example")]) == nil, "foreign domain")
        check(AuthLink.soundCloudToken([cookie(domain: ".soundcloud.com.evil.example")]) == nil, "domain suffix attack")
        check(AuthLink.soundCloudToken([cookie(domain: ".notsoundcloud.com")]) == nil, "similar domain")
        check(AuthLink.soundCloudToken([cookie(value: "")]) == nil, "empty cookie value")
        check(AuthLink.soundCloudToken([cookie(value: "two words")]) == nil, "whitespace in cookie")
        check(AuthLink.soundCloudToken([cookie(value: "  OAuth \(sample)  ")]) == sample, "cookie with prefix")
        check(AuthLink.soundCloudToken([cookie(domain: ".evil.example"), cookie()]) == sample, "skip foreign then accept SoundCloud")
        check(AuthLink.soundCloudToken([cookie(value: "   "), cookie(value: sample)]) == sample, "skip empty then accept valid")

        func route(_ address: String) -> AuthLink? {
            guard let url = URL(string: address) else { return nil }
            return AuthLink.route(for: url)
        }

        check(route("rustwave://auth?token=\(sample)") == .token(sample), "valid link")
        check(route("RUSTWAVE://AUTH?token=\(sample)") == .token(sample), "scheme and host case")
        check(route("rustwave://auth?token=2%2B3%2F4%3D5%266%2E7%5F8%7E9-&source=shortcut") == .token("2+3/4=5&6.7_8~9-"), "encoded token and extra field")
        check(route("rustwave://auth?token=OAuth%20\(sample)") == .token(sample), "encoded OAuth prefix")
        check(route("rustwave://auth?token=") == .failure(.badLink), "empty token")
        check(route("rustwave://auth") == .failure(.badLink), "missing token")
        check(route("rustwave://auth?token=two%20words") == .failure(.badLink), "space in link token")
        check(route("rustwave://auth?token=%D0%B0") == .failure(.badLink), "non-ASCII link token")
        check(route("rustwave://error?code=wrong_page") == .failure(.wrongPage), "wrong page")
        check(route("rustwave://error?code=no_token") == .failure(.noToken), "no token")
        check(route("rustwave://error?code=something") == .failure(.unknown), "unknown error code")
        check(route("rustwave://error") == .failure(.unknown), "missing error code")
        check(route("rustwave://elsewhere?token=\(sample)") == .failure(.unknown), "unknown host")
        check(route("https://soundcloud.com/?token=\(sample)") == nil, "foreign scheme")
        check(route("rustwavex://auth?token=\(sample)") == nil, "foreign scheme prefix")
        check(!AuthLinkError.wrongPage.message.isEmpty && !AuthLinkError.noToken.message.isEmpty, "messages present")

        print("AuthLinkCheck: \(passed) passed")
    }
}
