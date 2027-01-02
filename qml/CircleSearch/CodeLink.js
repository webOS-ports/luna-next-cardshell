/*
 * Copyright (C) 2026 Herman van Hazendonk <github.com@herrie.org>
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program.  If not, see <http://www.gnu.org/licenses/>
 */

.pragma library

// What is in a QR code, as Circle Search shows it on top of the code: a short
// label, and what a tap on it does.

var LONGEST = 28;

function _cut(text, longest) {
    return text.length > longest ? text.substring(0, longest - 1) + "…" : text;
}

// The site a link goes to
function siteOf(uri) {
    var site = uri.replace(/^https?:\/\//i, "").replace(/[\/?#\\].*$/, "");
    return site.substring(site.lastIndexOf("@") + 1).toLowerCase().replace(/^www\./, "");
}

/*
 * A link as the site it goes to and what fits of the rest. The site is what
 * tells whether to trust it: its name is never cut at the end, where it says
 * whose it is ("bank.com.evil.example"), and a user name before it, which can
 * look like one ("bank.com@evil.example"), is left out.
 */
function shortLink(uri) {
    var rest = uri.replace(/^https?:\/\//i, "");
    var end = rest.search(/[\/?#\\]/);
    var path = end < 0 ? "" : rest.substring(end);
    var site = siteOf(uri);
    if (site.length >= LONGEST)
        return "…" + site.substring(site.length - LONGEST + 1);
    return _cut(site + (path === "/" ? "" : path), LONGEST);
}

// { kind: "link" | "phone" | "text", label, target, site }: target is the address,
// the number, or the text; site is a link's, for where the label does not fit
function describe(text) {
    text = text.trim();
    if (/^https?:\/\/[^\s\/?#\\]\S*$/i.test(text))
        return { kind: "link", label: shortLink(text), target: text, site: siteOf(text) };
    if (/^www\.[^\s.\/]+\.\S+$/i.test(text))
        return { kind: "link", label: shortLink(text), target: "http://" + text, site: siteOf(text) };
    var phone = text.match(/^tel:([+0-9][0-9 ().\-]*)$/i);
    if (phone)
        return { kind: "phone", label: _cut(phone[1], LONGEST), target: phone[1].replace(/[^+0-9]/g, "") };
    // The name only: the password is in there too
    var network = text.match(/^WIFI:(?:.*;)?S:((?:\\.|[^;\\])*);/i);
    if (network)
        return { kind: "text", label: _cut("Wi-Fi: " + network[1].replace(/\\(.)/g, "$1"), LONGEST), target: text };
    return { kind: "text", label: _cut(text.replace(/\s+/g, " "), LONGEST), target: text };
}
