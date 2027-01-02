.pragma library

// Phone numbers in a line of text, to offer a call without being asked. So it
// is strict: a date, a price or an order number is not to look like one.

// Written before a number that is one, however it is written
var NAMED = /(?:^|[^a-z])(?:tel|telephone|telefon|telefoon|phone|mobile|mobil|mobiel|cell|call|fax)\.?\s*(?:no\.?|nr\.?|number)?\s*:?\s*$/i;
// With its area code, as in North America: 555-123-4567, (555) 123 4567
var NORTH_AMERICAN = /^(?:1[ .\-]?)?(?:\([2-9]\d\d\) ?|[2-9]\d\d[ .\-])[1-9]\d\d[ .\-]\d{4}$/;
var DATE = /(?:^|\D)(?:(?:0?[1-9]|[12]\d|3[01])[ .\/\-](?:0?[1-9]|[12]\d|3[01])[ .\/\-](?:19|20)\d\d|(?:19|20)\d\d[ .\/\-](?:0[1-9]|1[0-2])[ .\/\-](?:0[1-9]|[12]\d|3[01]))(?!\d)/;

function _isNumber(text, before) {
    var digits = text.replace(/\D/g, "");
    if (digits.length < 7 || digits.length > 15 || /^(\d)\1*$/.test(digits))
        return false;
    if (text.charAt(0) === "+")
        return digits.length >= 8 && digits.charAt(0) !== "0";
    if (DATE.test(text))
        return false;
    if (NORTH_AMERICAN.test(text) || NAMED.test(before))
        return true;
    // Dialled from abroad, or from elsewhere in the country
    if (/^00[1-9]/.test(digits))
        return digits.length >= 10 && /[^\d]/.test(text);
    return /^\(?0[1-9]/.test(text) && digits.length >= 9 && digits.length <= 12;
}

//! Those in text, as { start, end, target }: target is what to dial
function find(text) {
    var found = [], match;
    var candidate = /(?:\+ ?)?\(?\d(?:[ .\/\-]{0,2}[()]?[ .\/\-]?\d)*/g;
    while ((match = candidate.exec(text)) !== null) {
        var start = match.index, end = start + match[0].length;
        // A part of something longer: a word, a price, a time, a link
        if (/[\w#$€£¥%.,:=\/\-]$/.test(text.substring(0, start).replace(/:\s*$/, "")) && !/[:.]\s*$/.test(text.substring(0, start))
                || /\d[:.,]$/.test(text.substring(0, start)) || /^(?:\w|[:,.]\d|[%€£$¥@])/.test(text.substring(end)))
            continue;
        if (_isNumber(match[0], text.substring(0, start)))
            // +44 (0)20 is dialled without that 0
            found.push({ start: start, end: end,
                         target: (match[0].charAt(0) === "+" ? "+" : "")
                                 + (match[0].charAt(0) === "+" ? match[0].replace("(0)", "") : match[0]).replace(/\D/g, "") });
    }
    return found;
}
