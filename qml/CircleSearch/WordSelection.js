.pragma library
/*
 * The words Circle Search read off the screen, and picking among them.
 *
 * Words are { text, x, y, w, h } in the captured image's pixels, kept in the
 * order Tesseract read them, which follows columns; a selection is a sorted
 * list of indexes into them.
 *
 * Words that are not level have an angle, in degrees clockwise, and their x, y,
 * w and h are as with the image turned back by that about its top left corner:
 * there a line of them is one like any other. around is the level box around
 * such a word in the image itself.
 */

//! The point x,y turned by angle about the image's top left corner
function turn(x, y, angle) {
    if (!angle)
        return { x: x, y: y };
    var s = Math.sin(angle * Math.PI / 180), c = Math.cos(angle * Math.PI / 180);
    return { x: x * c - y * s, y: x * s + y * c };
}

//! The level box in the image that word is in
function around(word) {
    return word.around || word;
}

//! Where in the image the start or the end of word is, below its text by that
//! much
function endOf(word, atStart, below) {
    return turn(word.x + (atStart ? 0 : word.w), word.y + word.h + below, word.angle);
}

function _hasLetterOrDigit(text) {
    for (var i = 0; i < text.length; ++i) {
        var c = text.charAt(i);
        if ((c >= "0" && c <= "9") || c.toLowerCase() !== c.toUpperCase() || text.charCodeAt(i) >= 0x0590)
            return true;
    }
    return false;
}

