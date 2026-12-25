/*
 * RustWave 1.8.1 — ручной запасной вариант без открытия приложения.
 * Действие «Выполнить JavaScript на веб-странице», затем «Скопировать в буфер обмена».
 * Возвращает только значение cookie oauth_token. Вставьте его в поле «OAuth-токен»
 * на экране «Медиатека» → «Подключить SoundCloud» → «Вход вручную».
 */
(function () {
    "use strict";

    try {
        var host = String(location.hostname || "").toLowerCase();
        var encrypted = String(location.protocol || "").toLowerCase() === "https:";
        if (!encrypted || !/^(?:[a-z0-9-]+\.)*soundcloud\.com$/.test(host)) {
            completion("");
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
            completion("");
            return;
        }
        completion(token);
    } catch (error) {
        completion("");
    }
})();
