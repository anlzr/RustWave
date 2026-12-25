/*
 * RustWave 1.8.1 — запасной вход через Safari.
 * Действие «Выполнить JavaScript на веб-странице» в приложении «Команды».
 * Запускать из меню «Поделиться» Safari на странице soundcloud.com после входа.
 * Результат — ссылка rustwave://auth?token=... для действия «Открыть URL-адреса».
 * Скрипт читает только доступную странице cookie oauth_token и ничего не отправляет.
 */
(function () {
    "use strict";

    function failure(code) {
        return "rustwave://error?code=" + code;
    }

    try {
        var host = String(location.hostname || "").toLowerCase();
        var encrypted = String(location.protocol || "").toLowerCase() === "https:";
        if (!encrypted || !/^(?:[a-z0-9-]+\.)*soundcloud\.com$/.test(host)) {
            completion(failure("wrong_page"));
            return;
        }

        var token = null;
        var cookies = String(document.cookie || "").split(";");
        for (var i = 0; i < cookies.length; i++) {
            var item = cookies[i].replace(/^\s+|\s+$/g, "");
            var separator = item.indexOf("=");
            if (separator < 1 || item.slice(0, separator) !== "oauth_token") {
                continue;
            }
            var raw = item.slice(separator + 1);
            var value = raw;
            try {
                value = decodeURIComponent(raw);
            } catch (ignored) {
                value = raw;
            }
            value = value.replace(/^\s+|\s+$/g, "");
            if (value.length >= 2 && value.charAt(0) === '"' && value.charAt(value.length - 1) === '"') {
                value = value.slice(1, -1);
            }
            token = value;
            break;
        }

        if (!token || token.length > 4096 || !/^[\x21-\x7E]+$/.test(token)) {
            completion(failure("no_token"));
            return;
        }
        completion("rustwave://auth?token=" + encodeURIComponent(token));
    } catch (error) {
        completion(failure("unknown"));
    }
})();
