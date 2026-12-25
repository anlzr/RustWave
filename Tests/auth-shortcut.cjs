// Run: node Tests/auth-shortcut.cjs
"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const root = path.join(__dirname, "..", "Shortcuts");
const authSource = fs.readFileSync(path.join(root, "rustwave-auth.js"), "utf8");
const tokenSource = fs.readFileSync(path.join(root, "rustwave-token.js"), "utf8");
const sample = "2-123456-7890123-AbCdEfGhIjKlMn";
let passed = 0;

function run(source, cookie, hostname = "soundcloud.com", protocol = "https:") {
    const output = [];
    const context = vm.createContext({
        location: { hostname, protocol },
        document: { cookie },
        completion: value => output.push(value)
    });
    new vm.Script(source, { filename: "shortcut.js" }).runInContext(context);
    assert.equal(output.length, 1, "one completion call");
    return output[0];
}
function auth(cookie, hostname, protocol) {
    return run(authSource, cookie, hostname, protocol);
}
function ok(name, condition) { assert.ok(condition, name); passed += 1; }
function eq(name, actual, expected) { assert.equal(actual, expected, name); passed += 1; }

eq("main token", auth(`oauth_token=${sample}`), `rustwave://auth?token=${sample}`);
eq("main among cookies", auth(`sc_anonymous_id=abc; oauth_token=${sample}; locale=ru`), `rustwave://auth?token=${sample}`);
eq("main encoded cookie", auth(`oauth_token=2-123%2D456%2D789`), "rustwave://auth?token=2-123-456-789");
eq("main quoted cookie", auth(`oauth_token=%222-123-456%22`), "rustwave://auth?token=2-123-456");
eq("main raw quoted cookie", auth(`oauth_token="2-123-456"`), "rustwave://auth?token=2-123-456");
eq("main punctuation", auth(`oauth_token=a%2Bb%2Fc%3Dd%26e.f_g~h-i`), "rustwave://auth?token=a%2Bb%2Fc%3Dd%26e.f_g~h-i");
eq("main value contains equals", auth(`oauth_token=abc=def`), "rustwave://auth?token=abc%3Ddef");
eq("subdomain m", auth(`oauth_token=${sample}`, "m.soundcloud.com"), `rustwave://auth?token=${sample}`);
eq("subdomain secure", auth(`oauth_token=${sample}`, "secure.soundcloud.com"), `rustwave://auth?token=${sample}`);
eq("missing cookie", auth("sc_anonymous_id=abc"), "rustwave://error?code=no_token");
eq("empty cookie", auth("oauth_token="), "rustwave://error?code=no_token");
eq("similar cookie name", auth(`x_oauth_token=${sample}`), "rustwave://error?code=no_token");
eq("cookie name suffix", auth(`oauth_token_old=${sample}`), "rustwave://error?code=no_token");
eq("quoted empty cookie", auth(`oauth_token=%22%22`), "rustwave://error?code=no_token");
eq("space in token", auth("oauth_token=two%20words"), "rustwave://error?code=no_token");
eq("tab in token", auth("oauth_token=two%09words"), "rustwave://error?code=no_token");
eq("too long token", auth(`oauth_token=${"a".repeat(4097)}`), "rustwave://error?code=no_token");
eq("wrong host", auth(`oauth_token=${sample}`, "soundcloud.com.evil.example"), "rustwave://error?code=wrong_page");
eq("host suffix without dot", auth(`oauth_token=${sample}`, "evilsoundcloud.com"), "rustwave://error?code=wrong_page");
eq("plain http", auth(`oauth_token=${sample}`, "soundcloud.com", "http:"), "rustwave://error?code=wrong_page");
eq("empty page", auth(undefined, ""), "rustwave://error?code=wrong_page");
eq("maximum token", auth(`oauth_token=${"a".repeat(4096)}`), `rustwave://auth?token=${"a".repeat(4096)}`);

eq("fallback token", run(tokenSource, `oauth_token=${sample}`), sample);
eq("fallback encoded", run(tokenSource, "oauth_token=%222-123%2D456%22"), "2-123-456");
eq("fallback missing", run(tokenSource, "locale=ru"), "");
eq("fallback wrong host", run(tokenSource, `oauth_token=${sample}`, "example.com"), "");

// Скрипт не должен содержать сетевых вызовов и не читает refresh-cookie.
for (const source of [authSource, tokenSource]) {
    for (const forbidden of ["fetch(", "XMLHttpRequest", "sendBeacon", "WebSocket", "oauth_refresh_token", "localStorage", "sessionStorage", "eval("]) {
        ok(`no ${forbidden}`, !source.includes(forbidden));
    }
}

console.log(`auth-shortcut: ${passed} passed`);
