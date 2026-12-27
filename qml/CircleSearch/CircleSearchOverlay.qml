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

import QtQuick 2.12
import LunaNext.Common 0.1
import LuneOS.Service 1.0
import LuneOS.System 1.0

import "../Utils"
import "WordSelection.js" as WordSelection

/*!
 * Circle Search overlay: freeze the screen, let the user circle a region, OCR
 * the circled crop through com.webos.service.circlesearch and offer actions on
 * the recognised text (copy, translate, web search, open a link, dial a
 * number). Modal over a frozen copy of whatever was on screen; closing drops
 * straight back to it.
 *
 * Text is picked by circling it, stroking over it or tapping a word, and then
 * adjusted with the two handles at its ends; the box a stroke leaves has
 * handles at its corners. The box can be searched for as a picture as well,
 * which sends that part of the screen to the service's image search: only for
 * a tap on its button. Stage-2
 * capture still goes through a temporary file because ScreenShooter has no
 * in-process pixel return yet; the service is told to delete that file the
 * instant it has read it (recognizeText deleteAfter), so the frozen frame does
 * not linger. An in-process capture path is the proper fix and is tracked in
 * the spec.
 */
Item {
    id: overlay

    //! CardsArea's ScreenShooter. capture(path) writes the composited screen to
    //! path and returns it (empty on failure, e.g. secured content).
    property var screenShooter: null

    //! CardsArea's virtual gesture area (the strip along the bottom edge). The
    //! result sheet is kept clear of it so its buttons never sit on the gesture
    //! handle and the back-swipe that dismisses the overlay stays reachable.
    property Item gestureArea: null

    //! Full path of the frozen frame, as ScreenShooter.capture() returns it.
    //! capture() takes a PLAIN file name (no directory) and always writes into
    //! its own directory (/media/internal/screencaptures), handing back the
    //! full path, so we keep what it gives rather than choosing a path.
    //! Transient: the service unlinks it the instant it has read it
    //! (recognizeText deleteAfter).
    property string framePath: ""
    //! The screen is frozen, and what is drawn over it no longer gets in the picture
    readonly property bool captured: phase !== "idle" && phase !== "capturing"

    //! The box in captured-image pixels: what a picture search sends
    readonly property var selectionRect: hasBox ? _imageRect(box) : null

    //! What talks to the services and starts apps; tests put their own here
    property var service: ocrService
    property var launcher: appLauncher

    //! The screen is locked. The frozen frame shows what was open before, so
    //! the overlay goes away with it.
    property bool screenLocked: false
    onScreenLockedChanged: if (screenLocked && phase !== "idle") close()

    //! The words read so far, in captured-image pixels, and the indexes of the
    //! selected ones (WordSelection)
    property var words: []
    property var selectedWords: []
    //! False until the whole screen has been read, just after it is frozen
    property bool screenRead: false
    //! What to do then for a tap or a stroke made before that, a function
    property var whenRead: null
    //! Counts the openings, to know an answer that was meant for an earlier one
    property int session: 0

    //! The box around what was circled, in overlay pixels: as it was drawn,
    //! and grown from there to take in all of the selected words
    property bool hasBox: false
    property rect drawnBox: Qt.rect(0, 0, 0, 0)
    property rect box: drawnBox

    //! Whether the backend can search for a picture (imageSearch)
    property bool imageSearchAvailable: false
    //! With which of its engines: the circleSearchImageEngine preference, set
    //! in Settings. Empty is the backend's own default.
    property string imageEngine: ""
    //! The backend's engines, { id, name, takesTerms }, its default first
    property var imageEngines: []
    readonly property bool imageTakesTerms: {
        var engine = imageEngines.filter(function (e) { return e.id === overlay.imageEngine; })[0] || imageEngines[0];
        return !!engine && engine.takesTerms === true;
    }
    //! The result is a picture without text: the field is for words to go with it
    property bool pictureOnly: false
    //! Words the user typed, or changed, to go with the picture
    property string imageTerms: ""
    //! The user is typing in the sheet. CardsArea brings the keyboard above
    //! the overlay for it.
    readonly property bool editing: field.activeFocus
    //! Done typing: the shell is to give the keyboard focus back
    signal focusReleased()
    onEditingChanged: {
        if (fieldKeyboard.item)
            fieldKeyboard.item.active = editing;
        if (!editing)
            focusReleased();
    }
    //! The compositor, whose input method types in the field
    property var compositorInstance: null
    //! Where the on-screen keyboard starts, or 0 while there is none
    property real keyboardTop: 0
    //! The backend's search engines for text, { id, name, url }, its default
    //! first, and the circleSearchTextEngine preference, as for the images
    property var textEngines: []
    property string textEngine: ""
    //! The sheet is at the top, clear of a selection in the lower half
    property bool sheetOnTop: false
    //! The sheet is a bar of one line, out of the way of the selection's
    //! handles. It stays so while they are dragged, until it is tapped or
    //! something else is selected.
    property bool minimized: false

    readonly property real imageScaleX: frozen.sourceSize.width > 0 && width > 0 ? frozen.sourceSize.width / width : 1
    readonly property real imageScaleY: frozen.sourceSize.height > 0 && height > 0 ? frozen.sourceSize.height / height : 1

    // capturing -> selecting -> recognizing -> result | error
    property string phase: "idle"
    property string recognisedText: ""
    property string statusText: ""
    //! Whether the backend has a translation endpoint. The Translate action is
    //! offered only when it does, so it never fails for want of configuration.
    property bool translateConfigured: false
    //! Whether the backend has a visual-search (Vision) endpoint. The Identify
    //! action is offered only when it does.
    property bool visionConfigured: false
    //! True when the current result came from a visual identify rather than OCR,
    //! so the sheet can say "Looks like" instead of showing raw text.
    property bool isIdentify: false

    //! What the sheet shows: the recognised text, or its translation once the
    //! user translates. recognisedText is kept pristine so re-translating (into
    //! another language) and "Show original" always work from the source.
    property string displayText: ""
    property bool translatedShown: false
    //! The translation of recognisedText, while there is one: shown or gone
    //! back from to the original
    property string translation: ""
    onRecognisedTextChanged: translation = ""
    //! What Search and Copy are for: the one of the two that is in view
    readonly property string shownText: translatedShown ? translation : recognisedText
    property bool translating: false
    onPhaseChanged: if (phase !== "recognizing") translating = false

    //! Translation target language code. On open it is loaded from a saved
    //! preference (circleSearchTranslateLang, written by the picker and, before, by the
    //! Settings app) and, failing that, from the device language — so circled
    //! foreign text lands in the language the user reads, as Android's Circle to
    //! Search does. The picker saves the preference, so the choice persists
    //! across sessions and reboots.
    property string targetLang: "en"
    property bool langPickerOpen: false
    //! Search asks what for, the text or the picture, when it can be either
    property bool searchPickerOpen: false
    readonly property bool searchHasChoice: imageSearchAvailable && recognisedText !== ""

    //! Offered translation targets (code + display name). A curated common set,
    //! not Google's full list; the daemon accepts any code, so this can grow.
    readonly property var languages: [
        { "code": "en", "name": "English" },    { "code": "es", "name": "Spanish" },
        { "code": "fr", "name": "French" },     { "code": "de", "name": "German" },
        { "code": "it", "name": "Italian" },    { "code": "pt", "name": "Portuguese" },
        { "code": "nl", "name": "Dutch" },      { "code": "ru", "name": "Russian" },
        { "code": "pl", "name": "Polish" },     { "code": "tr", "name": "Turkish" },
        { "code": "sv", "name": "Swedish" },    { "code": "da", "name": "Danish" },
        { "code": "no", "name": "Norwegian" },  { "code": "fi", "name": "Finnish" },
        { "code": "el", "name": "Greek" },      { "code": "cs", "name": "Czech" },
        { "code": "uk", "name": "Ukrainian" },  { "code": "ar", "name": "Arabic" },
        { "code": "hi", "name": "Hindi" },      { "code": "id", "name": "Indonesian" },
        { "code": "th", "name": "Thai" },       { "code": "vi", "name": "Vietnamese" },
        { "code": "zh", "name": "Chinese" },    { "code": "ja", "name": "Japanese" },
        { "code": "ko", "name": "Korean" }
    ]

    anchors.fill: parent
    visible: phase !== "idle"
    z: 100 // above the cards and the other shell overlays (NfcGlow etc. at z:11)

    // --- services -----------------------------------------------------------

    LunaService {
        id: ocrService
        name: "com.webos.surfacemanager.cardshell"
    }

    AppLauncher {
        id: appLauncher
        clientName: "com.webos.surfacemanager.cardshell"
    }

    LunaService {
        id: notificationService
        name: "com.webos.surfacemanager.cardshell"
    }

    // Hidden editor used only to put text on the clipboard.
    TextEdit {
        id: clipHelper
        visible: false
    }

    // --- public entry point -------------------------------------------------

    function open() {
        if (overlay.screenLocked)
            return;
        if (!overlay.screenShooter) {
            console.warn("CircleSearch: no ScreenShooter, cannot invoke");
            return;
        }
        overlay.recognisedText = "";
        overlay.displayText = "";
        overlay.translatedShown = false;
        overlay.langPickerOpen = false;
        overlay.searchPickerOpen = false;
        overlay.statusText = "";
        overlay.isIdentify = false;
        overlay.words = [];
        overlay.selectedWords = [];
        overlay.screenRead = false;
        overlay.whenRead = null;
        overlay.hasBox = false;
        overlay.sheetOnTop = false;
        overlay.minimized = false;
        overlay.session++;
        strokeCanvas.reset();
        overlay.phase = "capturing";

        // Learn what the backend can do, to decide which actions to offer by the
        // time the result sheet appears (Translate, Identify).
        overlay.service.call("luna://com.webos.service.circlesearch/getStatus", "{}",
            function (message) {
                try {
                    var s = JSON.parse(message.payload);
                    overlay.translateConfigured = !!s.translateConfigured;
                    overlay.visionConfigured = !!s.visionConfigured;
                    overlay.imageSearchAvailable = !!s.imageSearchEngines && s.imageSearchEngines.length > 0;
                    overlay.imageEngines = s.imageSearchEngines || [];
                    overlay.textEngines = s.textSearchEngines || [];
                } catch (e) {
                    overlay.translateConfigured = false;
                    overlay.visionConfigured = false;
                    overlay.imageSearchAvailable = false;
                }
            },
            function (message) {
                overlay.translateConfigured = false;
                overlay.visionConfigured = false;
                overlay.imageSearchAvailable = false;
            });

        // Load the translate target: the saved preference if the user has ever
        // picked one, else the device language (Settings > Language). Best-
        // effort — if the read fails we keep the current target.
        overlay.service.call("luna://com.palm.systemservice/getPreferences",
            "{\"keys\":[\"locale\",\"circleSearchTranslateLang\",\"circleSearchImageEngine\",\"circleSearchTextEngine\"]}",
            function (message) {
                try {
                    var r = JSON.parse(message.payload);
                    overlay.imageEngine = String(r.circleSearchImageEngine || "");
                    overlay.textEngine = String(r.circleSearchTextEngine || "");
                    if (r.circleSearchTranslateLang)
                        overlay.targetLang = String(r.circleSearchTranslateLang).toLowerCase();
                    else if (r.locale && r.locale.languageCode)
                        overlay.targetLang = String(r.locale.languageCode).toLowerCase();
                } catch (e) { }
            },
            function (message) { });

        // capture() is synchronous and takes a PLAIN file name (no path): it
        // always writes into its own directory and returns the full path it
        // chose, or an empty string on failure. A fresh name each time avoids
        // its O_EXCL clash with a frame a previous run has not yet deleted.
        // Not compressed: a PNG of a photo, such as the wallpaper, takes a phone
        // seconds, and the shell stands still meanwhile.
        var name = "circlesearch-frame-" + Date.now() + ".bmp";
        var path = overlay.screenShooter.capture(name);
        if (!path || path.length === 0) {
            overlay.statusText = "This screen can't be searched.";
            overlay.phase = "error";
            return;
        }
        overlay.framePath = path;
        // Cache-bust so a second invocation does not show the previous frame.
        frozen.source = "file://" + path + "?t=" + Date.now();
        overlay._readScreen();
    }

    function close() {
        overlay._stopEditing();
        overlay.searchPickerOpen = false;
        overlay.phase = "idle";
        frozen.source = "";
        strokeCanvas.reset();
        overlay.words = [];
        overlay.selectedWords = [];
        overlay.whenRead = null;
        overlay.hasBox = false;
        // The frozen frame is kept alive across OCR + Identify (deleteAfter is
        // false now), so drop it here when the overlay goes away.
        if (overlay.framePath && overlay.framePath.length > 0) {
            overlay.service.call("luna://com.webos.service.circlesearch/discardFrame",
                JSON.stringify({ "path": overlay.framePath }),
                function (message) { }, function (message) { });
            overlay.framePath = "";
        }
    }

    // --- frozen screen + dim ------------------------------------------------

    Image {
        id: frozen
        anchors.fill: parent
        fillMode: Image.Stretch
        cache: false
        asynchronous: false
        onStatusChanged: {
            if (status === Image.Ready && overlay.phase === "capturing")
                overlay.phase = "selecting";
            else if (status === Image.Error && overlay.phase === "capturing") {
                overlay.statusText = "Could not read the captured screen.";
                overlay.phase = "error";
            }
        }
    }

    Rectangle {
        objectName: "circleSearchShade"
        anchors.fill: parent
        color: "black"
        // None until the screen is captured, or it is in the picture
        opacity: !overlay.captured ? 0 : overlay.phase === "selecting" ? 0.35 : 0.45
        Behavior on opacity { NumberAnimation { duration: 150 } }
    }

    // Around the screen, to tell the frozen one from the live one whatever is
    // on it: a shade alone does not show on a dark screen.
    Rectangle {
        objectName: "circleSearchFrame"
        anchors.fill: parent
        visible: overlay.captured
        color: "transparent"
        border.width: Units.gu(0.4)
        border.color: "#4c8bf5"
    }

    // --- stroke capture -----------------------------------------------------

    Canvas {
        id: strokeCanvas
        anchors.fill: parent

        property var points: []
        property real minX: 0
        property real minY: 0
        property real maxX: 0
        property real maxY: 0
        property bool drawing: false

        function reset() {
            points = [];
            drawing = false;
            requestPaint();
        }

        function addPoint(x, y) {
            if (points.length === 0) {
                minX = maxX = x;
                minY = maxY = y;
            } else {
                minX = Math.min(minX, x); maxX = Math.max(maxX, x);
                minY = Math.min(minY, y); maxY = Math.max(maxY, y);
            }
            points.push(Qt.point(x, y));
            requestPaint();
        }

        onPaint: {
            var ctx = getContext("2d");
            ctx.clearRect(0, 0, width, height);
            if (points.length < 2)
                return;
            ctx.lineWidth = Units.gu(0.5);
            ctx.lineCap = "round";
            ctx.lineJoin = "round";
            ctx.strokeStyle = "#4c8bf5";
            ctx.globalAlpha = 0.9;
            ctx.beginPath();
            ctx.moveTo(points[0].x, points[0].y);
            for (let i = 1; i < points.length; i++)
                ctx.lineTo(points[i].x, points[i].y);
            ctx.stroke();
        }
    }

    // Circle, stroke over or tap: to select, and to select something else
    // while the sheet is up.
    MouseArea {
        id: strokeInput
        objectName: "circleSearchInput"
        anchors.fill: parent
        enabled: overlay.phase === "selecting" || overlay.phase === "result"
        preventStealing: true

        onPressed: (mouse) => { strokeCanvas.reset(); strokeCanvas.drawing = true; strokeCanvas.addPoint(mouse.x, mouse.y); }
        onPositionChanged: (mouse) => { if (strokeCanvas.drawing) strokeCanvas.addPoint(mouse.x, mouse.y); }
        onReleased: (mouse) => {
            if (!strokeCanvas.drawing)
                return;
            strokeCanvas.drawing = false;
            if (Math.max(strokeCanvas.maxX - strokeCanvas.minX, strokeCanvas.maxY - strokeCanvas.minY) < Units.gu(1.5)) {
                strokeCanvas.reset();
                overlay._tapped(mouse.x, mouse.y);
            } else {
                overlay._stroked();
            }
        }
        onCanceled: strokeCanvas.reset()
    }

    // --- the selection -------------------------------------------------------

    Repeater {
        model: overlay.phase === "result"
               ? WordSelection.highlights(overlay.words, overlay.selectedWords, Units.gu(0.3) * overlay.imageScaleX) : []
        delegate: Rectangle {
            objectName: "circleSearchHighlight" + index
            // Whole pixels, so that joined lines show no seam
            x: Math.round(modelData.left / overlay.imageScaleX)
            y: Math.round(modelData.top / overlay.imageScaleY)
            width: Math.round(modelData.right / overlay.imageScaleX) - x
            height: Math.round(modelData.bottom / overlay.imageScaleY) - y
            radius: modelData.joined ? 0 : Units.gu(0.3)
            // Thin enough for the text to stay readable under it
            color: "#664c8bf5"
        }
    }

    Rectangle {
        objectName: "circleSearchBox"
        visible: overlay.hasBox && overlay.phase === "result"
        x: overlay.box.x
        y: overlay.box.y
        width: overlay.box.width
        height: overlay.box.height
        color: "transparent"
        radius: Units.gu(1)
        border.width: Units.gu(0.2)
        border.color: "white"
    }

    //! A handle: a dot where the selection ends. handleInput moves them.
    component Handle: Rectangle {
        property point at: Qt.point(0, 0)
        width: Units.gu(1.6)
        height: width
        radius: width / 2
        x: at.x - width / 2
        y: at.y - height / 2
    }

    // The box's corners: 0 and 2 on the left, 0 and 1 at the top
    Repeater {
        id: corners
        model: 4
        delegate: Handle {
            objectName: "circleSearchCorner" + index
            readonly property bool onLeft: index % 2 === 0
            readonly property bool atTop: index < 2
            function move(x, y) { overlay._moveCorner(onLeft, atTop, x, y); }
            function drop() { overlay._readBox(); }
            visible: overlay.hasBox && overlay.phase === "result"
            at: Qt.point(overlay.box.x + (onLeft ? 0 : overlay.box.width),
                         overlay.box.y + (atTop ? 0 : overlay.box.height))
        }
    }

    // The text's ends, under the first and the last word
    Repeater {
        id: textEnds
        model: 2
        delegate: Handle {
            objectName: index === 0 ? "circleSearchTextStart" : "circleSearchTextEnd"
            readonly property bool atStart: index === 0
            readonly property var word: overlay.selectedWords.length === 0 ? null
                : overlay.words[overlay.selectedWords[atStart ? 0 : overlay.selectedWords.length - 1]] || null
            // The word is above the handle, which is under the finger
            function move(x, y) { overlay._moveTextEnd(atStart, x, y - Units.gu(1.5)); }
            function drop() { }
            visible: !!word && overlay.phase === "result"
            color: "#4c8bf5"
            width: Units.gu(2)
            at: word ? Qt.point((word.x + (atStart ? 0 : word.w)) / overlay.imageScaleX,
                                (word.y + word.h) / overlay.imageScaleY + Units.gu(1))
                     : Qt.point(0, 0)
        }
    }

    // Takes hold of the handle nearest to the finger: a text's end is often
    // right by a corner of the box. A press away from them is strokeInput's.
    MouseArea {
        id: handleInput
        anchors.fill: parent
        enabled: overlay.phase === "result"
        preventStealing: true

        property var handle: null
        // How far from the handle's middle it was taken hold of
        property real offX: 0
        property real offY: 0

        onPressed: (mouse) => {
            var nearest = null, distance = Units.gu(2.5);
            for (var i = 0; i < corners.count + textEnds.count; ++i) {
                var item = i < corners.count ? corners.itemAt(i) : textEnds.itemAt(i - corners.count);
                var away = item && item.visible ? Math.hypot(mouse.x - item.at.x, mouse.y - item.at.y) : Infinity;
                if (away < distance) {
                    nearest = item;
                    distance = away;
                }
            }
            handle = nearest;
            mouse.accepted = !!nearest;
            if (nearest) {
                offX = mouse.x - nearest.at.x;
                offY = mouse.y - nearest.at.y;
            }
        }
        onPositionChanged: (mouse) => { if (handle) handle.move(mouse.x - offX, mouse.y - offY); }
        onReleased: {
            var dropped = handle;
            handle = null;
            if (dropped)
                dropped.drop();
        }
        onCanceled: handle = null
    }

    // --- hint while selecting ----------------------------------------------

    // On a dark label of its own, to be readable over anything
    Rectangle {
        objectName: "circleSearchHint"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: Units.gu(4)
        visible: overlay.phase === "selecting" && strokeCanvas.points.length === 0
        width: hintText.width + Units.gu(4)
        height: hintText.height + Units.gu(2)
        radius: height / 2
        color: "#f0202020"

        Text {
            id: hintText
            anchors.centerIn: parent
            text: "Circle or tap anything to search"
            color: "white"
            font.pixelSize: Units.gu(2.2)
        }
    }

    // --- recognition --------------------------------------------------------

    // The whole screen, as soon as it is frozen: a tap then finds its word at
    // once, and the text handles can go past what was circled.
    function _readScreen() {
        var session = overlay.session;
        overlay.service.call("luna://com.webos.service.circlesearch/recognizeText",
            JSON.stringify({ "path": overlay.framePath, "deleteAfter": false }),
            function (message) {
                if (session !== overlay.session || overlay.phase === "idle")
                    return;
                var r = {};
                try { r = JSON.parse(message.payload); } catch (e) { }
                overlay._screenWasRead(WordSelection.fromReply(r.words));
            },
            function (message) {
                if (session === overlay.session && overlay.phase !== "idle")
                    overlay._screenWasRead([]);
            });
    }

    // The service answers in order, so this comes before any closer look.
    function _screenWasRead(words) {
        overlay.words = words;
        overlay.screenRead = true;
        if (overlay.whenRead) {
            var then = overlay.whenRead;
            overlay.whenRead = null;
            overlay.phase = "selecting";
            then();
        }
    }

    function _tapped(x, y) {
        // The first tap beside the sheet only puts it aside, on a word too:
        // with a page of text there is hardly anywhere else to tap
        if (overlay.phase === "result" && !overlay.minimized) {
            overlay.minimized = true;
            return;
        }
        overlay.minimized = false;
        if (!overlay.screenRead) {
            overlay.whenRead = function () { overlay._tapped(x, y); };
            overlay.phase = "recognizing";
            return;
        }
        if (overlay._selectWordAt(x, y))
            return;
        if (overlay.phase === "result") {
            // Beside the selection and the sheet: done with it
            overlay._deselect();
            return;
        }

        // Nothing read there: a closer look at that line of the screen, which
        // can bring out what was missed among the rest.
        var line = overlay._linesAround(y, y, Units.gu(4));
        overlay.phase = "recognizing";
        var session = overlay.session;
        var looked = function (message) {
            if (session !== overlay.session || overlay.phase !== "recognizing")
                return;
            var r = {};
            try { r = JSON.parse(message.payload); } catch (e) { }
            overlay._addWords(WordSelection.fromReply(r.words, line));
            overlay.phase = "selecting";
            if (!overlay._selectWordAt(x, y))
                overlay._tappedNoWord(x, y);
        };
        overlay.service.call("luna://com.webos.service.circlesearch/recognizeText",
            JSON.stringify({ "path": overlay.framePath, "rect": line, "deleteAfter": false }), looked, looked);
    }

    // The full width of the screen from top to bottom and margin around that,
    // in captured-image pixels
    function _linesAround(top, bottom, margin) {
        top = Math.max(0, top - margin);
        return overlay._imageRect(Qt.rect(0, top, overlay.width, Math.min(overlay.height, bottom + margin) - top));
    }

    function _selectWordAt(x, y) {
        var word = WordSelection.indexAt(overlay.words, x * overlay.imageScaleX, y * overlay.imageScaleY,
                                         Units.gu(1) * overlay.imageScaleX);
        if (word < 0)
            return false;
        overlay.hasBox = false;
        overlay._placeSheet(y);
        overlay._selectWords([word]);
        overlay.phase = "result";
        return true;
    }

    // Words of a closer look, where there were none. What is selected are
    // indexes, which this moves.
    function _addWords(words) {
        if (words.length === 0)
            return;
        overlay.selectedWords = [];
        overlay.words = WordSelection.add(overlay.words, words);
    }

    function _tappedNoWord(x, y) {
        if (overlay.imageSearchAvailable || overlay.visionConfigured) {
            // Not a word, so a picture: a box to adjust around it, clear of
            // the words nearby
            var size = Math.min(overlay.width, overlay.height) * 0.35;
            overlay._setBox(x - size / 2, y - size / 2, x + size / 2, y + size / 2);
            var clear = WordSelection.without(overlay.words, overlay._imageRect(overlay.drawnBox),
                                              x * overlay.imageScaleX, y * overlay.imageScaleY);
            overlay._setBox(clear.x / overlay.imageScaleX, clear.y / overlay.imageScaleY,
                            (clear.x + clear.w) / overlay.imageScaleX, (clear.y + clear.h) / overlay.imageScaleY);
            overlay._placeSheet(y);
            overlay._selectWords([]);
            overlay._noText();
        }
    }

    function _stroked() {
        overlay.minimized = false;
        // A stroke over a line of text has no height of its own
        var least = Units.gu(3);
        var growX = Math.max(0, least - (strokeCanvas.maxX - strokeCanvas.minX)) / 2;
        var growY = Math.max(0, least - (strokeCanvas.maxY - strokeCanvas.minY)) / 2;
        overlay._setBox(strokeCanvas.minX - growX, strokeCanvas.minY - growY,
                        strokeCanvas.maxX + growX, strokeCanvas.maxY + growY);
        overlay._readBox();
    }

    function _setBox(left, top, right, bottom) {
        left = Math.max(0, left);
        top = Math.max(0, top);
        overlay.drawnBox = Qt.rect(left, top, Math.min(overlay.width, right) - left, Math.min(overlay.height, bottom) - top);
        overlay.box = overlay.drawnBox;
        overlay.hasBox = true;
    }

    // A word counts as circled once its middle is, so the drawn box can cut
    // through it; and the text handles go past the box.
    function _growBox() {
        overlay.box = overlay._aroundWords(overlay.drawnBox.x, overlay.drawnBox.y,
                                           overlay.drawnBox.x + overlay.drawnBox.width,
                                           overlay.drawnBox.y + overlay.drawnBox.height);
    }

    // That area, grown to take in the selected words with a margin
    function _aroundWords(left, top, right, bottom) {
        var margin = Units.gu(0.8);
        overlay.selectedWords.forEach(function (index) {
            var word = overlay.words[index];
            left = Math.min(left, word.x / overlay.imageScaleX - margin);
            top = Math.min(top, word.y / overlay.imageScaleY - margin);
            right = Math.max(right, (word.x + word.w) / overlay.imageScaleX + margin);
            bottom = Math.max(bottom, (word.y + word.h) / overlay.imageScaleY + margin);
        });
        left = Math.max(0, left);
        top = Math.max(0, top);
        return Qt.rect(left, top, Math.min(overlay.width, right) - left, Math.min(overlay.height, bottom) - top);
    }

    // Overlay (item) pixels -> captured-image pixels.
    function _imageRect(area) {
        return {
            "x": Math.round(area.x * overlay.imageScaleX),
            "y": Math.round(area.y * overlay.imageScaleY),
            "w": Math.round(area.width * overlay.imageScaleX),
            "h": Math.round(area.height * overlay.imageScaleY)
        };
    }

    function _moveCorner(onLeft, atTop, x, y) {
        var least = Units.gu(3);
        var left = overlay.box.x, top = overlay.box.y;
        var right = left + overlay.box.width, bottom = top + overlay.box.height;
        if (onLeft) left = Math.min(x, right - least); else right = Math.max(x, left + least);
        if (atTop) top = Math.min(y, bottom - least); else bottom = Math.max(y, top + least);
        overlay._setBox(left, top, right, bottom);
    }

    function _moveTextEnd(atStart, x, y) {
        var word = WordSelection.nearest(overlay.words, x * overlay.imageScaleX, y * overlay.imageScaleY);
        if (word < 0 || overlay.selectedWords.length === 0)
            return;
        var first = overlay.selectedWords[0];
        var last = overlay.selectedWords[overlay.selectedWords.length - 1];
        // Not past the other end: the handles keep their places
        overlay._selectWords(atStart ? WordSelection.range(Math.min(word, last), last)
                                     : WordSelection.range(first, Math.max(word, first)));
    }

    function _selectWords(indexes) {
        overlay.selectedWords = indexes;
        overlay.recognisedText = WordSelection.textOf(overlay.words, indexes);
        overlay.displayText = overlay.recognisedText;
        overlay.translatedShown = false;
        overlay.isIdentify = false;
        overlay.pictureOnly = false;
        overlay.imageTerms = "";
        overlay._stopEditing();
        if (overlay.hasBox)
            overlay._growBox();
    }

    // As it was before anything was selected
    function _deselect() {
        overlay.hasBox = false;
        overlay._selectWords([]);
        overlay.phase = "selecting";
    }

    function _placeSheet(y) {
        overlay.sheetOnTop = y > overlay.height * 0.55;
    }

    // What is in the box: the words read there with the whole screen, which
    // comes out better than a cut-out does. A closer look only where it found
    // none.
    function _noText() {
        if (overlay.visionConfigured) {
            // If visual search is available, identify the image instead of
            // dead-ending (circle a photo -> "what is this").
            overlay._identify();
        } else if (overlay.imageSearchAvailable) {
            overlay.pictureOnly = true;
            overlay.displayText = "";
            overlay.phase = "result";
        } else {
            overlay.statusText = "No text found in that area.";
            overlay.phase = "error";
        }
    }

    function _readBox() {
        strokeCanvas.reset();
        if (!overlay.screenRead) {
            overlay.whenRead = overlay._readBox;
            overlay.phase = "recognizing";
            return;
        }
        // The frame is kept for Identify and the image search (deleteAfter is
        // false); close() drops it via discardFrame.
        var rect = overlay._imageRect(overlay.drawnBox);
        overlay._placeSheet(overlay.box.y + overlay.box.height / 2);
        overlay._selectWords(WordSelection.inRect(overlay.words, rect));
        if (overlay.selectedWords.length > 0) {
            overlay.phase = "result";
            return;
        }

        // A closer look, at all of those lines: the box can cut through words
        overlay.phase = "recognizing";
        var look = overlay._linesAround(overlay.drawnBox.y, overlay.drawnBox.y + overlay.drawnBox.height, Units.gu(1));
        var session = overlay.session;
        overlay.service.call("luna://com.webos.service.circlesearch/recognizeText",
            JSON.stringify({ "path": overlay.framePath, "rect": look, "deleteAfter": false }),
            function (message) {
                if (session !== overlay.session || overlay.phase !== "recognizing")
                    return;
                var r = JSON.parse(message.payload);
                if (!r.returnValue) {
                    overlay.statusText = r.errorText || "Couldn't read that.";
                    overlay.phase = "error";
                    return;
                }
                overlay._addWords(WordSelection.fromReply(r.words, look));
                overlay._selectWords(WordSelection.inRect(overlay.words, rect));
                if (overlay.selectedWords.length > 0) {
                    overlay.phase = "result";
                } else {
                    overlay._noText();
                }
            },
            function (message) {
                if (session !== overlay.session)
                    return;
                overlay.statusText = "Circle Search service is unavailable.";
                overlay.phase = "error";
            });
    }

    // Open the page the service makes for the image search: it sends the box
    // from the browser, which then shows the results. Only from its button:
    // the picture leaves the device.
    // Typed in the sheet's field
    function _edited(text) {
        overlay.imageTerms = text.trim();
        if (overlay.pictureOnly)
            return;
        overlay.displayText = text;
        overlay.recognisedText = text.trim();
    }

    function _stopEditing() {
        if (!overlay.editing)
            return;
        // While the field still has the focus: it takes in the word being typed
        if (fieldKeyboard.item)
            fieldKeyboard.item.active = false;
        field.focus = false;
    }

    function _tellKeyboard() {
        if (overlay.editing && fieldKeyboard.item)
            fieldKeyboard.item.update();
    }

    // The shell is not one of the clients the compositor offers the input
    // method to. Without this the field still takes a hardware keyboard.
    Loader {
        id: fieldKeyboard
        active: !!overlay.compositorInstance
        source: "FieldKeyboard.qml"
        onLoaded: {
            item.inputMethod = overlay.compositorInstance.inputMethod;
            item.field = field;
        }
    }
    Connections {
        target: fieldKeyboard.item
        function onLost() { overlay._stopEditing(); }
    }

    // Enter is the sheet's blue button
    function _entered() {
        overlay._stopEditing();
        if (overlay.pictureOnly)
            overlay._imageSearch();
        else if (overlay.recognisedText !== "")
            overlay._primary();
    }

    function _primary() {
        overlay._stopEditing();
        var url = overlay._firstUrl(overlay.shownText);
        var phone = overlay._firstPhone(overlay.shownText);
        if (url !== "") overlay._openUri(url);
        else if (phone !== "") overlay._dial(phone);
        else overlay._search(overlay.shownText);
    }

    //! What the Search button does: asks, or searches when there is one way only
    function _searchTapped() {
        overlay._stopEditing();
        if (overlay.searchHasChoice)
            overlay.searchPickerOpen = true;
        else
            overlay._search(overlay.shownText);
    }
    function _searchFor(kind) {
        overlay.searchPickerOpen = false;
        if (kind === "image")
            overlay._imageSearch();
        else
            overlay._search(overlay.shownText);
    }
    function _imageSearch() {
        // Words that were tapped have no box: what is around them, then
        var rect = overlay.selectionRect;
        if (!rect && overlay.selectedWords.length > 0)
            rect = overlay._imageRect(overlay._aroundWords(overlay.width, overlay.height, 0, 0));
        if (!overlay.framePath || !rect)
            return;
        overlay._stopEditing();
        overlay.phase = "recognizing";
        var session = overlay.session;
        overlay.service.call("luna://com.webos.service.circlesearch/imageSearch",
            JSON.stringify({ "path": overlay.framePath, "rect": rect, "deleteAfter": false,
                             "engine": overlay.imageEngine,
                             "terms": overlay.imageTakesTerms ? overlay.imageTerms : "" }),
            function (message) {
                if (session !== overlay.session || overlay.phase !== "recognizing")
                    return;
                var r = {};
                try { r = JSON.parse(message.payload); } catch (e) { }
                if (r.returnValue && r.url) {
                    overlay._openUri(r.url);
                    return;
                }
                overlay.statusText = r.errorText || "Couldn't search for that picture.";
                overlay.phase = "error";
            },
            function (message) {
                if (session !== overlay.session)
                    return;
                overlay.statusText = "Circle Search service is unavailable.";
                overlay.phase = "error";
            });
    }

    // Visual search: identify the circled region (a photo, an object, a logo)
    // via the Vision backend and present the best-guess label, which the Search
    // action then looks up — "circle anything -> what is it".
    function _identify() {
        if (!overlay.framePath || !overlay.selectionRect) {
            overlay.statusText = "Nothing to identify.";
            overlay.phase = "error";
            return;
        }
        overlay.phase = "recognizing";
        overlay.service.call("luna://com.webos.service.circlesearch/visualSearch",
            JSON.stringify({ "path": overlay.framePath, "rect": overlay.selectionRect,
                             "deleteAfter": false }),
            function (message) {
                var r = JSON.parse(message.payload);
                if (!r.returnValue) {
                    overlay.statusText = r.errorText || "Couldn't identify that.";
                    overlay.phase = "error";
                    return;
                }
                var label = (r.label || "").trim();
                if (label.length === 0) {
                    overlay.statusText = "Couldn't identify that.";
                    overlay.phase = "error";
                    return;
                }
                overlay.selectedWords = [];
                overlay.recognisedText = label;
                overlay.displayText = label;
                overlay.translatedShown = false;
                overlay.isIdentify = true;
                overlay.phase = "result";
            },
            function (message) {
                overlay.statusText = "Circle Search service is unavailable.";
                overlay.phase = "error";
            });
    }

    // --- actions ------------------------------------------------------------

    function _copy(text) {
        clipHelper.text = text;
        clipHelper.selectAll();
        clipHelper.copy();
        // That was the shell's own clipboard: this is the applications'
        if (overlay.compositorInstance && overlay.compositorInstance.copyToClipboard)
            overlay.compositorInstance.copyToClipboard(text);
        overlay._toast("Copied");
        overlay.close();
    }

    // Search with the engine picked for Circle Search in Settings, or the
    // backend's default one. Without any, or when that is to be Just Type's:
    // launch the user's default web search (the engine chosen in Just Type /
    // browser prefs, held by com.palm.universalsearch) rather than a hard-wired
    // one. Falls back to Google if that service cannot be reached.
    function _search(text) {
        var picked = overlay.textEngines.filter(function (engine) { return engine.id === overlay.textEngine; })[0]
                     || overlay.textEngines[0];
        if (picked && picked.url) {
            overlay._openSearchUrl(overlay._fillQuery(picked.url, text), text);
            return;
        }
        overlay.service.call("luna://com.palm.universalsearch/getUniversalSearchList", "{}",
            function (message) {
                var url = "";
                try {
                    var r = JSON.parse(message.payload);
                    var list = r.UniversalSearchList || [];
                    var chosen = null;
                    for (var i = 0; i < list.length; i++)
                        if (list[i].id === r.defaultSearchEngine) { chosen = list[i]; break; }
                    if (!chosen)
                        for (var j = 0; j < list.length; j++)
                            if (list[j].type === "web" && list[j].enabled && list[j].url) { chosen = list[j]; break; }
                    if (chosen && chosen.url)
                        url = overlay._fillQuery(chosen.url, text);
                } catch (e) { }
                overlay._openSearchUrl(url, text);
            },
            function (message) { overlay._openSearchUrl("", text); });
    }

    // Substitute the query into a search-engine URL template. webOS templates
    // use #{searchTerms}; tolerate {searchTerms} and {$query} as well.
    function _fillQuery(template, text) {
        var q = encodeURIComponent(text);
        return template.replace(/#\{searchTerms\}/g, q)
                       .replace(/\{searchTerms\}/g, q)
                       .replace(/\{\$query\}/g, q);
    }

    function _openSearchUrl(url, text) {
        if (!url || url.length === 0)
            url = "https://www.google.com/search?q=" + encodeURIComponent(text);
        overlay.launcher.launch("org.webosports.app.atlas", { "target": url });
        overlay.close();
    }

    function _openUri(uri) {
        overlay.launcher.launch("org.webosports.app.atlas", { "target": uri });
        overlay.close();
    }

    function _dial(number) {
        overlay.launcher.launch("org.webosports.app.phone", { "target": "tel:" + number });
        overlay.close();
    }

    // Always translates the pristine recognised text (never a prior
    // translation) into overlay.targetLang; source is auto-detected.
    function _translate(text) {
        var session = overlay.session;
        overlay.translating = true;
        overlay.phase = "recognizing";
        overlay.service.call("luna://com.webos.service.circlesearch/translate",
            JSON.stringify({ "text": text, "source": "auto", "target": overlay.targetLang }),
            function (message) {
                if (session !== overlay.session || !overlay.translating)
                    return;
                var r = JSON.parse(message.payload);
                if (!r.returnValue) {
                    overlay.statusText = r.errorText || "Couldn't translate that.";
                    overlay.phase = "error";
                    return;
                }
                overlay.translation = r.translatedText;
                overlay._showTranslation(true);
                overlay.phase = "result";
            },
            function (message) {
                if (session !== overlay.session || !overlay.translating)
                    return;
                overlay.statusText = "Translation service is unavailable.";
                overlay.phase = "error";
            });
    }

    function _showTranslation(shown) {
        overlay.translatedShown = shown;
        overlay.displayText = shown ? overlay.translation : overlay.recognisedText;
    }

    // Display name for a language code, falling back to the upper-cased code
    // for anything outside the curated list (e.g. an unusual device locale).
    function _langName(code) {
        for (var i = 0; i < overlay.languages.length; i++)
            if (overlay.languages[i].code === code)
                return overlay.languages[i].name;
        return code ? code.toUpperCase() : "";
    }

    // Picker chose a target: apply it, save it as a preference so it persists
    // across sessions and reboots, close the picker, and translate.
    function _setTarget(code) {
        overlay.targetLang = code;
        overlay.langPickerOpen = false;
        overlay.service.call("luna://com.palm.systemservice/setPreferences",
            JSON.stringify({ "circleSearchTranslateLang": code }),
            function (message) { }, function (message) { });
        overlay._translate(overlay.recognisedText);
    }

    function _toast(message) {
        notificationService.call("luna://com.webos.notification/createToast",
            JSON.stringify({ "sourceId": "com.webos.surfacemanager.cardshell", "message": message }),
            function () {}, function () {});
    }

    // First URL / phone number in the text, for a smarter primary action.
    function _firstUrl(t) {
        var m = t.match(/https?:\/\/[^\s]+/i);
        return m ? m[0] : "";
    }
    function _firstPhone(t) {
        var m = t.match(/[+]?[0-9][0-9 ()\-]{6,}[0-9]/);
        return m ? m[0].replace(/[\s()\-]/g, "") : "";
    }

    // --- busy / error / result sheet ---------------------------------------

    // Indeterminate activity: webOS shows a spinner (not a bare label) for a
    // wait it cannot estimate. Drawn from QtQuick primitives and turned by an
    // Animator, so it keeps spinning on the render thread regardless of what
    // the GUI thread is doing — the same approach as the platform BusyIndicator.
    Rectangle {
        anchors.centerIn: busy
        visible: busy.visible
        width: busy.width + Units.gu(5)
        height: busy.height + Units.gu(4)
        radius: Units.gu(2)
        color: "#f0202020"
    }

    Column {
        id: busy
        anchors.centerIn: parent
        spacing: Units.gu(1.5)
        visible: overlay.phase === "recognizing"

        Canvas {
            id: spinner
            width: Units.gu(5)
            height: Units.gu(5)
            anchors.horizontalCenter: parent.horizontalCenter
            onVisibleChanged: if (visible) requestPaint()
            onPaint: {
                var ctx = getContext("2d");
                ctx.clearRect(0, 0, width, height);
                var lw = Units.gu(0.5);
                var r = width / 2 - lw;
                var cx = width / 2;
                var cy = height / 2;
                ctx.lineWidth = lw;
                ctx.lineCap = "round";
                ctx.strokeStyle = "#40ffffff";     // faint full track
                ctx.beginPath();
                ctx.arc(cx, cy, r, 0, 2 * Math.PI);
                ctx.stroke();
                ctx.strokeStyle = "#4c8bf5";       // bright accent arc
                ctx.beginPath();
                ctx.arc(cx, cy, r, -Math.PI / 2, Math.PI);
                ctx.stroke();
            }
            RotationAnimator on rotation {
                running: overlay.phase === "recognizing"
                loops: Animation.Infinite
                from: 0; to: 360; duration: 800
            }
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: overlay.translating ? "Translating…" : "Searching…"
            color: "white"
            font.pixelSize: Units.gu(2.4)
        }
    }

    MouseArea {
        // A tap anywhere in the error state dismisses; with a result up,
        // strokeInput does that for a tap beside the selection.
        anchors.fill: parent
        enabled: overlay.phase === "error"
        onClicked: overlay.close()
    }

    MouseArea {
        // While capturing or searching, swallow touches so none leak through
        // to the frozen app underneath. Does nothing else.
        anchors.fill: parent
        enabled: overlay.phase === "capturing" || overlay.phase === "recognizing"
    }

    //! Action button. webOS colour semantics (HP TouchPad UI guidelines): the
    //! one prominent/primary action is drawn in the accent colour, used
    //! sparingly, while every other action takes the neutral default. Both
    //! carry an immediate pressed state, as every tappable webOS control must.
    component ActionButton: Rectangle {
        id: button
        property alias label: btnLabel.text
        property bool primary: false
        signal activated()
        //! As wide as its label needs, before its share of what is left of the row
        readonly property real ownWidth: btnLabel.implicitWidth + Units.gu(3)
        width: ownWidth + (parent && parent.share ? parent.share : 0)
        height: Units.gu(5)
        radius: Units.gu(0.8)
        color: primary ? (tap.pressed ? "#3367d6" : "#4c8bf5")
                       : (tap.pressed ? "#515153" : "#3a3a3c")
        Text {
            id: btnLabel
            anchors.centerIn: parent
            color: "white"
            font.pixelSize: Units.gu(1.9)
            font.bold: button.primary
        }
        MouseArea { id: tap; anchors.fill: parent; onClicked: button.activated() }
    }

    // Beside the sheet while typing in it: done with that, and only that
    MouseArea {
        anchors.fill: parent
        enabled: overlay.editing
        onClicked: overlay._stopEditing()
    }

    Rectangle {
        id: sheet
        objectName: "circleSearchSheet"
        anchors.left: parent.left
        anchors.right: parent.right
        readonly property bool compact: overlay.minimized && overlay.phase === "result"
        // Where it covers nothing of the box, if there is such a place
        readonly property bool compactOnTop: overlay.hasBox
            ? overlay.box.y + overlay.box.height > parent.height - gestureReserve - height && overlay.box.y > height
            : overlay.sheetOnTop
        height: compact ? Units.gu(6) : Math.min(maximumHeight, sheetColumn.implicitHeight + Units.gu(4))
        // As tall as its text needs, but some of the screen stays in view to
        // tap on, and it is clear of the keyboard
        readonly property real maximumHeight: !overlay.editing ? parent.height - gestureReserve - Units.gu(8)
                                              : overlay.keyboardTop > 0 ? overlay.keyboardTop - Units.gu(1) : parent.height * 0.5
        color: "#1e1e1e"
        radius: Units.gu(1.5)
        visible: overlay.phase === "result" || overlay.phase === "error"

        // The virtual gesture area owns the bottom strip of the screen. Reserve
        // its full depth (strip height plus any notch inset below it) so the
        // sheet rises to just above it rather than over it — taps on the buttons
        // are never read as gestures, and the back-swipe stays reachable.
        property real gestureReserve: overlay.gestureArea
            ? Math.max(0, overlay.height - overlay.gestureArea.y) : 0
        // At the top while typing, for the keyboard
        y: ((compact ? compactOnTop : overlay.sheetOnTop) || overlay.editing) && overlay.phase !== "error" ? (visible ? 0 : -height)
                                                           : visible ? parent.height - height - gestureReserve : parent.height
        Behavior on y { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

        // While actions are shown, swallow taps so a stray one does not dismiss
        // the sheet. In the error state there is nothing to act on, so let a tap
        // anywhere close it — as the back gesture and a tap outside already do.
        MouseArea {
            anchors.fill: parent
            // The bar is easy to miss, and beside it the selection goes
            anchors.topMargin: sheet.compact && !sheet.compactOnTop ? -Units.gu(2.5) : 0
            anchors.bottomMargin: sheet.compact && sheet.compactOnTop ? -Units.gu(2.5) : 0
            onClicked: {
                if (overlay.phase === "error") {
                    overlay.close();
                } else if (sheet.compact) {
                    overlay.minimized = false;
                } else if (sheet.editable) {
                    field.forceActiveFocus();
                    field.cursorPosition = field.length;
                }
            }
        }

        readonly property bool hasField: overlay.phase === "result" && (!overlay.pictureOnly || overlay.imageTakesTerms)
        // A translation is only to read, search for and copy
        readonly property bool editable: hasField && !overlay.translatedShown

        //! The height a part of the sheet takes, with the space before the next
        function below(part) { return part.visible ? part.height + sheetColumn.spacing : 0; }

        // Put aside: what it is about, to tap for the rest
        Text {
            objectName: "circleSearchBar"
            visible: sheet.compact
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.right: barArrow.left
            anchors.leftMargin: Units.gu(2)
            anchors.rightMargin: Units.gu(1)
            text: overlay.pictureOnly ? "Search for this image?" : overlay.displayText
            textFormat: Text.PlainText
            color: "white"
            elide: Text.ElideRight
            maximumLineCount: 1
            font.pixelSize: Units.gu(2)
        }
        Text {
            id: barArrow
            visible: sheet.compact
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: Units.gu(2)
            text: sheet.compactOnTop ? "▾" : "▴"
            color: "#aaaaaa"
            font.pixelSize: Units.gu(2)
        }

        Column {
            id: sheetColumn
            visible: !sheet.compact
            anchors.fill: parent
            anchors.margins: Units.gu(2)
            spacing: Units.gu(1.5)

            Text {
                id: looksLike
                width: parent.width
                visible: overlay.phase === "result" && overlay.isIdentify && !overlay.translatedShown
                text: "Looks like"
                color: "#aaaaaa"
                font.pixelSize: Units.gu(1.7)
            }

            Text {
                id: message
                objectName: "circleSearchMessage"
                width: parent.width
                visible: text !== ""
                text: overlay.phase === "error" ? overlay.statusText
                      : overlay.pictureOnly ? "Search for this image?" : ""
                color: "white"
                wrapMode: Text.Wrap
                maximumLineCount: 6
                elide: Text.ElideRight
                font.pixelSize: Units.gu(2)
            }

            // The text to search for, or words to go with the picture. A tap
            // anywhere on it, or on the sheet around it, is to change it.
            Rectangle {
                id: fieldFrame
                width: parent.width
                height: fieldView.height + Units.gu(2)
                visible: sheet.hasField
                radius: Units.gu(0.8)
                color: "#2c2c2e"
                border.width: overlay.editing ? Units.gu(0.2) : 0
                border.color: "#4c8bf5"

                Flickable {
                    id: fieldView
                    x: Units.gu(1)
                    y: Units.gu(1)
                    width: parent.width - Units.gu(2)
                    // What the rest of the sheet leaves for it; it scrolls beyond that
                    height: Math.min(contentHeight, Math.max(Units.gu(5), sheet.maximumHeight - Units.gu(6)
                                                                          - sheet.below(message) - sheet.below(looksLike)
                                                                          - sheet.below(toggle) - sheet.below(actions)))
                    onHeightChanged: if (field.activeFocus) show(field.cursorRectangle)
                    contentWidth: width
                    contentHeight: field.height
                    clip: true
                    interactive: contentHeight > height
                    boundsBehavior: Flickable.StopAtBounds

                    function show(cursor) {
                        if (cursor.y < contentY)
                            contentY = cursor.y;
                        else if (cursor.y + cursor.height > contentY + height)
                            contentY = cursor.y + cursor.height - height;
                    }

                    TextEdit {
                        id: field
                        objectName: "circleSearchField"
                        width: fieldView.width
                        // What is typed here goes to _edited(); this is what
                        // it is changed from
                        readonly property string given: overlay.pictureOnly ? overlay.imageTerms : overlay.displayText
                        onGivenChanged: {
                            if (activeFocus)
                                return;
                            text = given;
                            fieldView.contentY = 0;
                        }
                        readOnly: !sheet.editable
                        onTextChanged: {
                            if (!activeFocus)
                                return;
                            if (text.indexOf("\n") >= 0) {
                                // Enter, or pasted: one line either way
                                var entered = text.indexOf("\n") === text.length - 1;
                                text = text.replace(/\s*\n\s*/g, " ").trim();
                                cursorPosition = text.length;
                                if (entered)
                                    overlay._entered();
                                return;
                            }
                            overlay._edited(text);
                        }
                        Keys.onReturnPressed: overlay._entered()
                        Keys.onEnterPressed: overlay._entered()
                        onCursorRectangleChanged: fieldView.show(cursorRectangle)
                        onCursorPositionChanged: Qt.callLater(overlay._tellKeyboard)
                        onSelectedTextChanged: Qt.callLater(overlay._tellKeyboard)
                        color: "white"
                        selectionColor: "#4c8bf5"
                        wrapMode: TextEdit.Wrap
                        textFormat: TextEdit.PlainText
                        font.pixelSize: Units.gu(2)
                        activeFocusOnPress: sheet.editable
                    }
                }

                // There is more than is in view
                Rectangle {
                    objectName: "circleSearchScrollBar"
                    visible: fieldView.interactive
                    anchors.right: parent.right
                    anchors.rightMargin: Units.gu(0.3)
                    y: fieldView.y + fieldView.visibleArea.yPosition * fieldView.height
                    width: Units.gu(0.4)
                    height: fieldView.visibleArea.heightRatio * fieldView.height
                    radius: width / 2
                    color: "#8e8e93"
                }

                Text {
                    objectName: "circleSearchPlaceholder"
                    anchors.fill: fieldView
                    visible: field.text === "" && !field.inputMethodComposing
                    text: overlay.pictureOnly ? "Add search terms" : "Type to search"
                    color: "#8e8e93"
                    font.pixelSize: Units.gu(2)
                }
            }

            // Once translated: between the translation and the original
            Text {
                id: toggle
                objectName: "circleSearchToggle"
                visible: overlay.phase === "result" && overlay.translation !== ""
                text: overlay.translatedShown ? "Show original" : "Show translation"
                color: "#4c8bf5"
                font.pixelSize: Units.gu(1.9)
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -Units.gu(1)
                    onClicked: { overlay._stopEditing(); overlay._showTranslation(!overlay.translatedShown); }
                }
            }

            Flow {
                id: actions
                width: parent.width
                spacing: Units.gu(1.5)
                visible: overlay.phase === "result"

                //! What each button gets for the row to end where the field does.
                //! Nothing for one by itself, or when they take more than a row.
                readonly property real share: {
                    var count = 0, left = width + spacing;
                    for (var i = 0; i < children.length; i++) {
                        if (children[i].visible && children[i].ownWidth) {
                            count++;
                            left -= children[i].ownWidth + spacing;
                        }
                    }
                    return count > 1 && left > 0 ? Math.floor(left / count) : 0;
                }

                ActionButton {
                    objectName: "circleSearchPrimary"
                    primary: true
                    readonly property bool searches: overlay._firstUrl(overlay.shownText) === ""
                                                     && overlay._firstPhone(overlay.shownText) === ""
                    visible: overlay.recognisedText !== ""
                    label: overlay._firstUrl(overlay.shownText) !== "" ? "Open"
                         : overlay._firstPhone(overlay.shownText) !== "" ? "Call"
                         : overlay.searchHasChoice ? "Search ▾" : "Search"
                    onActivated: if (searches) overlay._searchTapped(); else overlay._primary()
                }
                ActionButton { label: "Copy"; objectName: "circleSearchCopy"; visible: overlay.recognisedText !== ""; onActivated: { overlay._stopEditing(); overlay._copy(overlay.displayText); } }
                // Picking the language is what translates. It says which one
                // while that is what is shown.
                ActionButton {
                    objectName: "circleSearchTranslate"
                    label: (overlay.translatedShown ? overlay._langName(overlay.targetLang) : "Translate to") + " ▾"
                    visible: overlay.translateConfigured && overlay.recognisedText !== ""
                    onActivated: { overlay._stopEditing(); overlay.langPickerOpen = true; }
                }
                // The picture in the box, when there is no text in it. With text
                // it is one of the choices of Search.
                ActionButton {
                    objectName: "circleSearchImage"
                    label: "Image Search"
                    primary: true
                    visible: overlay.imageSearchAvailable && overlay.hasBox && overlay.recognisedText === ""
                    onActivated: overlay._imageSearch()
                }
                // Visual search of the same circled region. Offered when a vision
                // backend is configured and this result is not already an identify.
                ActionButton { label: "Identify"; visible: overlay.visionConfigured && overlay.hasBox && !overlay.isIdentify; onActivated: overlay._identify() }
                // Only offered when the primary action is not already a plain
                // web search — i.e. when the text held a link or number, so the
                // primary opened/dialled it. Otherwise it would duplicate it.
                ActionButton {
                    label: overlay.searchHasChoice ? "Search ▾" : "Search Web"
                    visible: overlay._firstUrl(overlay.shownText) !== "" || overlay._firstPhone(overlay.shownText) !== ""
                    onActivated: overlay._searchTapped()
                }
            }
        }
    }

    // Language picker: a modal list over the sheet to choose the translation
    // target. Tapping the scrim or a language closes it; the current target is
    // highlighted. Declared after the sheet so it paints above it.
    Rectangle {
        id: langPicker
        anchors.fill: parent
        visible: overlay.langPickerOpen
        color: "#99000000"

        // Tap outside the panel dismisses without changing the target.
        MouseArea { anchors.fill: parent; onClicked: overlay.langPickerOpen = false }

        Rectangle {
            anchors.centerIn: parent
            width: Math.min(parent.width * 0.8, Units.gu(42))
            height: Math.min(parent.height * 0.7, Units.gu(52))
            color: "#1e1e1e"
            radius: Units.gu(1.5)

            // Swallow taps on the panel so the scrim behind does not dismiss.
            MouseArea { anchors.fill: parent }

            Text {
                id: pickerTitle
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.margins: Units.gu(2)
                text: "Translate to"
                color: "white"
                font.pixelSize: Units.gu(2.2)
            }

            ListView {
                anchors.top: pickerTitle.bottom
                anchors.topMargin: Units.gu(1)
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: Units.gu(1)
                anchors.rightMargin: Units.gu(1)
                anchors.bottomMargin: Units.gu(1)
                clip: true
                model: overlay.languages
                // The one picked last, at hand to be picked again
                onVisibleChanged: if (visible) positionViewAtIndex(overlay.languages.findIndex(function (l) { return l.code === overlay.targetLang; }), ListView.Center)
                delegate: Rectangle {
                    width: ListView.view ? ListView.view.width : 0
                    height: Units.gu(5)
                    radius: Units.gu(0.6)
                    color: rowTap.pressed ? "#515153"
                         : (modelData.code === overlay.targetLang ? "#2a3b5f" : "transparent")
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.leftMargin: Units.gu(1.5)
                        text: modelData.name
                        color: "white"
                        font.pixelSize: Units.gu(1.9)
                    }
                    MouseArea { id: rowTap; anchors.fill: parent; onClicked: overlay._setTarget(modelData.code) }
                }
            }
        }
    }

    // What to search for, in the manner of the language picker
    Rectangle {
        id: searchPicker
        objectName: "circleSearchPicker"
        anchors.fill: parent
        visible: overlay.searchPickerOpen
        color: "#99000000"

        MouseArea { anchors.fill: parent; onClicked: overlay.searchPickerOpen = false }

        Rectangle {
            anchors.centerIn: parent
            width: Math.min(parent.width * 0.8, Units.gu(42))
            height: searchChoices.height + Units.gu(3)
            color: "#1e1e1e"
            radius: Units.gu(1.5)

            MouseArea { anchors.fill: parent }

            Column {
                id: searchChoices
                y: Units.gu(2)
                x: Units.gu(1)
                width: parent.width - 2 * x

                Text {
                    x: Units.gu(1)
                    height: implicitHeight + Units.gu(1)
                    text: "Search"
                    color: "white"
                    font.pixelSize: Units.gu(2.2)
                }
                Repeater {
                    model: [{ kind: "text", name: "Text" }, { kind: "image", name: "Image" }]
                    delegate: Rectangle {
                        objectName: "circleSearchFor_" + modelData.kind
                        width: searchChoices.width
                        height: Units.gu(5)
                        radius: Units.gu(0.6)
                        color: choiceTap.pressed ? "#515153" : "transparent"
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            x: Units.gu(1.5)
                            text: modelData.name
                            color: "white"
                            font.pixelSize: Units.gu(1.9)
                        }
                        MouseArea { id: choiceTap; anchors.fill: parent; onClicked: overlay._searchFor(modelData.kind) }
                    }
                }
            }
        }
    }

    //! Back, by key or by gesture: out of the language picker or the field, or
    //! else out of Circle Search
    function back() {
        if (overlay.langPickerOpen)
            overlay.langPickerOpen = false;
        else if (overlay.searchPickerOpen)
            overlay.searchPickerOpen = false;
        else if (overlay.editing)
            overlay._stopEditing();
        else
            overlay.close();
    }

    // Over the gesture area, which the overlay covers: a swipe back is back
    // here, and nothing else on it is a stroke or reaches what is underneath.
    SwipeArea {
        objectName: "circleSearchGestures"
        visible: !!overlay.gestureArea && overlay.gestureArea.visible
        x: overlay.gestureArea ? overlay.gestureArea.x : 0
        y: overlay.gestureArea ? overlay.gestureArea.y : 0
        width: overlay.gestureArea ? overlay.gestureArea.width : 0
        height: overlay.gestureArea ? overlay.gestureArea.height : 0
        onSwipeLeftGesture: overlay.back()
    }

    // Back key: dismiss rather than leak to the frozen app underneath.
    Keys.onReleased: (event) => {
        if (event.key === Qt.Key_Back || event.key === Qt.Key_Escape) {
            overlay.back();
            event.accepted = true;
        }
    }
}