// or as a quote or a parenthesis, which can be closed some words on
function _withoutLoneQuote(text, words, at) {
    var closing = { "\u2018": /['\u2019]/, "\u201c": /["\u201d]/, "\"": /["\u201d]/, "(": /\)/ }[text.charAt(0)];
    if (!closing || text.length < 3 || closing.test(text.slice(1)))
        return text;
    for (var i = at + 1; i < words.length && i < at + 40; ++i)
        if (closing.test(words[i].text || ""))
            return text;
    return text.slice(1);
}

// Whether word is what an icon or a frame looks like, and not text: a symbol
// that is not beside a word and about its size, or a character or two alone
// that was not read well
function _isStray(word, words) {
    var symbol = !_hasLetterOrDigit(word.text);
    // A character can be a whole word, but not in the scripts before Hebrew
    if (!symbol && (word.text.length > 2 || word.confidence >= 85 || word.text.charCodeAt(0) >= 0x0590))
        return false;
    return !words.some(function (other) {
        return other !== word && other.angle === word.angle && other.text.length > 1 && _hasLetterOrDigit(other.text)
               && Math.abs(other.y + other.h / 2 - word.y - word.h / 2) < 0.6 * other.h
               && Math.max(other.x - word.x - word.w, word.x - other.x - other.w) < 1.5 * other.h
               && word.h < 1.5 * other.h;
    });
}

//! recognizeText's words, without what it makes of icons, lines and empty
//! areas: blanks, low confidence, a lone symbol, or a character or two much
//! taller than the text around them. Given the rect that was read, also
//! without the words its edge cut through.
function fromReply(words, rect) {
    var kept = [], heights = [];
    for (var i = 0; words && i < words.length; ++i) {
        var word = words[i];
        if (!word.box || !word.text || !word.text.trim())
            continue;
        if (word.confidence < (_hasLetterOrDigit(word.text) ? 50 : 80) || /^[©®«»|\\@~¥]$/.test(word.text))
            continue;
        if (rect && (word.box.x <= rect.x + 1 || word.box.y <= rect.y + 1
                     || word.box.x + word.box.w >= rect.x + rect.w - 1
                     || word.box.y + word.box.h >= rect.y + rect.h - 1))
            continue;
        // The edge of a frame, read as a bracket or a bar with no partner
        var text = word.text.replace(/^[\[{|_](?=\w[^\]}]*$)/, "").replace(/^([^\[{]*\w)[\]}|_]$/, "$1");
        text = _withoutLoneQuote(text, words, i);
        var angle = word.turned && word.angle ? word.angle : 0, box = angle ? word.turned : word.box;
        kept.push({ text: text, x: box.x, y: box.y, w: box.w, h: box.h, confidence: word.confidence,
                    angle: angle, around: angle ? word.box : null });
        if (word.text.length > 2)
            heights.push(box.h);
    }
    if (heights.length > 0) {
        heights.sort(function (a, b) { return a - b; });
        var tall = 2.2 * heights[Math.floor(heights.length / 2)];
        kept = kept.filter(function (word) { return word.text.length > 2 || word.h < tall; });
    }
    return kept.filter(function (word) { return !_isStray(word, kept); });
}

function _centreIn(word, rect) {
    word = around(word);
    var x = word.x + word.w / 2, y = word.y + word.h / 2;
    return x >= rect.x && x <= rect.x + rect.w && y >= rect.y && y <= rect.y + rect.h;
}

//! The indexes of the words whose middle is in rect; or without any, of those
//! it goes over a good part of, as when only the start of one was circled.
//! None if that is a lone character much smaller than rect
function inRect(words, rect) {
    var found = [], touched = [];
    words.forEach(function (word, i) {
        if (_centreIn(word, rect))
            found.push(i);
        word = around(word);
        var w = Math.min(word.x + word.w, rect.x + rect.w) - Math.max(word.x, rect.x);
        var h = Math.min(word.y + word.h, rect.y + rect.h) - Math.max(word.y, rect.y);
        if (h >= 0.5 * word.h && w >= Math.min(0.4 * word.w, 0.5 * rect.w))
            touched.push(i);
    });
    if (found.length === 0)
        return touched;
    // A character in the midst of something much larger is a part of a picture
    var text = words[found[0]].text, first = around(words[found[0]]);
    return found.length === 1 && text.length <= 2 && first.w < rect.w / 3 && first.h < rect.h / 3 ? [] : found;
}

//! rect cut back to leave out the words around x,y, each at the side that
//! leaves the most of it
function without(words, rect, x, y) {
    words.forEach(function (word) {
        word = around(word);
        if (!_overlap(word, rect))
            return;
        var right = rect.x + rect.w, bottom = rect.y + rect.h, best = null;
        [{ x: rect.x, y: rect.y, w: word.x - rect.x, h: rect.h },
         { x: word.x + word.w, y: rect.y, w: right - word.x - word.w, h: rect.h },
         { x: rect.x, y: rect.y, w: rect.w, h: word.y - rect.y },
         { x: rect.x, y: word.y + word.h, w: rect.w, h: bottom - word.y - word.h }].forEach(function (part) {
            if (x > part.x && x < part.x + part.w && y > part.y && y < part.y + part.h
                    && (!best || part.w * part.h > best.w * best.h))
                best = part;
        });
        rect = best || rect;
    });
    return rect;
}

function _overlap(a, b) {
    return a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h;
}

//! all, with those of more that are not where it has a word already, each
//! after the last word that is above it or before it on its line
function add(all, more) {
    var merged = all.slice();
    more.forEach(function (word) {
        if (merged.some(function (other) { return _overlap(around(word), around(other)); }))
            return;
        var at = 0;
        merged.forEach(function (other, i) {
            var a = other, b = word;
            if (a.angle !== b.angle) {
                a = around(a);
                b = around(b);
            }
            var sameLine = Math.abs(a.y + a.h / 2 - b.y - b.h / 2) < 0.6 * Math.max(a.h, b.h);
            if (sameLine ? a.x < b.x : a.y < b.y)
                at = i + 1;
        });
        merged.splice(at, 0, word);
    });
    return merged;
}

//! The word at x,y, or the nearest within slop of it; -1 for none
function indexAt(words, x, y, slop) {
    var best = -1, bestDistance = slop;
    for (var i = 0; i < words.length; ++i) {
        var at = turn(x, y, -words[i].angle);
        var distance = Math.max(_outside(at.x, words[i].x, words[i].w), _outside(at.y, words[i].y, words[i].h));
        if (distance <= bestDistance && (best < 0 || distance < bestDistance)) {
            best = i;
            bestDistance = distance;
        }
    }
    return best;
}

function _outside(at, from, size) {
    return Math.max(0, from - at, at - (from + size));
}

//! The word a dragged handle at x,y belongs to: on its line rather than on
//! another one that has a word closer by
function nearest(words, x, y) {
    var best = -1, bestDistance = Infinity;
    for (var i = 0; i < words.length; ++i) {
        var at = turn(x, y, -words[i].angle);
        var distance = 4 * _outside(at.y, words[i].y, words[i].h) + _outside(at.x, words[i].x, words[i].w);
        if (distance < bestDistance) {
            best = i;
            bestDistance = distance;
        }
    }
    return best;
}

//! The indexes from a to b, either way round
function range(a, b) {
    var indexes = [];
    for (var i = Math.min(a, b); i <= Math.max(a, b); ++i)
        indexes.push(i);
    return indexes;
}

function _follows(before, word) {
    return before.angle === word.angle && Math.abs(before.y + before.h / 2 - word.y - word.h / 2) < 0.6 * Math.max(before.h, word.h)
           && word.x >= before.x;
}

//! The lines the selected words are on, { left, top, right, bottom, words };
//! words more than gap times their height apart are on lines of their own
function _lines(words, indexes, gap) {
    var lines = [], before = null;
    indexes.forEach(function (index) {
        var word = words[index];
        if (!word)
            return;
        var line = lines[lines.length - 1];
        if (before && _follows(before, word) && word.x - before.x - before.w < gap * Math.max(before.h, word.h)) {
            line.top = Math.min(line.top, word.y);
            line.right = Math.max(line.right, word.x + word.w);
            line.bottom = Math.max(line.bottom, word.y + word.h);
            line.words.push(word);
        } else {
            lines.push({ left: word.x, top: word.y, right: word.x + word.w, bottom: word.y + word.h,
                         angle: word.angle || 0, words: [word] });
        }
        before = word;
    });
    return lines;
}

//! The words of each line; of two columns, each has lines of its own
function lines(words) {
    return _lines(words, range(0, words.length - 1), 2).map(function (line) { return line.words; });
}

//! What to highlight for the selected words: a { left, top, right, bottom,
//! joined, angle } for each line of them, margin wider than its words. Lines of
//! one paragraph are joined: they meet halfway, with no gap or overlap.
function highlights(words, indexes, margin) {
    // Far apart on one line is two columns, not a space
    var bars = _lines(words, indexes, 2).map(function (line) {
        return { left: line.left - margin, top: line.top - margin,
                 right: line.right + margin, bottom: line.bottom + margin, joined: false, angle: line.angle };
    });
    for (var i = 1; i < bars.length; ++i) {
        var above = bars[i - 1], below = bars[i];
        var height = Math.min(above.bottom - above.top, below.bottom - below.top);
        if (below.angle === above.angle && below.top > above.top + height / 2 && below.top - above.bottom < 0.6 * height
                && below.left < above.right && above.left < below.right) {
            above.bottom = below.top = (above.bottom + below.top) / 2;
            above.joined = below.joined = true;
        }
    }
    return bars;
}

//! The selected words as one line of text, a word cut in two by the end of a
//! line in one piece
function textOf(words, indexes) {
    return _lines(words, indexes, Infinity).reduce(function (text, line) {
        return text + (text === "" || /\w-$/.test(text) ? "" : " ")
               + line.words.map(function (word) { return word.text; }).join(" ");
    }, "");
}

//! The rect around the block of text that word is in: the words of about its
//! size that are a space or a line apart from it, or from each other
function blockAround(words, index) {
    var inBlock = [index], seen = {};
    seen[index] = true;
    for (var n = 0; n < inBlock.length; ++n) {
        var word = words[inBlock[n]];
        words.forEach(function (other, i) {
            if (seen[i] || other.angle !== word.angle)
                return;
            var small = Math.min(word.h, other.h), large = Math.max(word.h, other.h);
            var apartX = Math.max(other.x - word.x - word.w, word.x - other.x - other.w);
            var apartY = Math.max(other.y - word.y - word.h, word.y - other.y - other.h);
            if (large < 2 * small && (apartY < 0 ? apartX < 1.5 * small : apartX < 0 && apartY < 1.2 * small)) {
                seen[i] = true;
                inBlock.push(i);
            }
        });
    }
    var left = Infinity, top = Infinity, right = -Infinity, bottom = -Infinity;
    inBlock.forEach(function (i) {
        var box = around(words[i]);
        left = Math.min(left, box.x);
        top = Math.min(top, box.y);
        right = Math.max(right, box.x + box.w);
        bottom = Math.max(bottom, box.y + box.h);
    });
    return { x: left, y: top, w: right - left, h: bottom - top };
}
