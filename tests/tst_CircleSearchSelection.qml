import QtQuick 2.12
import QtTest 1.0

import "../qml/CircleSearch"
import "../qml/CircleSearch/WordSelection.js" as WordSelection

/*
 * Picking text and pictures in Circle Search: strokes, taps, the handles, and
 * what is asked of the service for them. The service is a stand-in that keeps
 * the calls, for the test to answer.
 */
Item {
    id: root
    property real shadeWhenCaptured: -1
    property bool frameWhenCaptured: true
    width: 480
    height: 800

    property var calls: []
    property var launches: []

    QtObject {
        id: fakeService
        function call(uri, payload, done, failed) {
            root.calls.push({ method: uri.split("/").pop(), args: JSON.parse(payload), done: done, failed: failed });
        }
    }
    QtObject {
        id: fakeLauncher
        function launch(id, params) { root.launches.push({ id: id, params: params }); }
    }
    QtObject {
        id: fakeShooter
        function capture(name) { root.shadeWhenCaptured = testCase.findChild(overlay, "circleSearchShade").opacity;
            root.frameWhenCaptured = testCase.findChild(overlay, "circleSearchFrame").visible;
            return String(Qt.resolvedUrl("data/circle-search-screen.png")).replace("file://", ""); }
    }

    Item { id: gestureStrip; y: 770; width: 480; height: 30 }

    CircleSearchOverlay {
        id: overlay
        anchors.fill: parent
        service: fakeService
        launcher: fakeLauncher
        screenShooter: fakeShooter
        gestureArea: gestureStrip
    }

    TestCase {
        id: testCase
        name: "CircleSearchSelection"
        when: windowShown

        // Two lines: "Call me now" / "or later"
        readonly property var screenWords: [
            word("Call", 40, 100, 60), word("me", 110, 100, 40), word("now", 160, 100, 60),
            word("or", 40, 140, 30), word("later", 80, 140, 70)
        ]

        function word(text, x, y, w, confidence, h) {
            return { text: text, confidence: confidence === undefined ? 95 : confidence, box: { x: x, y: y, w: w, h: h || 20 } };
        }

        function take(method) {
            for (var i = 0; i < root.calls.length; ++i)
                if (root.calls[i].method === method)
                    return root.calls.splice(i, 1)[0];
            return null;
        }

        function answer(call, reply) {
            verify(call, "the service was asked");
            reply.returnValue = reply.returnValue === undefined ? true : reply.returnValue;
            call.done({ payload: JSON.stringify(reply) });
        }

        function openOverlay(status) {
            root.calls = [];
            root.launches = [];
            overlay.open();
            tryCompare(overlay, "phase", "selecting");
            answer(take("getStatus"), status || { imageSearchEngines: [{ id: "google", name: "Google Lens" }] });
        }

        function readScreen(words) { answer(take("recognizeText"), { words: words || screenWords }); }

        function stroke(x1, y1, x2, y2) {
            var input = overlay;
            mousePress(input, x1, y1);
            mouseMove(input, (x1 + x2) / 2, (y1 + y2) / 2);
            mouseMove(input, x2, y2);
            mouseRelease(input, x2, y2);
        }

        function drag(name, x, y) {
            var handle = findChild(overlay, name);
            verify(handle && handle.visible, name + " is there");
            var from = handle.mapToItem(overlay, handle.width / 2, handle.height / 2);
            mousePress(overlay, from.x, from.y);
            mouseMove(overlay, (from.x + x) / 2, (from.y + y) / 2);
            mouseMove(overlay, x, y);
            mouseRelease(overlay, x, y);
        }

        function cleanup() {
            overlay.screenLocked = false;
            if (overlay.phase !== "idle")
                overlay.close();
        }

        function test_what_icons_were_read_as_is_left_out() {
            var words = WordSelection.fromReply([word("Mail", 0, 0, 40), word("Wi", 50, 0, 20, 12),
                                                 word("|", 80, 0, 5, 90), word("-", 44, 0, 5, 95), word("日", 99, 0, 9, 60),
                                                 word(" ", 0, 0, 400), { text: "w", confidence: 79, box: { x: 0, y: 50, w: 110, h: 110 } }]);
            compare(words.map(function (w) { return w.text; }), ["Mail", "-", "日"]);
        }

        function test_the_edge_of_a_frame_is_no_part_of_the_word() {
            var words = WordSelection.fromReply([word("[SENSORS", 0, 0, 90), word("Accept]", 99, 0, 90), word("[1]", 200, 0, 30)]);
            compare(words.map(function (w) { return w.text; }), ["SENSORS", "Accept", "[1]"]);
        }

        function test_line_breaks_are_kept() {
            compare(WordSelection.textOf(WordSelection.fromReply(screenWords), [1, 2, 3, 4]), "me now or later");
        }

        function textOf(words) {
            var read = WordSelection.fromReply(words);
            return WordSelection.textOf(read, read.map(function (w, i) { return i; }));
        }

        function test_a_paragraph_is_in_one_piece() {
            // As read off the Circle Search settings page
            compare(textOf([word("What", 25, 1082, 100, 95, 33), word("engine", 700, 1090, 120, 95, 40), word("you", 930, 1090, 66, 95, 33),
                            word("tap", 25, 1137, 55, 95, 40), word("artwork", 880, 1131, 132, 95, 33),
                            word("and", 25, 1180, 64, 95, 33), word("only.", 215, 1180, 80, 95, 40)]),
                    "What engine you tap artwork and only.");
            compare(textOf([word("a", 10, 10, 20), word("multi-", 40, 10, 100), word("touch", 10, 36, 100)]), "a multi-touch");
        }

        function test_lines_are_one_line_of_text() {
            compare(textOf([word("Jo", 10, 10, 30), word("Long", 10, 36, 80), word("Street", 100, 36, 90), word("Town", 10, 62, 60)]),
                    "Jo Long Street Town");
        }

        readonly property var imageEngines: [{ id: "lens", name: "Lens", takesTerms: true }, { id: "plain", name: "Plain", takesTerms: false }]

        function tapSheet() {
            var sheet = findChild(overlay, "circleSearchSheet");
            tryVerify(function () { return sheet.y === 0 || sheet.y + sheet.height <= overlay.height; });
            wait(200);
            mouseClick(sheet, sheet.width / 2, 5);
        }

        function test_the_text_can_be_changed_before_the_search() {
            openOverlay({ textSearchEngines: textEngines });
            readScreen();
            mouseClick(overlay, 130, 110);
            var field = findChild(overlay, "circleSearchField");
            compare(field.text, "me");
            verify(!overlay.editing);
            tapSheet();
            verify(overlay.editing);
            keyClick("x");
            compare(overlay.recognisedText, "mex");
            // Back is out of the field first
            overlay.back();
            verify(!overlay.editing);
            compare(overlay.phase, "result");
            compare(field.text, "mex");
            tapSheet();
            keyClick(Qt.Key_Return);
            compare(root.launches[0].params.target, "https://duckduckgo.com/?q=mex");
            compare(overlay.phase, "idle");
        }

        function test_words_can_go_with_a_picture_data() {
            return [{ tag: "typed", engine: "", typed: true, terms: "ab" }, { tag: "none", engine: "", typed: false, terms: "" },
                    { tag: "engine takes none", engine: "plain", typed: true, terms: "" }];
        }
        function test_words_can_go_with_a_picture(data) {
            openOverlay({ imageSearchEngines: imageEngines });
            answer(take("getPreferences"), { circleSearchImageEngine: data.engine });
            readScreen();
            stroke(100, 300, 300, 450);
            answer(take("recognizeText"), { words: [] });
            compare(findChild(overlay, "circleSearchMessage").text, "Search for this image?");
            compare(findChild(overlay, "circleSearchPlaceholder").text, "Add search terms");
            if (data.typed) {
                tapSheet();
                compare(overlay.editing, data.engine === "");
                keyClick("a");
                keyClick("b");
            }
            overlay._imageSearch();
            compare(take("imageSearch").args.terms, data.terms);
            verify(!overlay.editing);
        }

        function test_another_selection_drops_what_was_typed() {
            openOverlay({ imageSearchEngines: imageEngines });
            readScreen();
            mouseClick(overlay, 130, 110);
            tapSheet();
            keyClick("x");
            overlay._stopEditing();
            drag("circleSearchTextEnd", 190, 132);
            compare(overlay.recognisedText, "me now");
            compare(findChild(overlay, "circleSearchField").text, "me now");
            compare(overlay.imageTerms, "");
        }

        function test_symbols_are_text_only_beside_words() {
            var texts = function (words) { return WordSelection.fromReply(words).map(function (w) { return w.text; }).join(" "); };
            compare(texts([word("Pre", 0, 0, 50), word("-", 60, 8, 10, 93, 4), word("Wikipedia", 80, 0, 90)]), "Pre - Wikipedia");
            // In a logo: alone, and beside a word but much taller
            compare(texts([word(")", 40, 300, 18, 95, 60)]), "");
            compare(texts([word(")", 0, 0, 18, 95, 60), word("Circle", 30, 20, 90)]), "Circle");
            compare(texts([word("CO", 40, 300, 40, 77)]), "");
            compare(texts([word("日", 40, 300, 20, 60)]), "日");
            compare(texts([word("27", 40, 300, 30, 96)]), "27");
        }

        function test_a_logo_is_a_picture_data() {
            return [
                { tag: "a symbol", found: [word(")", 150, 340, 14, 93, 40)] },
                { tag: "a small letter", found: [word("C", 150, 340, 20, 92, 20)] },
                { tag: "a word beside it", found: [word("Circle", 235, 340, 120, 96, 30)] }
            ];
        }
        function test_a_logo_is_a_picture(data) {
            openOverlay();
            readScreen(data.found);
            stroke(80, 280, 250, 440);
            answer(take("recognizeText"), { words: data.found });
            compare(overlay.recognisedText, "");
            verify(overlay.pictureOnly);
        }

        function test_a_tapped_logo_has_a_box_clear_of_the_words_around() {
            openOverlay();
            var around = [word("Status", 10, 170, 100), word("Title", 280, 240, 90), word("HEADER", 150, 310, 120)];
            readScreen(around);
            mouseClick(overlay, 220, 250);
            answer(take("recognizeText"), { words: [] });
            compare(overlay.phase, "result");
            compare(overlay.recognisedText, "");
            verify(overlay.hasBox && overlay.pictureOnly);
            verify(overlay.box.x < 220 && overlay.box.x + overlay.box.width <= 281);
            verify(overlay.box.y < 250 && overlay.box.y + overlay.box.height <= 311);
            verify(!take("recognizeText"));
        }

        function test_frames_read_as_quotes() {
            var texts = function (words) { return WordSelection.fromReply(words).map(function (w) { return w.text; }).join(" "); };
            compare(texts([word("\u2018TRANSLATION", 0, 0, 90)]), "TRANSLATION");
            compare(texts([word("(SEARCH", 0, 0, 90), word("WITH", 99, 0, 60)]), "SEARCH WITH");
            compare(texts([word("(see", 0, 0, 90), word("below)", 99, 0, 60)]), "(see below)");
            compare(texts([word("\u201cGood", 0, 0, 90), word("day\u201d", 99, 0, 60)]), "\u201cGood day\u201d");
        }

        function test_circling_a_part_of_a_word_is_enough_data() {
            return [{ tag: "read" }, { tag: "read only up close", closer: true }];
        }
        function test_circling_a_part_of_a_word_is_enough(data) {
            openOverlay();
            var header = [word("TRANSLATION", 37, 300, 312, 95, 33)];
            readScreen(data.closer ? [] : header);
            stroke(45, 315, 130, 320);
            if (data.closer) {
                var call = take("recognizeText");
                compare(call.args.rect.x, 0);
                compare(call.args.rect.w, overlay.width);
                answer(call, { words: header });
            }
            compare(overlay.phase, "result");
            compare(overlay.recognisedText, "TRANSLATION");
            verify(covers(header[0]));
        }

        function test_a_tap_selects_a_word() {
            openOverlay();
            readScreen();
            mouseClick(overlay, 130, 110);
            compare(overlay.phase, "result");
            compare(overlay.recognisedText, "me");
            verify(!overlay.hasBox);
        }

        function test_a_tap_on_a_missed_word_finds_it() {
            openOverlay();
            readScreen();
            mouseClick(overlay, 180, 150); // after "later", on its line
            var call = take("recognizeText");
            compare(call.args.rect.w, 480);
            verify(call.args.rect.y < 140 && call.args.rect.y + call.args.rect.h > 160);
            answer(call, { words: [word("later", 80, 140, 70), word("today", 160, 140, 60)] });
            compare(overlay.recognisedText, "today");
            drag("circleSearchTextStart", 45, 172);
            compare(overlay.recognisedText, "or later today");
        }

        function test_the_chosen_engine_is_asked() {
            openOverlay();
            readScreen();
            answer(take("getPreferences"), { circleSearchImageEngine: "bing" });
            stroke(100, 300, 300, 450);
            answer(take("recognizeText"), { words: [] });
            overlay._imageSearch();
            compare(take("imageSearch").args.engine, "bing");
        }

        readonly property var textEngines: [
            { id: "duckduckgo", name: "DuckDuckGo", url: "https://duckduckgo.com/?q=#{searchTerms}" },
            { id: "justtype", name: "Same as Just Type", url: "" },
            { id: "bing", name: "Bing", url: "https://www.bing.com/search?q=#{searchTerms}" }
        ]

        function test_text_is_searched_with_the_chosen_engine_data() {
            return [
                { tag: "none chosen", engine: undefined, url: "https://duckduckgo.com/?q=a%20%26%20b%24" },
                { tag: "chosen", engine: "bing", url: "https://www.bing.com/search?q=a%20%26%20b%24" },
                { tag: "gone", engine: "altavista", url: "https://duckduckgo.com/?q=a%20%26%20b%24" }
            ];
        }
        function test_text_is_searched_with_the_chosen_engine(data) {
            openOverlay({ textSearchEngines: textEngines });
            answer(take("getPreferences"), { circleSearchTextEngine: data.engine });
            overlay._search("a & b$");
            compare(root.launches[0].params.target, data.url);
            verify(!take("getUniversalSearchList"));
        }

        function test_text_is_searched_with_just_types_engine_data() {
            return [{ tag: "picked", engines: textEngines }, { tag: "older service", engines: undefined }];
        }
        function test_text_is_searched_with_just_types_engine(data) {
            openOverlay({ textSearchEngines: data.engines });
            answer(take("getPreferences"), { circleSearchTextEngine: "justtype" });
            overlay._search("palm");
            answer(take("getUniversalSearchList"), { defaultSearchEngine: "x",
                UniversalSearchList: [{ id: "x", type: "web", enabled: true, url: "https://x.org/?s=#{searchTerms}" }] });
            compare(root.launches[0].params.target, "https://x.org/?s=palm");
        }

        function test_a_tap_before_the_screen_was_read_waits_for_it() {
            openOverlay();
            mouseClick(overlay, 130, 110);
            compare(overlay.phase, "recognizing");
            readScreen();
            compare(overlay.phase, "result");
            compare(overlay.recognisedText, "me");
        }

        function test_the_handles_extend_and_shrink_the_text() {
            openOverlay();
            readScreen();
            mouseClick(overlay, 130, 110);
            drag("circleSearchTextEnd", 120, 172);
            compare(overlay.recognisedText, "me now or later");
            drag("circleSearchTextStart", 190, 132);
            compare(overlay.recognisedText, "now or later");
            // Not past the other end
            drag("circleSearchTextEnd", 45, 132);
            compare(overlay.recognisedText, "now");
        }

        function test_a_word_the_edge_cut_is_left_out() {
            var words = WordSelection.fromReply([word("Broad", 40, 100, 60), word("cast", 96, 120, 30)],
                                                { x: 40, y: 90, w: 100, h: 60 });
            compare(words.map(function (w) { return w.text; }), ["cast"]);
        }

        function test_a_stroke_selects_the_words_in_its_box() {
            openOverlay();
            readScreen();
            stroke(35, 95, 155, 125);
            compare(overlay.phase, "result");
            compare(overlay.recognisedText, "Call me");
            verify(!take("recognizeText"), "no second reading");
            verify(overlay.hasBox);
            // and past it, with the handle
            drag("circleSearchTextEnd", 200, 132);
            compare(overlay.recognisedText, "Call me now");
        }

        function test_a_stroke_before_the_screen_was_read_waits_for_it() {
            openOverlay();
            stroke(35, 95, 155, 125);
            compare(overlay.phase, "recognizing");
            readScreen();
            compare(overlay.phase, "result");
            compare(overlay.recognisedText, "Call me");
        }

        function test_a_closer_look_where_no_words_were_found() {
            openOverlay();
            readScreen();
            stroke(100, 300, 300, 450);
            var call = take("recognizeText");
            verify(call.args.rect.w >= 200 && call.args.rect.h >= 150);
            answer(call, { words: [word("tiny", 150, 350, 40)] });
            compare(overlay.recognisedText, "tiny");
        }

        function test_a_corner_resizes_the_box_and_reads_it_again() {
            openOverlay();
            readScreen();
            stroke(35, 95, 155, 125);
            var before = overlay.box;
            drag("circleSearchCorner3", 300, 200);
            fuzzyCompare(overlay.box.x + overlay.box.width, 300, 2);
            fuzzyCompare(overlay.box.y + overlay.box.height, 200, 2);
            compare(overlay.box.x, before.x);
            compare(overlay.recognisedText, "Call me now or later");
        }

        function test_a_picture_is_sent_only_from_its_button() {
            openOverlay();
            readScreen();
            stroke(100, 300, 300, 450);
            answer(take("recognizeText"), { words: [] });
            compare(overlay.phase, "result");
            verify(!take("imageSearch"), "nothing is sent on its own");
            verify(!findChild(overlay, "circleSearchPrimary").visible);
            var button = findChild(overlay, "circleSearchImage");
            verify(button.visible);
            wait(250); // the sheet slides in
            mouseClick(button);
            var call = take("imageSearch");
            compare(call.args.rect.x, Math.round(overlay.box.x));
            compare(call.args.rect.w, Math.round(overlay.box.width));
            answer(call, { url: "file:///tmp/circlesearch-image.html" });
            compare(root.launches.length, 1);
            compare(root.launches[0].params.target, "file:///tmp/circlesearch-image.html");
            compare(overlay.phase, "idle");
        }

        function test_a_failed_image_search_says_so() {
            openOverlay();
            readScreen();
            stroke(100, 300, 300, 450);
            answer(take("recognizeText"), { words: [] });
            overlay._imageSearch();
            answer(take("imageSearch"), { returnValue: false, errorText: "No." });
            compare(overlay.phase, "error");
            compare(overlay.statusText, "No.");
            compare(root.launches.length, 0);
        }

        function test_without_image_search_a_picture_is_a_dead_end() {
            openOverlay({});
            readScreen();
            stroke(100, 300, 300, 450);
            answer(take("recognizeText"), { words: [] });
            compare(overlay.phase, "error");
        }

        function covers(word) {
            return overlay.box.x < word.box.x && overlay.box.y < word.box.y
                   && overlay.box.x + overlay.box.width > word.box.x + word.box.w
                   && overlay.box.y + overlay.box.height > word.box.y + word.box.h;
        }

        function test_the_shade_is_not_in_the_captured_picture() {
            var shade = findChild(overlay, "circleSearchShade");
            tryCompare(shade, "opacity", 0);
            openOverlay();
            compare(root.shadeWhenCaptured, 0);
            verify(!root.frameWhenCaptured);
            verify(findChild(overlay, "circleSearchFrame").visible);
            verify(findChild(overlay, "circleSearchHint").visible);
            tryCompare(shade, "opacity", 0.35);
        }

        function test_a_line_has_one_highlight_and_a_paragraph_no_gaps() {
            var words = WordSelection.fromReply([word("Call", 40, 102, 60), word("me", 110, 100, 40),
                                                 word("or", 40, 130, 30), word("later", 80, 132, 70),
                                                 word("Next", 40, 300, 60), word("Off", 400, 300, 40)]);
            var bars = WordSelection.highlights(words, [0, 1, 2, 3, 4, 5], 2);
            compare(bars.length, 4);
            compare([bars[0].left, bars[0].top, bars[0].right], [38, 98, 152]);
            compare(bars[0].bottom, bars[1].top);
            verify(bars[0].joined && bars[1].joined);
            compare(bars[1].right, 152);
            // Another paragraph, and another column
            verify(!bars[2].joined && !bars[3].joined);
            compare([bars[2].right, bars[3].left], [102, 398]);
            compare(WordSelection.highlights(words, [], 2), []);
        }

        function test_the_highlight_follows_the_handles() {
            openOverlay();
            readScreen();
            mouseClick(overlay, 130, 110);
            verify(findChild(overlay, "circleSearchHighlight0"));
            verify(!findChild(overlay, "circleSearchHighlight1"));
            drag("circleSearchTextEnd", 120, 172);
            compare(overlay.recognisedText, "me now or later");
            verify(findChild(overlay, "circleSearchHighlight1"));
            verify(!findChild(overlay, "circleSearchHighlight2"));
        }

        function test_the_box_takes_in_the_whole_of_its_words() {
            openOverlay();
            readScreen();
            stroke(60, 105, 140, 115); // through the middles of "Call" and "me"
            compare(overlay.recognisedText, "Call me");
            verify(covers(screenWords[0]) && covers(screenWords[1]));
            verify(!covers(screenWords[2]));
            // and grows and shrinks with what the handles select
            drag("circleSearchTextEnd", 120, 172);
            compare(overlay.recognisedText, "Call me now or later");
            verify(screenWords.every(covers));
            compare(overlay.selectionRect.h, Math.round(overlay.box.height));
            drag("circleSearchTextEnd", 120, 132);
            compare(overlay.recognisedText, "Call me");
            verify(!covers(screenWords[2]) && !covers(screenWords[4]));
        }

        function test_a_box_without_text_stays_as_drawn() {
            openOverlay();
            readScreen();
            stroke(100, 300, 300, 450);
            var drawn = overlay.box;
            answer(take("recognizeText"), { words: [] });
            compare(overlay.box, drawn);
        }

        function test_a_swipe_back_on_the_gesture_area_cancels_data() {
            return [{ tag: "selecting" }, { tag: "recognizing" }, { tag: "result" }];
        }
        function test_a_swipe_back_on_the_gesture_area_cancels(data) {
            openOverlay();
            if (data.tag !== "recognizing")
                readScreen();
            if (data.tag !== "selecting")
                mouseClick(overlay, 130, 110);
            compare(overlay.phase, data.tag);
            stroke(150, 785, 300, 785); // forward: nothing
            compare(overlay.phase, data.tag);
            stroke(300, 785, 150, 785);
            compare(overlay.phase, "idle");
            verify(take("discardFrame"));
        }

        function test_back_leaves_the_language_picker_first() {
            openOverlay();
            readScreen();
            mouseClick(overlay, 130, 110);
            overlay.langPickerOpen = true;
            overlay.back();
            verify(!overlay.langPickerOpen);
            compare(overlay.phase, "result");
            overlay.back();
            compare(overlay.phase, "idle");
        }

        function test_a_tap_beside_the_selection_deselects_data() {
            return [{ tag: "a word" }, { tag: "a picture", picture: true }];
        }
        function test_a_tap_beside_the_selection_deselects(data) {
            openOverlay();
            readScreen();
            if (data.picture) {
                stroke(100, 300, 300, 450);
                answer(take("recognizeText"), { words: [] });
                verify(overlay.pictureOnly && overlay.hasBox);
            } else {
                mouseClick(overlay, 130, 110);
            }
            compare(overlay.phase, "result");
            mouseClick(overlay, 400, 560); // puts the sheet aside first
            compare(overlay.phase, "result");
            verify(overlay.minimized);
            mouseClick(overlay, 400, 560);
            compare(overlay.phase, "selecting");
            verify(!take("recognizeText"), "at once, without another look");
            verify(!take("discardFrame"));
            compare(overlay.selectedWords.length, 0);
            verify(!overlay.hasBox && !overlay.pictureOnly);
            verify(findChild(overlay, "circleSearchHint").visible);
            // and it goes on from there
            mouseClick(overlay, 130, 110);
            compare(overlay.phase, "result");
            compare(overlay.selectedWords.length, 1);
        }

        function test_translating() {
            openOverlay({ translateConfigured: true });
            readScreen();
            mouseClick(overlay, 130, 110);
            var original = overlay.recognisedText;
            wait(250); // for the sheet to be in place
            mouseClick(findChild(overlay, "circleSearchTranslate"));
            verify(overlay.langPickerOpen);
            verify(!take("translate"));
            overlay._setTarget("nl");
            verify(!overlay.langPickerOpen);
            verify(overlay.translating);
            compare(overlay.phase, "recognizing");
            var asked = take("translate");
            compare(asked.args.target, "nl");
            compare(asked.args.text, original);
            answer(asked, { returnValue: true, translatedText: "vertaald", detectedSource: "en" });
            compare(overlay.phase, "result");
            compare(overlay.displayText, "vertaald");
            compare(overlay.recognisedText, original);
            verify(overlay.translatedShown && !overlay.translating);
            // Back and forth, without asking again
            var toggle = findChild(overlay, "circleSearchToggle"), field = findChild(overlay, "circleSearchField");
            compare(field.text, "vertaald");
            compare(findChild(overlay, "circleSearchTranslate").label, "Dutch ▾");
            tapSheet();
            verify(!overlay.editing, "a translation is not to be typed in");
            compare(toggle.text, "Show original");
            mouseClick(toggle);
            compare(field.text, original);
            compare(toggle.text, "Show translation");
            mouseClick(toggle);
            compare(field.text, "vertaald");
            verify(!take("translate"));
            // but not for a text that was changed since
            mouseClick(toggle);
            tapSheet();
            keyClick("x");
            verify(!toggle.visible);
            compare(findChild(overlay, "circleSearchTranslate").label, "Translate to ▾");
        }
        TextEdit { id: pasted }
        function test_copy_takes_what_is_shown_data() {
            return [{ tag: "translation", shown: true }, { tag: "original", shown: false }];
        }
        function test_copy_takes_what_is_shown(data) {
            openOverlay({ translateConfigured: true });
            readScreen();
            mouseClick(overlay, 130, 110);
            var original = overlay.recognisedText;
            overlay._setTarget("nl");
            answer(take("translate"), { returnValue: true, translatedText: "vertaald", detectedSource: "en" });
            overlay._showTranslation(data.shown);
            wait(250);
            mouseClick(findChild(overlay, "circleSearchCopy"));
            pasted.text = "";
            pasted.paste();
            compare(pasted.text, data.shown ? "vertaald" : original);
        }

        function test_search_is_for_what_is_shown_data() { return test_copy_takes_what_is_shown_data(); }
        function test_search_is_for_what_is_shown(data) {
            openOverlay({ translateConfigured: true, textSearchEngines: textEngines });
            readScreen();
            mouseClick(overlay, 130, 110);
            var original = overlay.recognisedText;
            overlay._setTarget("nl");
            answer(take("translate"), { returnValue: true, translatedText: "vertaald", detectedSource: "en" });
            overlay._showTranslation(data.shown);
            overlay._primary();
            compare(root.launches[0].params.target, "https://duckduckgo.com/?q=" + (data.shown ? "vertaald" : original));
        }

        function test_a_translation_after_closing_is_dropped() {
            openOverlay();
            readScreen();
            mouseClick(overlay, 130, 110);
            overlay._translate(overlay.recognisedText);
            overlay.close();
            answer(take("translate"), { returnValue: true, translatedText: "te laat" });
            compare(overlay.phase, "idle");
        }

        function test_the_sheet_grows_with_its_text() {
            openOverlay();
            var many = [];
            for (var i = 0; i < 150; ++i)
                many.push(word("word", 10 + (i % 10) * 45, 100 + Math.floor(i / 10) * 25, 40));
            readScreen(many);
            var field = findChild(overlay, "circleSearchField"), view = field.parent.parent;
            var sheet = findChild(overlay, "circleSearchSheet");
            mouseClick(overlay, 20, 105);
            var small = sheet.height;
            overlay._selectWords(many.slice(0, 60).map(function (w, i) { return i; }));
            tryVerify(function () { return sheet.height > small; });
            wait(50);
            compare(view.height, field.height, "all of it is in view");
            verify(!findChild(overlay, "circleSearchScrollBar").visible);
            overlay._selectWords(many.concat(many).map(function (w, i) { return i % many.length; }));
            wait(50);
            verify(sheet.height < overlay.height && view.height < field.height);
            verify(findChild(overlay, "circleSearchScrollBar").visible);
            var actions = findChild(overlay, "circleSearchPrimary");
            verify(actions.mapToItem(sheet, 0, actions.height).y <= sheet.height, "the buttons are on it");
            // and it is clear of the keyboard
            tapSheet();
            verify(overlay.editing);
            overlay.keyboardTop = overlay.height * 0.55;
            wait(50);
            verify(sheet.height < overlay.keyboardTop);
            verify(actions.mapToItem(sheet, 0, actions.height).y <= sheet.height);
            verify(view.contentY > 0, "the cursor is in view");
            overlay.keyboardTop = 0;
        }

        function test_the_sheet_goes_aside_for_the_box() {
            openOverlay();
            readScreen();
            stroke(90, 100, 160, 125);
            var before = overlay.recognisedText, sheet = findChild(overlay, "circleSearchSheet");
            verify(before !== "");
            wait(250);
            var tall = sheet.height;
            // Also on a word, which is not selected then
            mouseClick(overlay, 50, 150);
            verify(overlay.minimized);
            compare(overlay.recognisedText, before);
            verify(sheet.height < tall);
            compare(findChild(overlay, "circleSearchBar").text, before);
            // It stays aside while the box is changed, and follows it
            var corner = Qt.point(overlay.box.x + overlay.box.width, overlay.box.y + overlay.box.height);
            mousePress(overlay, corner.x, corner.y);
            mouseMove(overlay, 250, 140);
            mouseMove(overlay, 300, 150);
            mouseRelease(overlay, 300, 150);
            verify(overlay.minimized);
            verify(overlay.recognisedText.length > before.length);
            compare(findChild(overlay, "circleSearchBar").text, overlay.recognisedText);
            // and a tap brings it back, as it is
            wait(250);
            mouseClick(sheet, 30, -10); // a little beside it will do
            verify(!overlay.minimized && !overlay.editing);
            compare(findChild(overlay, "circleSearchField").text, overlay.recognisedText);
            // something else circled has the whole sheet
            overlay.minimized = true;
            stroke(40, 145, 60, 170);
            verify(!overlay.minimized);
        }

        function test_search_asks_what_for_data() {
            return [{ tag: "text" }, { tag: "image" }];
        }
        function test_search_asks_what_for(data) {
            openOverlay({ imageSearchEngines: imageEngines, textSearchEngines: textEngines });
            readScreen();
            stroke(90, 100, 300, 125);
            wait(250);
            var text = overlay.recognisedText;
            verify(text !== "");
            var button = findChild(overlay, "circleSearchPrimary");
            compare(button.label, "Search ▾");
            mouseClick(button);
            verify(overlay.searchPickerOpen);
            compare(root.launches.length, 0);
            overlay.back();
            verify(!overlay.searchPickerOpen);
            compare(overlay.phase, "result");
            mouseClick(button);
            mouseClick(findChild(overlay, "circleSearchFor_" + data.tag));
            verify(!overlay.searchPickerOpen);
            if (data.tag === "text") {
                compare(root.launches[0].params.target, "https://duckduckgo.com/?q=" + encodeURIComponent(text));
            } else {
                compare(take("imageSearch").args.terms, "");
                compare(root.launches.length, 0);
            }
        }
        function test_a_tapped_word_as_a_picture() {
            openOverlay({ imageSearchEngines: imageEngines });
            readScreen();
            mouseClick(overlay, 130, 110);
            verify(!overlay.hasBox);
            compare(findChild(overlay, "circleSearchPrimary").label, "Search ▾");
            var word = overlay.words[overlay.selectedWords[0]];
            overlay._searchFor("image");
            var rect = take("imageSearch").args.rect;
            verify(rect.x < word.x && rect.y < word.y, JSON.stringify(rect));
            verify(rect.x + rect.w > word.x + word.w && rect.y + rect.h > word.y + word.h, JSON.stringify(rect));
            verify(rect.w < word.w + 100 && rect.h < word.h + 100, JSON.stringify(rect));
        }
        function test_the_buttons_fill_the_row() {
            openOverlay({ imageSearchEngines: imageEngines, translateConfigured: true });
            readScreen();
            mouseClick(overlay, 130, 110);
            wait(250);
            var search = findChild(overlay, "circleSearchPrimary");
            var copy = findChild(overlay, "circleSearchCopy");
            var translate = findChild(overlay, "circleSearchTranslate");
            var row = search.parent;
            compare(copy.y, search.y);
            compare(translate.y, search.y);
            compare(search.x, 0);
            fuzzyCompare(copy.x - search.x - search.width, row.spacing, 0.5);
            fuzzyCompare(translate.x - copy.x - copy.width, row.spacing, 0.5);
            fuzzyCompare(translate.x + translate.width, row.width, 3);
        }
        function test_search_does_not_ask_without_an_image_search() {
            openOverlay({ textSearchEngines: textEngines });
            readScreen();
            stroke(90, 100, 300, 125);
            wait(250);
            var button = findChild(overlay, "circleSearchPrimary");
            compare(button.label, "Search");
            mouseClick(button);
            compare(root.launches.length, 1);
        }

        function test_image_search_is_for_pictures() {
            openOverlay({ imageSearchEngines: imageEngines });
            readScreen();
            stroke(90, 100, 300, 125);
            verify(overlay.hasBox && overlay.recognisedText !== "");
            verify(!findChild(overlay, "circleSearchImage").visible);
            stroke(100, 300, 300, 450);
            answer(take("recognizeText"), { words: [] });
            verify(findChild(overlay, "circleSearchImage").visible);
        }

        function test_locking_closes_it() {
            openOverlay();
            readScreen();
            overlay.screenLocked = true;
            compare(overlay.phase, "idle");
            verify(take("discardFrame"), "the frame is dropped");
            overlay.open();
            compare(overlay.phase, "idle");
        }

        function test_an_answer_for_an_earlier_opening_is_ignored() {
            openOverlay();
            var late = take("recognizeText");
            overlay.close();
            openOverlay();
            answer(late, { words: screenWords });
            verify(!overlay.screenRead);
        }
    }
}
