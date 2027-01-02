import QtQuick 2.12
import QtTest 1.0

import "../qml/CircleSearch"
import "../qml/CircleSearch/WordSelection.js" as WordSelection
import "../qml/CircleSearch/LanguageGuess.js" as LanguageGuess
import "../qml/CircleSearch/CodeLink.js" as CodeLink
import "../qml/CircleSearch/PhoneNumber.js" as PhoneNumber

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

        //! What is circled is for its text: stroke() goes on to Select Text
        property bool forText: false

        // To pick text, as after Select Text
        function openOverlay(status) {
            openForPictures(status);
            overlay.textMode = true;
            forText = true;
        }

        function openForPictures(status) {
            root.calls = [];
            root.launches = [];
            overlay.open();
            tryCompare(overlay, "phase", "selecting");
            answer(take("getStatus"), status || { imageSearchEngines: [{ id: "google", name: "Google Lens" }] });
        }

        function readScreen(words) { answer(take("recognizeText"), { words: words || screenWords }); }

        function stroke(x1, y1, x2, y2) {
            swipe(x1, y1, x2, y2);
            if (forText)
                overlay._selectText();
        }

        function swipe(x1, y1, x2, y2) {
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
            forText = false;
            overlay.screenLocked = false;
            if (overlay.phase !== "idle")
                overlay.close();
        }

        // --- pictures first -------------------------------------------------

        function button(name) { return findChild(overlay, name); }
        // Once the sheet is in place
        function press(name) { wait(250); verify(button(name).visible, name + " is there"); mouseClick(button(name)); }

        function test_what_is_circled_is_a_picture_first() {
            openForPictures();
            readScreen();
            stroke(30, 95, 230, 125);
            compare(overlay.phase, "result", "at once");
            verify(overlay.pictureOnly && overlay.hasBox);
            compare(overlay.selectedWords.length, 0);
            compare(overlay.recognisedText, "");
            compare(button("circleSearchMessage").text, "Search for this image?");
            verify(button("circleSearchImage").visible);
            verify(!button("circleSearchCopy").visible);
            verify(!take("imageSearch"), "nothing is sent by itself");

            press("circleSearchSelectText");
            compare(overlay.phase, "result");
            compare(overlay.recognisedText, "Call me now", "the text in the box");
            verify(!overlay.pictureOnly);
            verify(!button("circleSearchSelectText").visible);
            verify(button("circleSearchCopy").visible);
        }

        function test_a_picture_need_not_wait_for_the_text() {
            openForPictures();
            stroke(30, 95, 230, 125);
            compare(overlay.phase, "result", "the screen was not read yet");
            press("circleSearchSelectText");
            compare(overlay.phase, "recognizing", "its text has to be");
            readScreen();
            compare(overlay.recognisedText, "Call me now");
        }

        function test_a_tapped_word_is_a_picture_of_its_text() {
            openForPictures();
            readScreen(screenWords.concat([word("Elsewhere", 40, 400, 120)]));
            mouseClick(overlay, 130, 110);
            verify(overlay.pictureOnly && overlay.hasBox);
            verify(overlay.box.x < 40 && overlay.box.x + overlay.box.width > 220, "all of both lines");
            verify(overlay.box.y < 100 && overlay.box.y + overlay.box.height > 160);
            verify(overlay.box.height < 120, "and nothing else");
            press("circleSearchSelectText");
            compare(overlay.recognisedText, "Call me now or later");
            // Another word, the sheet out of the way first
            mouseClick(overlay, 130, 110);
            mouseClick(overlay, 130, 110);
            compare(overlay.recognisedText, "me", "text stays what is picked");
        }

        function test_a_picture_without_text_says_so() {
            openForPictures();
            readScreen([]);
            mouseClick(overlay, 240, 300);
            verify(overlay.pictureOnly);
            press("circleSearchSelectText");
            answer(take("recognizeText"), { words: [] });
            compare(overlay.phase, "result", "still there to search for");
            verify(overlay.pictureOnly);
            compare(button("circleSearchMessage").text, "No text found here. Search for this image?");
            verify(!button("circleSearchSelectText").visible, "not offered again");
            drag("circleSearchCorner3", 400, 420);
            verify(button("circleSearchSelectText").visible, "but it is for another box");
        }

        function test_a_tap_beside_a_picture_is_done_with_it() {
            openForPictures();
            readScreen();
            stroke(100, 300, 300, 400);
            mouseClick(overlay, 50, 200);
            verify(overlay.minimized);
            mouseClick(overlay, 200, 350);
            verify(!overlay.minimized && overlay.hasBox, "in the box: the sheet is back");
            mouseClick(overlay, 50, 200);
            mouseClick(overlay, 50, 200);
            compare(overlay.phase, "selecting");
            verify(!overlay.hasBox);
        }

        function test_after_deselecting_it_is_pictures_again() {
            openForPictures();
            readScreen();
            stroke(30, 95, 230, 125);
            press("circleSearchSelectText");
            verify(overlay.textMode);
            mouseClick(overlay, 300, 300);
            mouseClick(overlay, 300, 300);
            compare(overlay.phase, "selecting");
            stroke(30, 95, 230, 125);
            verify(overlay.pictureOnly);
        }

        function test_another_box_is_a_picture_again() {
            openForPictures();
            readScreen();
            stroke(30, 95, 230, 125);
            press("circleSearchSelectText");
            compare(overlay.recognisedText, "Call me now");
            drag("circleSearchCorner3", 230, 170);
            verify(overlay.textMode, "the same box, only larger");
            compare(overlay.recognisedText, "Call me now or later");

            stroke(290, 60, 30, 125); // not from a corner of that one
            compare(overlay.phase, "result");
            verify(overlay.pictureOnly && !overlay.textMode);
            compare(overlay.selectedWords.length, 0);
            compare(overlay.recognisedText, "");
            verify(button("circleSearchImage").visible);
            press("circleSearchSelectText");
            compare(overlay.recognisedText, "Call me now", "and its text when asked for");
        }

        function test_without_a_picture_search_it_is_the_text() {
            openForPictures({});
            readScreen();
            stroke(30, 95, 230, 125);
            compare(overlay.recognisedText, "Call me now");
        }

        function test_identifying_is_by_itself_only_without_text() {
            openForPictures({ visionConfigured: true });
            readScreen();
            stroke(30, 95, 230, 125);
            verify(!take("visualSearch"), "there is text in it");
            verify(button("circleSearchSelectText").visible);
            stroke(100, 300, 300, 400);
            answer(take("visualSearch"), { label: "A cat" });
            compare(overlay.recognisedText, "A cat");
            compare(button("circleSearchField").text, "A cat");
        }

        // --- QR codes -------------------------------------------------------

        readonly property var qrBox: ({ x: 160, y: 300, w: 160, h: 160 })

        function test_a_code_shows_its_link_by_itself() {
            openForPictures();
            var asked = take("readCodes");
            verify(asked.args.rect === undefined, "all of the screen");
            answer(asked, { codes: [{ text: "https://www.example.de/a/rather/long/address?with=more", box: qrBox }] });
            var link = button("circleSearchCode0");
            verify(link && link.visible, "before anything was tapped or read");
            compare(button("circleSearchCodeLabel0").text, "example.de/a/rather/long/ad…");
            fuzzyCompare(link.x + link.width / 2, 240 , 1);
            fuzzyCompare(link.y + link.height / 2, 380, 1);
            mouseClick(link);
            compare(root.launches[0].id, "org.webosports.app.atlas");
            compare(root.launches[0].params.target, "https://www.example.de/a/rather/long/address?with=more", "all of it");
            compare(overlay.phase, "idle");
        }

        // The end of the site's name says whose it is, so that is what stays
        function test_a_small_code_does_not_cut_the_end_of_the_site() {
            openForPictures();
            var small = { x: 160, y: 300, w: 90, h: 90 };
            answer(take("readCodes"), { codes: [{ text: "https://bank.com.evil.example/login", box: small },
                                                { text: "https://a.de/a/rather/long/address", box: small }] });
            var label = button("circleSearchCodeLabel0");
            verify(label.truncated);
            compare(label.text, "bank.com.evil.example");
            compare(label.elide, Text.ElideLeft);
            label = button("circleSearchCodeLabel1");
            verify(label.truncated);
            compare(label.text, "a.de/a/rather/long/address");
            compare(label.elide, Text.ElideRight, "there is room for the site");
        }

        function test_a_link_at_the_edge_stays_on_the_screen() {
            openForPictures();
            answer(take("readCodes"), { codes: [{ text: "https://example.com/abcdefghijklmnop", box: { x: 0, y: 0, w: 40, h: 40 } }] });
            var link = button("circleSearchCode0");
            verify(link.x >= 0 && link.y >= 0 && link.x + link.width <= overlay.width);
        }

        function test_a_tapped_code_has_a_box_around_it() {
            openForPictures();
            answer(take("readCodes"), { codes: [{ text: "https://example.com", box: qrBox }] });
            readScreen([]);
            mouseClick(overlay, 170, 450);
            verify(overlay.pictureOnly);
            verify(overlay.box.x < 160 && overlay.box.x > 140 && overlay.box.width < 190);
            verify(button("circleSearchCode0").visible, "with its link");
            verify(!take("readCodes"), "which is known");
        }

        function test_a_small_code_is_found_by_circling_it() {
            openForPictures();
            answer(take("readCodes"), { codes: [] });
            readScreen([]);
            stroke(150, 290, 330, 470);
            var closer = take("readCodes");
            verify(closer.args.rect.x === 150 && closer.args.rect.w === 180, "only there");
            answer(closer, { codes: [{ text: "https://example.com", box: qrBox }] });
            verify(button("circleSearchCode0").visible);
            // The same again is not a second one
            overlay._addCodes([{ text: "https://example.com", box: qrBox }]);
            compare(overlay.codes.length, 1);
        }

        function test_a_code_that_is_no_link_is_shown() {
            openForPictures();
            answer(take("readCodes"), { codes: [{ text: "Table 12, by the window on the left", box: qrBox }] });
            readScreen([]);
            mouseClick(button("circleSearchCode0"));
            compare(root.launches.length, 0);
            compare(overlay.phase, "result");
            compare(overlay.recognisedText, "Table 12, by the window on the left");
            verify(button("circleSearchCopy").visible);
        }

        function test_codes_of_an_earlier_opening_are_dropped() {
            openForPictures();
            var late = take("readCodes");
            overlay.close();
            openForPictures();
            answer(late, { codes: [{ text: "https://example.com", box: qrBox }] });
            compare(overlay.codes.length, 0);
        }

        function test_a_service_that_reads_no_codes_is_no_error() {
            openForPictures();
            take("readCodes").failed({ payload: "{}" });
            compare(overlay.phase, "selecting");
            compare(overlay.codes.length, 0);
        }

        function test_what_a_code_is_data() {
            return [
                { tag: "site", text: "https://example.com/", kind: "link", label: "example.com", target: "https://example.com/" },
                { tag: "capitals", text: "HTTPS://EXAMPLE.COM/A", kind: "link", label: "example.com/A", target: "HTTPS://EXAMPLE.COM/A" },
                { tag: "no scheme", text: "www.example.com/a", kind: "link", label: "example.com/a", target: "http://www.example.com/a" },
                { tag: "user name", text: "https://bank.com@evil.example/", kind: "link", label: "evil.example" },
                { tag: "backslash", text: "https://evil.example\\@bank.com", kind: "link", label: "evil.example\\@bank.com" },
                { tag: "long site", text: "https://www.bank.com.login.account.evil.example/x", kind: "link", label: "….login.account.evil.example" },
                { tag: "query", text: "https://a.de?x=1", kind: "link", label: "a.de?x=1" },
                { tag: "phone", text: "tel:+49 30 123", kind: "phone", label: "+49 30 123", target: "+4930123" },
                { tag: "wifi", text: "WIFI:T:WPA;S:My\\;Net;P:secret;;", kind: "text", label: "Wi-Fi: My;Net" },
                { tag: "script", text: "javascript:alert(1)", kind: "text", label: "javascript:alert(1)" },
                { tag: "file", text: "file:///etc/passwd", kind: "text", label: "file:///etc/passwd" }
            ];
        }
        function test_what_a_code_is(row) {
            var what = CodeLink.describe(row.text);
            compare(what.kind, row.kind);
            compare(what.label, row.label);
            verify(what.label.length <= 28);
            if (row.target)
                compare(what.target, row.target);
        }

        function test_a_phone_number_has_a_call_button_beside_it() {
            openForPictures();
            readScreen([word("Shop", 40, 100, 60), word("(555)", 40, 140, 60), word("123-4567", 110, 140, 100),
                        word("until", 40, 180, 50), word("01-01-2027", 100, 180, 120)]);
            compare(overlay.phones.length, 1);
            var call = button("circleSearchCode0");
            verify(call && call.visible, "before anything was tapped");
            compare(button("circleSearchCodeLabel0").text, "Call");
            verify(call.x > 210 && call.y < 150 && call.y + call.height > 150, "after the number, not on it");
            mouseClick(call, call.openWidth / 2);
            compare(root.launches[0].id, "org.webosports.app.phone");
            compare(root.launches[0].params.target, "tel:5551234567");
            compare(overlay.phase, "idle");
        }

        function test_a_phone_number_can_be_sent_a_text() {
            openForPictures();
            readScreen([word("+4930123456", 40, 140, 130)]);
            var call = button("circleSearchCode0");
            mouseClick(call, call.width - 5);
            compare(root.launches.length, 1);
            compare(root.launches[0].id, "org.webosports.app.messaging");
            compare(root.launches[0].params.target, "sms:+4930123456");
            compare(overlay.phase, "idle");
        }

        function test_a_link_has_no_text_button() {
            openForPictures();
            answer(take("readCodes"), { codes: [{ text: "https://example.com", box: qrBox }] });
            verify(!button("circleSearchCodeText0").visible);
            var link = button("circleSearchCode0");
            mouseClick(link, link.width - 5);
            compare(root.launches[0].id, "org.webosports.app.atlas");
        }

        function test_the_sheet_sends_a_text_to_a_selected_number() {
            openOverlay();
            readScreen(screenWords.concat([word("+4930123456", 40, 240, 130)]));
            mouseClick(overlay, 130, 110);
            verify(!button("circleSearchText").visible, "not for words");
            overlay.close();
            openOverlay();
            readScreen([word("+4930123456", 40, 140, 130)]);
            mouseClick(overlay, 100, 150);
            press("circleSearchText");
            compare(root.launches[0].id, "org.webosports.app.messaging");
            compare(root.launches[0].params.target, "sms:+4930123456");
        }

        function test_a_call_button_covers_no_text() {
            openForPictures();
            readScreen([word("+4930123456", 200, 140, 130), word("open", 340, 140, 60)]);
            var call = button("circleSearchCode0");
            verify(call.x + call.width < 200, "before it");
            overlay.close();
            openForPictures();
            readScreen([word("Anna", 130, 140, 60), word("+4930123456", 200, 140, 130), word("open", 340, 140, 60)]);
            call = button("circleSearchCode0");
            verify(call.y >= 160 && call.x < 330 && call.x + call.width > 200, "below it");
        }

        function test_no_call_button_on_selected_text() {
            openForPictures();
            readScreen([word("+4930123456", 200, 140, 130)]);
            verify(button("circleSearchCode0"));
            overlay.textMode = true;
            compare(overlay.phones.length, 0);
            overlay.close();
            openForPictures();
            compare(overlay.phones.length, 0, "none of an earlier opening");
        }

        function test_what_is_a_phone_number_data() {
            return [
                { text: "555-123-4567", target: "5551234567" }, { text: "(555) 234-5678", target: "5552345678" },
                { text: "1-800-555-0199", target: "18005550199" }, { text: "555.234.5678.", target: "5552345678" },
                { text: "Call 5551234567 now", target: "5551234567" }, { text: "Phone: 555-1234", target: "5551234" },
                { text: "+44 (0)20 7946 0958", target: "+442079460958" }, { text: "+31 6 12345678", target: "+31612345678" },
                { text: "0612345678", target: "0612345678" }, { text: "030/123456-78", target: "03012345678" },
                { text: "01 23 45 67 89", target: "0123456789" }, { text: "0031 20 1234567", target: "0031201234567" },
                { text: "Tel.: 020 - 123 45 67", target: "0201234567" },
                { text: "01-01-2027 09" }, { text: "2027-01-01 10 11" }, { text: "12/31/2026" }, { text: "9:38 AM" },
                { text: "192.168.100.200" }, { text: "Order 1234567890" }, { text: "$1,234,567.89" }, { text: "0.123456789" },
                { text: "4111 1111 1111 1111" }, { text: "#0123456789" }, { text: "1080 1500 1620" }, { text: "AB0123456789" },
                { text: "0000000000" }, { text: "978-3-16-148410-0" }, { text: "2024 2025 2026" }
            ].map(function (row) { row.tag = row.text; return row; });
        }
        function test_what_is_a_phone_number(row) {
            var found = PhoneNumber.find(row.text + " ");
            compare(found.length, row.target ? 1 : 0);
            if (row.target)
                compare(found[0].target, row.target);
        }

        function test_scrolling_the_text_is_not_tapping_it() {
            openOverlay();
            var many = [];
            for (var i = 0; i < 300; ++i)
                many.push(word("word", 10 + (i % 10) * 45, 60 + Math.floor(i / 10) * 23, 40));
            readScreen(many);
            mouseClick(findChild(overlay, "circleSearchSelectAll"));
            compare(overlay.selectedWords.length, 300);
            var field = findChild(overlay, "circleSearchField"), view = field.parent.parent;
            tryVerify(function () { return view.interactive; });
            wait(250);
            compare(view.contentY, 0, "from its beginning");
            var x = view.width / 2, y = view.height - 20;
            mousePress(view, x, y);
            verify(!overlay.editing, "not on the press");
            for (var step = 1; step <= 10; ++step)
                mouseMove(view, x, y - step * 12, 10);
            mouseRelease(view, x, y - 120);
            verify(view.contentY > 0, "scrolled");
            verify(!overlay.editing, "no keyboard for a scroll");
            tryVerify(function () { return !view.moving; });
            // Along the edge of the box, which does not scroll
            mousePress(view, x, view.height + 5);
            mouseMove(view, x, view.height - 60, 10);
            mouseRelease(view, x, view.height - 60);
            verify(!overlay.editing);
            // In the middle: the scroll can have gone to the end of the text,
            // and the last line stops short of the middle of the box
            mouseClick(view, x, view.height / 2);
            verify(overlay.editing, "a tap is to type");
            verify(field.cursorPosition > 0 && field.cursorPosition < field.length, "where it was tapped");
            overlay.back();
        }

        function test_select_all() {
            openOverlay();
            var all = findChild(overlay, "circleSearchSelectAll");
            verify(all.visible, "before the screen was read");
            mouseClick(all);
            compare(overlay.phase, "recognizing");
            readScreen([word("11:24", 200, 5, 60)].concat(screenWords));
            compare(overlay.phase, "result");
            compare(overlay.recognisedText, "11:24 Call me now or later");
            verify(overlay.hasBox, "with a box");
            compare(overlay.box, Qt.rect(0, 0, 480, 770), "around all but the gesture area");
            verify(!all.visible, "something is selected");
            overlay.close();
        }

        function test_select_all_of_a_picture() {
            openOverlay();
            readScreen([]);
            mouseClick(findChild(overlay, "circleSearchSelectAll"));
            answer(take("recognizeText"), { words: [] });
            compare(overlay.phase, "result");
            verify(overlay.pictureOnly && overlay.hasBox);
            overlay.close();
        }

        // A word as the service has it in text that is turned
        function turnedWord(text, x, y, w, angle) {
            var middle = WordSelection.turn(x + w / 2, y + 10, angle);
            var corners = [[x, y], [x + w, y], [x, y + 20], [x + w, y + 20]].map(function (c) { return WordSelection.turn(c[0], c[1], angle); });
            var xs = corners.map(function (c) { return c.x; }), ys = corners.map(function (c) { return c.y; });
            var left = Math.min.apply(null, xs), top = Math.min.apply(null, ys);
            return { text: text, confidence: 95, angle: angle, turned: { x: x, y: y, w: w, h: 20 }, middle: middle,
                     box: { x: left, y: top, w: Math.max.apply(null, xs) - left, h: Math.max.apply(null, ys) - top } };
        }

        function test_turned_text_data() {
            return [{ tag: "30", angle: 30 }, { tag: "-45", angle: -45 }, { tag: "90", angle: 90 },
                    { tag: "upside down", angle: 180 }];
        }
        function test_turned_text(data) {
            // Two lines around the middle of the screen, however they are turned
            var c = WordSelection.turn(240, 330, -data.angle);
            var some = [["Call", -90, -25, 60], ["me", -20, -25, 40], ["now", 30, -25, 60], ["or", -90, 5, 30], ["later", -50, 5, 70]]
                .map(function (w) { return turnedWord(w[0], c.x + w[1], c.y + w[2], w[3], data.angle); });
            openOverlay();
            readScreen(some.concat([word("11:24", 200, 5, 60)]));
            mouseClick(overlay, some[1].middle.x, some[1].middle.y);
            compare(overlay.recognisedText, "me", "tapped where it is");
            var bar = findChild(overlay, "circleSearchHighlight0");
            compare(bar.rotation, data.angle);
            var middle = bar.mapToItem(overlay, bar.width / 2, bar.height / 2);
            fuzzyCompare(middle.x, some[1].middle.x, 1.5);
            fuzzyCompare(middle.y, some[1].middle.y, 1.5);
            var to = WordSelection.turn(c.x + 5, c.y + 43, data.angle);
            drag("circleSearchTextEnd", to.x, to.y);
            compare(overlay.recognisedText, "me now or later", "along its lines");
            overlay.close();
        }

        function openOver(state) {
            overlay.frontWindow = { appId: "a.camera", windowProperties: { "LuneOS_clearView": state } };
            root.launches = [];
            root.shadeWhenCaptured = -1;
            overlay.open();
        }

        function test_the_camera_hides_its_controls_first() {
            openOver("ready");
            compare(root.launches.length, 1);
            compare(root.launches[0].id, "a.camera");
            compare(root.launches[0].params["palm-command"], "clear-view");
            compare(root.shadeWhenCaptured, -1, "not captured with the controls");
            overlay.open();
            compare(root.launches.length, 1, "asked once");
            overlay.frontWindow = { appId: "a.camera", windowProperties: { "LuneOS_clearView": "clear" } };
            verify(root.shadeWhenCaptured >= 0, "captured without them");
            tryCompare(overlay, "phase", "selecting");
            overlay.close();
            overlay.frontWindow = null;
        }

        function test_a_camera_that_does_not_answer_is_not_waited_for() {
            openOver("ready");
            tryVerify(function () { return root.shadeWhenCaptured >= 0; }, 1500);
            overlay.close();
            overlay.frontWindow = null;
        }

        function test_closed_while_waiting_captures_nothing() {
            openOver("ready");
            overlay.back();
            wait(900);
            compare(root.shadeWhenCaptured, -1);
            compare(overlay.phase, "idle");
            overlay.frontWindow = null;
        }

        function test_another_application_is_not_asked() {
            openOver("");
            compare(root.launches.length, 0);
            verify(root.shadeWhenCaptured >= 0, "captured at once");
            overlay.close();
            overlay.frontWindow = null;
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
            openForPictures({ imageSearchEngines: imageEngines });
            answer(take("getPreferences"), { circleSearchImageEngine: data.engine });
            readScreen();
            stroke(100, 300, 300, 450);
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

        // _readBox() would put back the words in the box as it was drawn, and
        // drop what was typed or translated
        function test_a_corner_that_is_only_touched_reads_nothing_again() {
            openOverlay({ translateConfigured: true });
            readScreen();
            stroke(35, 95, 155, 125);
            var drawn = overlay.recognisedText;
            drag("circleSearchTextEnd", 115, 162);
            var extended = overlay.recognisedText;
            verify(extended !== drawn, "the text's end was moved: " + drawn + " / " + extended);
            overlay._setTarget("nl");
            answer(take("translate"), { translatedText: "vertaald", detectedSource: "en" });
            var before = overlay.box;
            var corner = findChild(overlay, "circleSearchCorner0");
            verify(corner.visible);
            var at = corner.mapToItem(overlay, corner.width / 2, corner.height / 2);
            mousePress(overlay, at.x, at.y);
            mouseMove(overlay, at.x + 1, at.y + 1);
            mouseRelease(overlay, at.x + 1, at.y + 1);
            compare(overlay.recognisedText, extended);
            compare(overlay.translation, "vertaald");
            verify(overlay.translatedShown);
            compare(overlay.box, before);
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
            swipe(150, 785, 300, 785); // forward: nothing
            compare(overlay.phase, data.tag);
            swipe(300, 785, 150, 785);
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
            // and it goes on from there, as a picture again
            mouseClick(overlay, 130, 110);
            compare(overlay.phase, "result");
            verify(overlay.pictureOnly);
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

        // A translation of nothing has no way back to the original
        function test_an_empty_translation_says_so_data() {
            return [{ tag: "empty", reply: { translatedText: "" } }, { tag: "blank", reply: { translatedText: " \n" } },
                    { tag: "missing", reply: { } }];
        }
        function test_an_empty_translation_says_so(data) {
            openOverlay({ translateConfigured: true });
            readScreen();
            mouseClick(overlay, 130, 110);
            var original = overlay.recognisedText;
            overlay._setTarget("nl");
            answer(take("translate"), data.reply);
            compare(overlay.phase, "error");
            compare(overlay.statusText, "Couldn't translate that.");
            verify(!overlay.translatedShown && !overlay.translating);
            compare(overlay.displayText, original);
        }

        // It came back as a black screen with a sheet, over the application
        function test_an_answer_after_closing_is_dropped_data() {
            return [
                { tag: "identified", method: "visualSearch", fails: false },
                { tag: "identify failed", method: "visualSearch", fails: true },
                { tag: "closer look failed", method: "recognizeText", fails: true },
                { tag: "image search failed", method: "imageSearch", fails: true },
                { tag: "identified, locked", method: "visualSearch", fails: false, lock: true }
            ];
        }
        function test_an_answer_after_closing_is_dropped(data) {
            openForPictures({ visionConfigured: data.method === "visualSearch",
                              imageSearchEngines: [{ id: "google", name: "Google Lens" }] });
            readScreen();
            stroke(100, 300, 300, 450);
            if (data.method === "recognizeText")
                overlay._selectText();
            if (data.method === "imageSearch")
                overlay._imageSearch();
            compare(overlay.phase, "recognizing");
            var late = take(data.method);
            verify(late, data.method + " was asked");
            if (data.lock)
                overlay.screenLocked = true;
            else
                overlay.close();
            if (data.fails)
                late.failed({ payload: "{}" });
            else
                answer(late, { label: "a cat" });
            compare(overlay.phase, "idle");
            compare(overlay.recognisedText, "");
        }

        function test_identifying_a_picture() {
            openForPictures({ visionConfigured: true });
            readScreen();
            stroke(100, 300, 300, 450);
            answer(take("visualSearch"), { label: "a cat" });
            compare(overlay.phase, "result");
            compare(overlay.recognisedText, "a cat");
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

        function test_the_hint_goes_by_itself() {
            openOverlay();
            var hint = findChild(overlay, "circleSearchHint");
            verify(hint.visible);
            wait(1000);
            compare(hint.opacity, 1, "there is time to read it");
            tryVerify(function () { return !hint.visible; }, 2500);
            compare(overlay.phase, "selecting");
        }

        // Where things are on screen once they have stopped moving
        function settle() { wait(400); }
        function bottomOf(item) { return item.mapToItem(overlay, 0, item.height).y; }

        function test_the_sheet_is_at_the_bottom_and_the_selection_above_it_data() {
            return [{ tag: "at the top", y: 100, moves: false }, { tag: "in the middle", y: 400, moves: false },
                    { tag: "at the bottom", y: 720, moves: true }];
        }
        function test_the_sheet_is_at_the_bottom_and_the_selection_above_it(row) {
            openOverlay({ translateConfigured: true });
            readScreen([word("Hello", 100, row.y, 80)]);
            mouseClick(overlay, 130, row.y + 10);
            settle();
            compare(overlay.recognisedText, "Hello");
            var sheet = findChild(overlay, "circleSearchSheet"), scene = findChild(overlay, "circleSearchScene");
            compare(bottomOf(sheet), gestureStrip.y);
            compare(scene.y < 0, row.moves);
            var bar = findChild(overlay, "circleSearchGestureBar");
            verify(bar.visible);
            compare(bar.mapToItem(overlay, 0, 0).y, gestureStrip.y, "the gesture bar stays");
            compare(bottomOf(bar), overlay.height);
            compare(bottomOf(findChild(overlay, "circleSearchFrame")), gestureStrip.y);
            verify(bottomOf(findChild(overlay, "circleSearchTextEnd")) <= sheet.y, "its handle is not under the sheet");
            verify(findChild(overlay, "circleSearchHighlight0").mapToItem(overlay, 0, 0).y >= 0);

            // The same word again, where it is now, and then none
            overlay.minimized = true;
            settle();
            compare(bottomOf(sheet), gestureStrip.y);
            var at = findChild(overlay, "circleSearchHighlight0").mapToItem(overlay, 20, 10);
            mouseClick(overlay, at.x, at.y);
            compare(overlay.recognisedText, "Hello");
            verify(!overlay.minimized);
            overlay._deselect();
            tryCompare(scene, "y", 0);
        }

        function test_a_tall_box_keeps_its_top_in_view() {
            openOverlay();
            readScreen([word("Hello", 100, 60, 80), word("there", 100, 700, 80)]);
            stroke(30, 50, 400, 750);
            settle();
            var top = findChild(overlay, "circleSearchCorner0").mapToItem(overlay, 0, 0).y;
            verify(top >= 0 && top < 60, top);
        }

        function test_nothing_moves_under_a_finger() {
            openOverlay();
            readScreen([word("one", 100, 300, 60), word("two", 100, 720, 60)]);
            mouseClick(overlay, 120, 310);
            settle();
            var scene = findChild(overlay, "circleSearchScene");
            compare(scene.y, 0);
            var handle = findChild(overlay, "circleSearchTextEnd");
            var from = handle.mapToItem(overlay, handle.width / 2, handle.height / 2);
            mousePress(overlay, from.x, from.y);
            mouseMove(overlay, 150, 600);
            mouseMove(overlay, 155, 755);
            compare(overlay.recognisedText, "one two");
            settle();
            compare(scene.y, 0);
            mouseRelease(overlay, 155, 755);
            settle();
            verify(scene.y < 0);
            verify(bottomOf(handle) <= findChild(overlay, "circleSearchSheet").y);
        }

        function test_the_next_picture_is_where_the_screen_is() {
            openOverlay();
            readScreen([word("Hello", 100, 720, 80)]);
            mouseClick(overlay, 130, 730);
            settle();
            verify(overlay.pan > 0);
            overlay.close();
            compare(overlay.pan, 0);
        }

        function test_the_lists_open_from_their_buttons_data() {
            return [{ tag: "language", button: "circleSearchTranslate", list: "circleSearchLanguages" },
                    { tag: "search", button: "circleSearchPrimary", list: "circleSearchPicker" }];
        }
        function test_the_lists_open_from_their_buttons(row) {
            openOverlay({ translateConfigured: true, imageSearchEngines: [{ id: "google", name: "Google Lens" }] });
            readScreen();
            mouseClick(overlay, 130, 110);
            settle();
            var button = findChild(overlay, row.button);
            mouseClick(button);
            settle();
            var panel = findChild(overlay, row.list + "Panel");
            verify(panel.visible);
            var at = panel.mapToItem(overlay, 0, 0), from = button.mapToItem(overlay, 0, 0);
            verify(at.y >= 0 && at.x >= 0 && at.x + panel.width <= overlay.width);
            verify(Math.abs(at.y + panel.height - from.y) < 10, "right above the button");
            if (row.tag === "language")
                fuzzyCompare(at.x + panel.width, from.x + button.width, 1);
            else
                fuzzyCompare(at.x, from.x, 1);
            mouseClick(overlay, 10, 10);
            verify(!panel.visible);
            compare(overlay.phase, "result");
            verify(!overlay.minimized, "the tap was for the list only");
        }

        function test_the_languages_scroll_and_none_is_marked() {
            openOverlay({ translateConfigured: true });
            readScreen();
            mouseClick(overlay, 130, 110);
            overlay.targetLang = "nl";
            overlay.langPickerOpen = true;
            settle();
            var list = findChild(overlay, "circleSearchLanguagesList");
            var bar = findChild(overlay, "circleSearchLanguagesScrollBar");
            verify(bar.visible && bar.height < list.height);
            var before = bar.y;
            for (var i = 0; i < 6; i++)
                verify(Qt.colorEqual(list.itemAtIndex(i).color, "transparent"));
            compare(list.contentY, 0);
            var names = list.model.map(function (l) { return l.name; });
            compare(names, names.slice().sort());
            list.positionViewAtEnd();
            verify(bar.y > before);
            overlay.langPickerOpen = false;
        }

        function test_the_texts_own_language_is_not_offered() {
            openOverlay({ translateConfigured: true });
            readScreen([word("Das", 40, 100, 40), word("ist", 90, 100, 40), word("nicht", 140, 100, 50), word("Bonjour", 40, 400, 80)]);
            var list = findChild(overlay, "circleSearchLanguagesList");
            var offered = function () { return list.model.map(function (l) { return l.code; }); };
            stroke(35, 110, 200, 111);
            compare(overlay.recognisedText, "Das ist nicht");
            verify(offered().indexOf("de") < 0);
            verify(offered().indexOf("en") >= 0);

            // Not clear from one word, until the translation says it
            overlay.minimized = true;
            mouseClick(overlay, 70, 410);
            compare(overlay.recognisedText, "Bonjour");
            compare(offered().length, overlay.languages.length);
            overlay._setTarget("en");
            answer(take("translate"), { translatedText: "Hello", detectedSource: "fr" });
            verify(offered().indexOf("fr") < 0);
            compare(offered().length, overlay.languages.length - 1);
            verify(!take("setPreferences"));
        }

        function test_a_word_alone_is_looked_up_in_the_screens_language() {
            var page = [word("Search", 40, 60, 60), word("with", 110, 60, 40), word("the", 160, 60, 30), word("text", 200, 60, 40),
                        word("or", 250, 60, 20), word("Images", 40, 200, 80), word("Bonjour", 40, 400, 80)];
            openOverlay({ translateConfigured: true });
            readScreen(page);
            compare(overlay.screenLang, "en");
            var list = findChild(overlay, "circleSearchLanguagesList");
            var english = function () { return list.model.some(function (l) { return l.code === "en"; }); };
            mouseClick(overlay, 70, 210);
            compare(overlay.recognisedText, "Images");
            verify(english());
            wait(200);
            var asked = take("knownWords");
            verify(asked);
            compare(asked.args.text, "Images");
            compare(asked.args.language, "en");
            answer(asked, { known: true });
            verify(!english());

            // Not one of its words, and an answer that comes too late
            overlay.minimized = true;
            mouseClick(overlay, 70, 410);
            compare(overlay.recognisedText, "Bonjour");
            verify(english());
            answer(asked, { known: true });
            verify(english());
            wait(200);
            asked = take("knownWords");
            compare(asked.args.text, "Bonjour");
            answer(asked, { known: false });
            verify(english());
        }

        function test_guessing_the_language_data() {
            return [
                { tag: "en", text: "Tap and hold the button to open the settings of this app." },
                { tag: "es", text: "Mantén pulsado el botón para abrir los ajustes de la aplicación." },
                { tag: "fr", text: "Appuyez sur le bouton pour ouvrir les paramètres de cette application." },
                { tag: "de", text: "Halten Sie die Taste gedrückt, um die Einstellungen der App zu öffnen." },
                { tag: "it", text: "Tieni premuto il pulsante per aprire le impostazioni della applicazione." },
                { tag: "pt", text: "Mantenha o botão premido para abrir as definições da aplicação e não o solte." },
                { tag: "nl", text: "Houd de knop ingedrukt om de instellingen van het toestel te openen." },
                { tag: "pl", text: "Naciśnij i przytrzymaj przycisk, aby otworzyć ustawienia tej aplikacji." },
                { tag: "tr", text: "Uygulamanın ayarlarını açmak için bu düğmeye basılı tutun." },
                { tag: "sv", text: "Håll ned knappen för att öppna inställningarna och välj det språk som du vill ha." },
                { tag: "da", text: "Hold knappen nede for at åbne indstillingerne, og vælg hvad du vil have efter det." },
                { tag: "no", text: "Hold inne knappen for å åpne innstillingene, og velg hva du vil ha etter det." },
                { tag: "fi", text: "Pidä painiketta painettuna, jos haluat avata asetukset, ja valitse kun se on auki." },
                { tag: "cs", text: "Podržte tlačítko a otevřete nastavení, které je pro tuto aplikaci." },
                { tag: "id", text: "Tekan dan tahan tombol ini untuk membuka setelan yang ada di aplikasi." },
                { tag: "vi", text: "Nhấn và giữ nút này để mở phần cài đặt của ứng dụng." },
                { tag: "el", text: "Πατήστε το κουμπί" }, { tag: "ru", text: "Нажмите и удерживайте эту кнопку, чтобы открыть" },
                { tag: "uk", text: "Натисніть і утримуйте кнопку" }, { tag: "ar", text: "اضغط على الزر" },
                { tag: "hi", text: "सेटिंग खोलने के लिए बटन को दबाएं" }, { tag: "th", text: "กดปุ่มค้างไว้" },
                { tag: "zh", text: "按住按钮打开设置" }, { tag: "ja", text: "ボタンを長押しして設定を開く" }, { tag: "ko", text: "버튼을 길게 누르세요" },
                // Not clear
                { tag: "a name", text: "Alan", code: "" }, { tag: "nothing", text: "", code: "" },
                { tag: "a place", text: "Los Angeles", code: "" }, { tag: "numbers", text: "12:45 +31 20 555 0100", code: "" },
                { tag: "a word", text: "Settings", code: "" }, { tag: "a link", text: "https://the.of.and.example/is/it", code: "" },
                { tag: "two characters", text: "東京", code: "" }
            ];
        }
        function test_guessing_the_language(row) {
            compare(LanguageGuess.guess(row.text), row.code === undefined ? row.tag : row.code);
        }
    }
}
