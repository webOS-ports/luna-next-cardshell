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
import QtQuick.Controls.LuneOS 2.0 as LuneOS

import "../Utils"
import "WordSelection.js" as WordSelection
import "LanguageGuess.js" as LanguageGuess
import "CodeLink.js" as CodeLink
import "PhoneNumber.js" as PhoneNumber

/*!
 * Circle Search overlay: freeze the screen, let the user circle a region, OCR
 * the circled crop through com.webos.service.circlesearch and offer actions on
 * the recognised text (copy, translate, web search, open a link, dial a
 * number). Modal over a frozen copy of whatever was on screen; closing drops
 * straight back to it.
 *
 * What is circled or tapped is a picture first, whatever is in it: a box with
 * handles at its corners, to search for with the service's image search. That
 * sends that part of the screen, so only for a tap on its button. Select Text
 * makes it the text in the box, if that is what is wanted: it is adjusted with
 * the two handles at its ends, by tapping another word or by another stroke.
 *
 * A QR code on the screen is read as soon as it is frozen, on the device, and
 * its link is shown on top of it, to tap. Stage-2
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

    // The colours of webOS's applications, as its toaster has them
    readonly property color textColor: "#333333"
    readonly property color dimColor: "#666666"
    readonly property color linkColor: "#1f5f9e"
    readonly property color accentColor: "#2071bb"
    readonly property string artDir: "../images/circlesearch/"

    //! The words read so far, in captured-image pixels, and the indexes of the
    //! selected ones (WordSelection)
    property var words: []
    property var selectedWords: []
    //! False until the whole screen has been read, just after it is frozen
    property bool screenRead: false
    //! What to do then for a tap or a stroke made before that, a function
    property var whenRead: null
    //! Text is being picked, after Select Text: a tap is for a word then, and the
    //! box for the words in it. Until another one is drawn: that is a picture.
    property bool textMode: false
    //! Select Text found none in the box
    property bool noTextHere: false
    //! The QR codes found: { box, in captured-image pixels, kind, label, target }
    property var codes: []
    //! The phone numbers in the text on the screen, as codes. Not while text is
    //! selected, which has a Call button of its own.
    readonly property var phones: textMode ? [] : _phonesIn(words)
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
    onRecognisedTextChanged: { translation = ""; reportedLang = ""; dictionaryLang = ""; dictionaryTimer.restart(); }
    //! What Search and Copy are for: the one of the two that is in view
    readonly property string shownText: translatedShown ? translation : recognisedText
    property bool translating: false
    onPhaseChanged: if (phase !== "recognizing") translating = false

    //! The language translated to last
    property string targetLang: ""
    //! The one the text is in, or empty when that is not clear: what the
    //! translation said it was, or before that a guess made here
    property string reportedLang: ""
    readonly property string guessedLang: LanguageGuess.guess(recognisedText)
    //! For a word or two: the language of the screen they are on, if they are
    //! in its dictionary. A foreign word there, or a name, stays not clear.
    property string dictionaryLang: ""
    readonly property string screenLang: LanguageGuess.guess(words.map(function (word) { return word.text; }).join(" "))
    readonly property string sourceLang: reportedLang || guessedLang || dictionaryLang
    property bool langPickerOpen: false
    //! Search asks what for, the text or the picture, when it can be either
    property bool searchPickerOpen: false
    //! The button that was tapped for it: there can be two
    property Item searchButton: null
    readonly property bool searchHasChoice: imageSearchAvailable && recognisedText !== ""

    //! Offered translation targets (code + display name). A curated common set,
    //! not Google's full list, by name; the daemon accepts any code, so this can grow.
    readonly property var languages: [
        { "code": "ar", "name": "Arabic" },     { "code": "zh", "name": "Chinese" },
        { "code": "cs", "name": "Czech" },      { "code": "da", "name": "Danish" },
        { "code": "nl", "name": "Dutch" },      { "code": "en", "name": "English" },
        { "code": "fi", "name": "Finnish" },    { "code": "fr", "name": "French" },
        { "code": "de", "name": "German" },     { "code": "el", "name": "Greek" },
        { "code": "hi", "name": "Hindi" },      { "code": "id", "name": "Indonesian" },
        { "code": "it", "name": "Italian" },    { "code": "ja", "name": "Japanese" },
        { "code": "ko", "name": "Korean" },     { "code": "no", "name": "Norwegian" },
        { "code": "pl", "name": "Polish" },     { "code": "pt", "name": "Portuguese" },
        { "code": "ru", "name": "Russian" },    { "code": "es", "name": "Spanish" },
        { "code": "sv", "name": "Swedish" },    { "code": "th", "name": "Thai" },
        { "code": "tr", "name": "Turkish" },    { "code": "uk", "name": "Ukrainian" },
        { "code": "vi", "name": "Vietnamese" }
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
        if (overlay.screenLocked || clearViewTimer.running)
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
        overlay.selectedWords = [];
        overlay.words = [];
        overlay.screenRead = false;
        overlay.whenRead = null;
        overlay.hasBox = false;
        overlay.textMode = false;
        overlay.noTextHere = false;
        overlay.codes = [];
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

        overlay.service.call("luna://com.palm.systemservice/getPreferences",
            "{\"keys\":[\"circleSearchImageEngine\",\"circleSearchTextEngine\"]}",
            function (message) {
                try {
                    var r = JSON.parse(message.payload);
                    overlay.imageEngine = String(r.circleSearchImageEngine || "");
                    overlay.textEngine = String(r.circleSearchTextEngine || "");
                } catch (e) { }
            },
            function (message) { });

        if (overlay._askForClearView())
            return;     // _capture() when the application has done it
        overlay._capture();
    }

    /*!
     * The application in front, whose window says with the window property
     * "LuneOS_clearView" that it can show what it has without its controls:
     * the camera its viewfinder. "ready" is that it can, "clear" that it does.
     */
    property var frontWindow: null
    readonly property string clearViewState: frontWindow && frontWindow.windowProperties
        ? String(frontWindow.windowProperties["LuneOS_clearView"] || "") : ""
    onClearViewStateChanged: {
        if (clearViewState === "clear" && clearViewTimer.running) {
            clearViewTimer.stop();
            overlay._capture();
        }
    }

    // Whether the application was asked, and the screen is captured later
    function _askForClearView() {
        if (overlay.clearViewState !== "ready" || !overlay.frontWindow.appId)
            return false;
        overlay.launcher.launch(overlay.frontWindow.appId, { "palm-command": "clear-view" });
        clearViewTimer.start();
        return true;
    }

    // It is not waited for long: with its controls is better than not at all.
    Timer {
        id: clearViewTimer
        interval: 700
        onTriggered: overlay._capture()
    }

    function _capture() {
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
        // The codes first: that takes a fraction of what the text does
        overlay._readCodes(null);
        overlay._readScreen();
    }

    function close() {
        overlay._stopEditing();
        clearViewTimer.stop();
        overlay.searchPickerOpen = false;
        overlay.phase = "idle";
        frozen.source = "";
        strokeCanvas.reset();
        overlay.selectedWords = [];
        overlay.words = [];
        overlay.whenRead = null;
        overlay.hasBox = false;
        overlay.textMode = false;
        overlay.codes = [];
        // The frozen frame is kept alive across OCR + Identify (deleteAfter is
        // false now), so drop it here when the overlay goes away.
        if (overlay.framePath && overlay.framePath.length > 0) {
            overlay.service.call("luna://com.webos.service.circlesearch/discardFrame",
                JSON.stringify({ "path": overlay.framePath }),
                function (message) { }, function (message) { });
            overlay.framePath = "";
        }
    }

    // --- keeping the selection in view ---------------------------------------

    //! From where to where the selection goes down the screen, or null
    readonly property var selectionSpan: {
        if (hasBox)
            return { top: box.y, bottom: box.y + box.height };
        if (selectedWords.length === 0)
            return null;
        var around = _aroundWords(width, height, 0, 0);
        return { top: around.y, bottom: around.y + around.height };
    }
    //! How far up the selection has to go to be clear of the sheet, its handles
    //! too. Its beginning stays on screen when there is no room for all of it.
    readonly property real panNeeded: phase !== "result" || !selectionSpan ? 0
        : Math.max(0, Math.min(selectionSpan.bottom + Units.gu(2.5) - (sheet.bottomLine - sheet.height),
                               selectionSpan.top - Units.gu(1)))
    //! Not under a finger that is selecting, nor while waiting for an answer
    readonly property bool panHeld: handleInput.handle !== null || strokeCanvas.drawing
                                    || phase === "recognizing" || phase === "error"
    property real pan: 0
    NumberAnimation { id: panSlide; target: overlay; property: "pan"; duration: 180; easing.type: Easing.OutCubic }
    onPanNeededChanged: _movePan()
    onPanHeldChanged: _movePan()
    function _movePan() {
        if (panHeld)
            return;
        panSlide.stop();
        if (captured) {
            panSlide.to = panNeeded;
            panSlide.start();
        } else {
            pan = 0; // the next picture starts where the screen is
        }
    }

    // --- frozen screen + dim ------------------------------------------------

    // What shows where the picture is moved away from
    Rectangle {
        anchors.fill: parent
        visible: overlay.captured
        color: "black"
        MouseArea { anchors.fill: parent }
    }

    //! The frozen screen and all that is marked on it. It moves up as one when
    //! the sheet would cover the selection.
    Item {
        id: scene
        objectName: "circleSearchScene"
        width: parent.width
        height: parent.height
        y: -overlay.pan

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

        // Its gesture bar does not go up with it: see circleSearchGestureBar
        Rectangle {
            visible: gestureBar.visible
            y: gestureBar.y
            width: gestureBar.width
            height: gestureBar.height
            color: "black"
        }

        Rectangle {
            objectName: "circleSearchShade"
            anchors.fill: parent
            color: "black"
            // None until the screen is captured, or it is in the picture
            opacity: !overlay.captured ? 0 : overlay.phase === "selecting" ? 0.35 : 0.45
            Behavior on opacity { NumberAnimation { duration: 150 } }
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
                ctx.strokeStyle = String(overlay.accentColor);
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
                // Turned about its middle, which is where that is on the screen
                readonly property var middle: WordSelection.turn((modelData.left + modelData.right) / 2,
                                                                 (modelData.top + modelData.bottom) / 2, modelData.angle)
                rotation: modelData.angle
                antialiasing: modelData.angle !== 0
                // Whole pixels, so that joined lines show no seam
                x: modelData.angle ? middle.x / overlay.imageScaleX - width / 2 : Math.round(modelData.left / overlay.imageScaleX)
                y: modelData.angle ? middle.y / overlay.imageScaleY - height / 2 : Math.round(modelData.top / overlay.imageScaleY)
                width: modelData.angle ? (modelData.right - modelData.left) / overlay.imageScaleX
                                       : Math.round(modelData.right / overlay.imageScaleX) - x
                height: modelData.angle ? (modelData.bottom - modelData.top) / overlay.imageScaleY
                                        : Math.round(modelData.bottom / overlay.imageScaleY) - y
                radius: modelData.joined ? 0 : Units.gu(0.3)
                // Thin enough for the text to stay readable under it
                color: "#4dffdd33"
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
                function drop() { overlay._boxChanged(); }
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
                function move(x, y) {
                    var up = WordSelection.turn(0, -Units.gu(1.5), word ? word.angle : 0);
                    overlay._moveTextEnd(atStart, x + up.x, y + up.y);
                }
                function drop() { }
                visible: !!word && overlay.phase === "result"
                color: overlay.accentColor
                width: Units.gu(2)
                readonly property var end: word ? WordSelection.endOf(word, atStart, Units.gu(1) * overlay.imageScaleY) : null
                at: end ? Qt.point(end.x / overlay.imageScaleX, end.y / overlay.imageScaleY) : Qt.point(0, 0)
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
            // Where the finger came down, and whether it has left there: a
            // handle that was only touched is not moved, nor its box read again
            property point from: Qt.point(0, 0)
            property bool moved: false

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
                moved = false;
                from = Qt.point(mouse.x, mouse.y);
                mouse.accepted = !!nearest;
                if (nearest) {
                    offX = mouse.x - nearest.at.x;
                    offY = mouse.y - nearest.at.y;
                }
            }
            onPositionChanged: (mouse) => {
                if (!handle)
                    return;
                if (!moved && Math.hypot(mouse.x - from.x, mouse.y - from.y) < Units.gu(0.5))
                    return;
                moved = true;
                handle.move(mouse.x - offX, mouse.y - offY);
            }
            onReleased: {
                var dropped = handle;
                handle = null;
                if (dropped && moved)
                    dropped.drop();
            }
            onCanceled: handle = null
        }

        // What is in a QR code, on top of it: to open with one tap
        Repeater {
            model: overlay.phase === "selecting" || overlay.phase === "result" ? overlay.codes.concat(overlay.phones) : []
            delegate: Rectangle {
                objectName: "circleSearchCode" + index
                readonly property real middleX: (modelData.box.x + modelData.box.w / 2) / overlay.imageScaleX
                readonly property real middleY: (modelData.box.y + modelData.box.h / 2) / overlay.imageScaleY
                // A phone number can be sent a text too: that half is at the end
                readonly property bool isPhone: modelData.kind === "phone"
                readonly property real openWidth: codeLabel.width + Units.gu(modelData.beside ? 3 : 1.2)
                width: openWidth + (isPhone ? textLabel.implicitWidth + Units.gu(3) : 0)
                height: codeLabel.implicitHeight + Units.gu(1.6)
                // Beside a phone number, which is to be read
                readonly property point place: modelData.beside ? overlay._placeBeside(modelData.box, width, height)
                                                                : Qt.point(middleX - width / 2, middleY - height / 2)
                x: Math.max(Units.gu(0.8), Math.min(overlay.width - width - Units.gu(0.8), place.x))
                y: Math.max(Units.gu(0.8), Math.min(overlay.height - height - Units.gu(0.8), place.y))
                radius: Units.gu(0.5)
                color: overlay.accentColor
                border.width: Units.gu(0.1)
                border.color: "white"

                Art {
                    anchors.fill: parent
                    source: overlay.artDir + (codeTap.pressed || textTap.pressed ? "button-down.png" : "button-up.png")
                    border { left: 6; top: 6; right: 6; bottom: 6 }
                }

                Text {
                    id: codeLabel
                    objectName: "circleSearchCodeLabel" + index
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.horizontalCenter: parent.left
                    anchors.horizontalCenterOffset: parent.openWidth / 2
                    // No wider than the code: what is beside it is to be read,
                    // and tapped, too
                    readonly property real room: Math.max(Units.gu(7), modelData.box.w / overlay.imageScaleX - Units.gu(1.2))
                    // With no room for the end of the site's name, which says
                    // whose it is, it is the start that goes
                    readonly property bool siteOnly: !!modelData.site && implicitLabel.advanceWidth > room && siteSize.advanceWidth > room
                    elide: siteOnly ? Text.ElideLeft : Text.ElideRight
                    width: modelData.beside ? implicitWidth : Math.min(implicitWidth, room)
                    TextMetrics { id: implicitLabel; font: codeLabel.font; text: modelData.label }
                    // With a letter to spare: cut by a hair, it loses its last one
                    TextMetrics { id: siteSize; font: codeLabel.font; text: (modelData.site || "") + "m…" }
                    // Never as markup: it is whatever the code says
                    textFormat: Text.PlainText
                    text: siteOnly ? modelData.site : modelData.label
                    color: "white"
                    font.pixelSize: Units.gu(modelData.beside ? 1.9 : 1.7)
                }
                MouseArea {
                    id: codeTap
                    anchors.fill: parent
                    anchors.margins: -Units.gu(0.8)
                    anchors.rightMargin: parent.isPhone ? parent.width - parent.openWidth : -Units.gu(0.8)
                    onClicked: overlay._openCode(modelData)
                }
                Rectangle {
                    visible: parent.isPhone
                    x: parent.openWidth
                    width: Units.gu(0.1)
                    height: parent.height
                    color: "white"
                }
                Text {
                    id: textLabel
                    visible: parent.isPhone
                    anchors.verticalCenter: parent.verticalCenter
                    x: parent.openWidth + Units.gu(1.5)
                    text: "Text"
                    color: "white"
                    font.pixelSize: Units.gu(1.9)
                }
                MouseArea {
                    id: textTap
                    objectName: "circleSearchCodeText" + index
                    enabled: parent.isPhone
                    visible: parent.isPhone
                    anchors.fill: parent
                    anchors.margins: -Units.gu(0.8)
                    anchors.leftMargin: parent.openWidth
                    onClicked: { overlay._stopEditing(); overlay._sendText(modelData.target); }
                }
            }
        }
    }

    // The gesture area stays where it is, and as bright as ever: a swipe back
    // on it works here too.
    ShaderEffectSource {
        id: gestureBar
        objectName: "circleSearchGestureBar"
        visible: overlay.captured && !!overlay.gestureArea && overlay.gestureArea.visible
        y: overlay.gestureArea ? overlay.gestureArea.y : 0
        width: overlay.width
        height: overlay.height - y
        sourceItem: visible ? frozen : null
        sourceRect: Qt.rect(0, y, width, height)
    }

    // Around the screen, to tell the frozen one from the live one whatever is
    // on it: a shade alone does not show on a dark screen.
    Rectangle {
        objectName: "circleSearchFrame"
        width: parent.width
        // Not around the gesture area, which is not part of what is frozen
        height: gestureBar.visible ? gestureBar.y : parent.height
        visible: overlay.captured
        color: "transparent"
        border.width: Units.gu(0.4)
        border.color: overlay.accentColor
    }

    // --- hint while selecting ----------------------------------------------

    // On a dark label of its own, to be readable over anything
    Rectangle {
        id: hint
        objectName: "circleSearchHint"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: Units.gu(4)
        readonly property bool wanted: overlay.phase === "selecting" && strokeCanvas.points.length === 0
        onWantedChanged: if (wanted) hintFade.restart(); else hintFade.stop()
        visible: wanted && opacity > 0
        width: hintText.width + Units.gu(4)
        height: hintText.height + Units.gu(2)
        color: "transparent"

        Art {
            anchors.fill: parent
            anchors.margins: -Units.gu(1)
            density: 1
            source: "../images/popup-bg.png"
            border { left: 26; top: 30; right: 26; bottom: 30 }
        }

        // Long enough to read it, then out of the way
        SequentialAnimation {
            id: hintFade
            PropertyAction { target: hint; property: "opacity"; value: 1 }
            PauseAnimation { duration: 1800 }
            NumberAnimation { target: hint; property: "opacity"; to: 0; duration: 400 }
        }

        Text {
            id: hintText
            anchors.centerIn: parent
            text: "Circle or tap anything to search"
            color: "white"
            font.pixelSize: Units.gu(2.2)
        }
    }

    // Until something is picked: the whole screen at once
    Rectangle {
        id: selectAll
        objectName: "circleSearchSelectAll"
        anchors.horizontalCenter: parent.horizontalCenter
        y: (gestureBar.visible ? gestureBar.y : parent.height) - height - Units.gu(1.5)
        visible: overlay.phase === "selecting" && strokeCanvas.points.length === 0
        width: selectAllText.width + Units.gu(3)
        height: selectAllText.height + Units.gu(1.2)
        radius: Units.gu(0.5)
        color: "#4b4b4b"

        Art {
            anchors.fill: parent
            source: overlay.artDir + (selectAllTap.pressed ? "button-down.png" : "button-up.png")
            border { left: 6; top: 6; right: 6; bottom: 6 }
        }

        Text {
            id: selectAllText
            anchors.centerIn: parent
            text: "Select All"
            color: "white"
            font.pixelSize: Units.gu(1.7)
        }
        MouseArea {
            id: selectAllTap
            anchors.fill: parent
            anchors.margins: -Units.gu(1)
            onClicked: overlay._selectAll()
        }
    }

    // As if all of the frozen screen was circled
    function _selectAll() {
        overlay.minimized = false;
        overlay.textMode = true;
        overlay._setBox(0, 0, overlay.width, gestureBar.visible ? gestureBar.y : overlay.height);
        overlay._readBox();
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

    // The QR codes on the screen, or in that part of it: a closer look, which
    // finds smaller ones. None, or a service that cannot, is nothing to tell.
    function _readCodes(rect) {
        var session = overlay.session;
        var request = { "path": overlay.framePath, "deleteAfter": false };
        if (rect)
            request.rect = rect;
        overlay.service.call("luna://com.webos.service.circlesearch/readCodes", JSON.stringify(request),
            function (message) {
                if (session !== overlay.session || overlay.phase === "idle")
                    return;
                var r = {};
                try { r = JSON.parse(message.payload); } catch (e) { }
                overlay._addCodes(r.codes || []);
            },
            function (message) { });
    }

    function _addCodes(found) {
        var added = found.filter(function (code) {
            return !!code.box && typeof code.text === "string" && code.text.trim() !== ""
                   && !overlay._codeAt(code.box.x + code.box.w / 2, code.box.y + code.box.h / 2);
        }).map(function (code) {
            var what = CodeLink.describe(code.text);
            return { box: code.box, kind: what.kind, label: what.label, target: what.target, site: what.site || "" };
        });
        if (added.length > 0)
            overlay.codes = overlay.codes.concat(added);
    }

    // The code there, in captured-image pixels, or null
    function _codeAt(x, y) {
        return overlay.codes.filter(function (code) {
            return x >= code.box.x && x <= code.box.x + code.box.w && y >= code.box.y && y <= code.box.y + code.box.h;
        })[0] || null;
    }

    function _phonesIn(words) {
        var phones = [];
        WordSelection.lines(words).forEach(function (line) {
            var text = "", starts = [];
            line.forEach(function (word) {
                starts.push(text.length);
                text += word.text + " ";
            });
            PhoneNumber.find(text).forEach(function (number) {
                var boxes = line.filter(function (word, i) {
                    return starts[i] < number.end && starts[i] + word.text.length > number.start;
                }).map(WordSelection.around);
                var left = Math.min.apply(null, boxes.map(function (b) { return b.x; }));
                var top = Math.min.apply(null, boxes.map(function (b) { return b.y; }));
                phones.push({ kind: "phone", label: "Call", target: number.target, beside: true, box: { x: left, y: top,
                    w: Math.max.apply(null, boxes.map(function (b) { return b.x + b.w; })) - left,
                    h: Math.max.apply(null, boxes.map(function (b) { return b.y + b.h; })) - top } });
            });
        });
        return phones;
    }

    // Where a button of that size goes for what is in box: after it or before
    // it, where there is no text, or else below it
    function _placeBeside(box, width, height) {
        var gap = Units.gu(0.8);
        var left = box.x / overlay.imageScaleX, right = (box.x + box.w) / overlay.imageScaleX;
        var bottom = (box.y + box.h) / overlay.imageScaleY;
        var y = (box.y + box.h / 2) / overlay.imageScaleY - height / 2;
        var clear = [right + gap, left - gap - width].filter(function (x) {
            return x >= gap && x + width <= overlay.width - gap && !overlay.words.some(function (word) {
                var b = WordSelection.around(word), wordX = b.x / overlay.imageScaleX, wordY = b.y / overlay.imageScaleY;
                return wordX < x + width && wordX + b.w / overlay.imageScaleX > x
                       && wordY < y + height && wordY + b.h / overlay.imageScaleY > y;
            });
        });
        return clear.length > 0 ? Qt.point(clear[0], y) : Qt.point(right - width, bottom + gap / 2);
    }

    function _openCode(code) {
        overlay._stopEditing();
        if (code.kind === "link") {
            overlay._openUri(code.target);
        } else if (code.kind === "phone") {
            overlay._dial(code.target);
        } else {
            // To read, copy or search for
            overlay.minimized = false;
            overlay.textMode = true;
            overlay._boxAround(code.box, 0);
            overlay._selectWords([]);
            overlay.recognisedText = code.target;
            overlay.displayText = code.target;
            overlay.phase = "result";
        }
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
        if (!overlay.textMode) {
            if (overlay.phase !== "result")
                overlay._pictureAt(x, y);
            else if (!overlay._inBox(x, y))
                overlay._deselect();
            return;
        }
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
            overlay.textMode = false;
            overlay._pictureAt(x, y);
        }
    }

    function _inBox(x, y) {
        return overlay.hasBox && x >= overlay.box.x && x <= overlay.box.x + overlay.box.width
               && y >= overlay.box.y && y <= overlay.box.y + overlay.box.height;
    }

    // A box to adjust around what was tapped: a code, the text a word is in, or
    // else a part of the screen clear of the words nearby. The screen need not
    // have been read for it.
    function _pictureAt(x, y) {
        var imageX = x * overlay.imageScaleX, imageY = y * overlay.imageScaleY;
        var code = overlay._codeAt(imageX, imageY);
        var word = WordSelection.indexAt(overlay.words, imageX, imageY, Units.gu(1) * overlay.imageScaleX);
        if (code) {
            overlay._boxAround(code.box, Units.gu(0.8));
        } else if (word >= 0) {
            overlay._boxAround(WordSelection.blockAround(overlay.words, word), Units.gu(0.8));
        } else {
            var size = Math.min(overlay.width, overlay.height) * 0.35;
            overlay._setBox(x - size / 2, y - size / 2, x + size / 2, y + size / 2);
            overlay._boxAround(WordSelection.without(overlay.words, overlay._imageRect(overlay.drawnBox), imageX, imageY), 0);
        }
        overlay._showPicture();
    }

    // That area of the captured image, with a margin in overlay pixels
    function _boxAround(rect, margin) {
        overlay._setBox(rect.x / overlay.imageScaleX - margin, rect.y / overlay.imageScaleY - margin,
                        (rect.x + rect.w) / overlay.imageScaleX + margin, (rect.y + rect.h) / overlay.imageScaleY + margin);
    }

    // What is in the box, as a picture
    function _showPicture() {
        strokeCanvas.reset();
        if (!overlay.imageSearchAvailable && !overlay.visionConfigured) {
            // Nothing to do with one: it is for its text, then
            overlay.textMode = true;
            overlay._readBox();
            return;
        }
        var rect = overlay._imageRect(overlay.drawnBox);
        var hasCode = overlay.codes.some(function (code) {
            var x = code.box.x + code.box.w / 2, y = code.box.y + code.box.h / 2;
            return x >= rect.x && x <= rect.x + rect.w && y >= rect.y && y <= rect.y + rect.h;
        });
        if (!hasCode)
            overlay._readCodes(rect);
        overlay._selectWords([]);
        overlay.noTextHere = false;
        overlay.pictureOnly = true;
        overlay.phase = "result";
        // By itself only when there is no text in it, as that sends the picture
        if (overlay.visionConfigured && !hasCode && overlay.screenRead
                && WordSelection.inRect(overlay.words, rect).length === 0)
            overlay._identify();
    }

    // The same box, for the text in it
    function _selectText() {
        overlay._stopEditing();
        overlay.textMode = true;
        overlay._readBox();
    }

    // The box was changed by its corners
    function _boxChanged() {
        if (overlay.textMode)
            overlay._readBox();
        else
            overlay._showPicture();
    }

    function _stroked() {
        overlay.minimized = false;
        // A stroke over a line of text has no height of its own
        var least = Units.gu(3);
        var growX = Math.max(0, least - (strokeCanvas.maxX - strokeCanvas.minX)) / 2;
        var growY = Math.max(0, least - (strokeCanvas.maxY - strokeCanvas.minY)) / 2;
        overlay._setBox(strokeCanvas.minX - growX, strokeCanvas.minY - growY,
                        strokeCanvas.maxX + growX, strokeCanvas.maxY + growY);
        overlay.textMode = false;
        overlay._showPicture();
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
            var word = WordSelection.around(overlay.words[index]);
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
        overlay.textMode = false;
        overlay._selectWords([]);
        overlay.phase = "selecting";
    }

    // What is in the box: the words read there with the whole screen, which
    // comes out better than a cut-out does. A closer look only where it found
    // none.
    function _noText() {
        if (overlay.visionConfigured || overlay.imageSearchAvailable) {
            // Still a picture, then
            overlay.textMode = false;
            overlay.noTextHere = true;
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
                if (session !== overlay.session || overlay.phase !== "recognizing")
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

    // Whether a finger that came down there and went up here was a tap: a
    // MouseArea calls it a click wherever it was in between
    function _stayed(from, to) {
        return Math.max(Math.abs(to.x - from.x), Math.abs(to.y - from.y)) < Units.gu(1.5);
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
    function _searchTapped(button) {
        overlay._stopEditing();
        if (overlay.searchHasChoice) {
            overlay.searchButton = button;
            overlay.searchPickerOpen = true;
        } else {
            overlay._search(overlay.shownText);
        }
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
                if (session !== overlay.session || overlay.phase !== "recognizing")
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
        // An answer that comes after it was closed, or opened again, is not shown
        var session = overlay.session;
        overlay.service.call("luna://com.webos.service.circlesearch/visualSearch",
            JSON.stringify({ "path": overlay.framePath, "rect": overlay.selectionRect,
                             "deleteAfter": false }),
            function (message) {
                if (session !== overlay.session || overlay.phase !== "recognizing")
                    return;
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
                overlay.pictureOnly = false;
                overlay.isIdentify = true;
                overlay.phase = "result";
            },
            function (message) {
                if (session !== overlay.session || overlay.phase !== "recognizing")
                    return;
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

    // A new message to that number, still to be written
    function _sendText(number) {
        overlay.launcher.launch("org.webosports.app.messaging", { "target": "sms:" + number });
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
                // Nothing came back for it (symbols only): there is nothing to show
                var translated = typeof r.translatedText === "string" ? r.translatedText : "";
                if (translated.trim() === "") {
                    overlay.statusText = "Couldn't translate that.";
                    overlay.phase = "error";
                    return;
                }
                overlay.translation = translated;
                // Without the region: zh-CN
                overlay.reportedLang = String(r.detectedSource || "").toLowerCase().split("-")[0];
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

    // Once the text stops changing: a handle is dragged over words one by one
    Timer {
        id: dictionaryTimer
        interval: 100
        onTriggered: overlay._askDictionary()
    }
    function _askDictionary() {
        var text = overlay.recognisedText, lang = overlay.screenLang;
        if (text === "" || lang === "" || overlay.guessedLang !== "" || !overlay.translateConfigured)
            return;
        overlay.service.call("luna://com.webos.service.circlesearch/knownWords",
            JSON.stringify({ "text": text, "language": lang }),
            function (message) {
                var r = {};
                try { r = JSON.parse(message.payload); } catch (e) { }
                if (r.known === true && text === overlay.recognisedText)
                    overlay.dictionaryLang = lang;
            },
            function (message) { });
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

    function _setTarget(code) {
        overlay.targetLang = code;
        overlay.langPickerOpen = false;
        overlay._translate(overlay.recognisedText);
    }

    function _toast(message) {
        notificationService.call("luna://com.webos.notification/createToast",
            // "light": shown for a moment, and not kept in the notifications
            JSON.stringify({ "sourceId": "com.webos.surfacemanager.cardshell", "message": message, "type": "light" }),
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
        color: "transparent"

        Art {
            anchors.fill: parent
            anchors.margins: -Units.gu(1)
            density: 1
            source: "../images/popup-bg.png"
            border { left: 26; top: 30; right: 26; bottom: 30 }
        }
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
                ctx.strokeStyle = String(overlay.accentColor);       // bright accent arc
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
    component ActionButton: Item {
        id: button
        property string label: ""
        property bool primary: false
        signal activated()
        //! As wide as its label needs, before its share of what is left of the row
        readonly property real ownWidth: Math.ceil(labelSize.advanceWidth) + Units.gu(2.6)
        width: ownWidth + (parent && parent.share ? parent.share : 0)
        height: Units.gu(4.4)

        TextMetrics { id: labelSize; font: styled.font; text: button.label }
        LuneOS.Button {
            id: styled
            anchors.fill: parent
            leftPadding: 0
            rightPadding: 0
            text: button.label
            font.bold: button.primary
            // The field keeps the focus until the button's own action ends it
            focusPolicy: Qt.NoFocus
            LuneOS.LuneOSButton.mainColor: button.primary ? LuneOS.LuneOSButton.blueColor
                                         : LuneOS.LuneOSButton.secondaryColor
            onClicked: button.activated()
        }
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
        height: compact ? Units.gu(6) : Math.min(maximumHeight, sheetColumn.implicitHeight + Units.gu(4))
        // As tall as its text needs, but some of the screen stays in view to
        // tap on, and it is clear of the keyboard
        readonly property real maximumHeight: !overlay.editing ? parent.height - gestureReserve - Units.gu(8)
                                              : overlay.keyboardTop > 0 ? overlay.keyboardTop - Units.gu(1) : parent.height * 0.5
        color: "transparent"
        visible: overlay.phase === "result" || overlay.phase === "error"

        // webOS's toaster, which slides up from the bottom
        Art {
            anchors.fill: parent
            source: overlay.artDir + "toaster-dialog.png"
            border { left: 30; top: 30; right: 30; bottom: 4 }
        }

        // The virtual gesture area owns the bottom strip of the screen. Reserve
        // its full depth (strip height plus any notch inset below it) so the
        // sheet rises to just above it rather than over it — taps on the buttons
        // are never read as gestures, and the back-swipe stays reachable.
        property real gestureReserve: overlay.gestureArea
            ? Math.max(0, overlay.height - overlay.gestureArea.y) : 0
        //! Where it ends: above that strip, or the keyboard
        readonly property real bottomLine: overlay.editing && overlay.keyboardTop > 0
            ? Math.min(overlay.keyboardTop, parent.height - gestureReserve) : parent.height - gestureReserve
        y: visible ? bottomLine - height : parent.height
        Behavior on y { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

        // While actions are shown, swallow taps so a stray one does not dismiss
        // the sheet. In the error state there is nothing to act on, so let a tap
        // anywhere close it — as the back gesture and a tap outside already do.
        MouseArea {
            anchors.fill: parent
            // The bar is easy to miss, and beside it the selection goes
            anchors.topMargin: sheet.compact ? -Units.gu(2.5) : 0
            property point from
            onPressed: (mouse) => { from = Qt.point(mouse.x, mouse.y); }
            onClicked: (mouse) => {
                if (!overlay._stayed(from, mouse))
                    return;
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
            color: overlay.textColor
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
            text: "▴"
            color: overlay.dimColor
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
                color: overlay.dimColor
                font.pixelSize: Units.gu(1.7)
            }

            Text {
                id: message
                objectName: "circleSearchMessage"
                width: parent.width
                visible: text !== ""
                text: overlay.phase === "error" ? overlay.statusText
                      : !overlay.pictureOnly ? ""
                      : overlay.noTextHere ? "No text found here. Search for this image?" : "Search for this image?"
                color: overlay.textColor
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
                radius: Units.gu(0.7)
                color: "transparent"
                border.width: overlay.editing ? Units.gu(0.2) : 0
                border.color: overlay.accentColor

                Art {
                    z: -1
                    anchors.fill: parent
                    source: overlay.artDir + "input-default.png"
                    border { left: 9; top: 9; right: 9; bottom: 9 }
                }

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
                        onCursorRectangleChanged: if (activeFocus) fieldView.show(cursorRectangle)
                        onCursorPositionChanged: Qt.callLater(overlay._tellKeyboard)
                        onSelectedTextChanged: Qt.callLater(overlay._tellKeyboard)
                        color: overlay.textColor
                        selectionColor: "#ffea58"
                        selectedTextColor: "black"
                        wrapMode: TextEdit.Wrap
                        textFormat: TextEdit.PlainText
                        font.pixelSize: Units.gu(2)
                        // Not on the press: that can be the start of a scroll,
                        // and the keyboard would come up under it
                        activeFocusOnPress: false

                        MouseArea {
                            anchors.fill: parent
                            enabled: sheet.editable && !field.activeFocus
                            property point from
                            onPressed: (mouse) => { from = mapToItem(overlay, mouse.x, mouse.y); }
                            onClicked: (mouse) => {
                                if (!overlay._stayed(from, mapToItem(overlay, mouse.x, mouse.y)))
                                    return;
                                field.forceActiveFocus();
                                field.cursorPosition = field.positionAt(mouse.x, mouse.y);
                            }
                        }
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
                color: overlay.linkColor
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
                    id: primaryButton
                    objectName: "circleSearchPrimary"
                    primary: true
                    readonly property bool searches: overlay._firstUrl(overlay.shownText) === ""
                                                     && overlay._firstPhone(overlay.shownText) === ""
                    visible: overlay.recognisedText !== ""
                    label: overlay._firstUrl(overlay.shownText) !== "" ? "Open"
                         : overlay._firstPhone(overlay.shownText) !== "" ? "Call"
                         : overlay.searchHasChoice ? "Search ▾" : "Search"
                    onActivated: if (searches) overlay._searchTapped(primaryButton); else overlay._primary()
                }
                // Beside Call
                ActionButton {
                    objectName: "circleSearchText"
                    label: "Text"
                    visible: overlay.recognisedText !== "" && overlay._firstUrl(overlay.shownText) === ""
                             && overlay._firstPhone(overlay.shownText) !== ""
                    onActivated: { overlay._stopEditing(); overlay._sendText(overlay._firstPhone(overlay.shownText)); }
                }
                ActionButton { label: "Copy"; objectName: "circleSearchCopy"; visible: overlay.recognisedText !== ""; onActivated: { overlay._stopEditing(); overlay._copy(overlay.displayText); } }
                // Picking the language is what translates. It says which one
                // while that is what is shown.
                ActionButton {
                    id: translateButton
                    objectName: "circleSearchTranslate"
                    label: (overlay.translatedShown ? overlay._langName(overlay.targetLang) : "Translate to") + " ▾"
                    // Not for a phone number
                    visible: overlay.translateConfigured && overlay.recognisedText !== ""
                             && overlay._firstPhone(overlay.shownText) === ""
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
                // The text in the box instead of the picture
                ActionButton {
                    objectName: "circleSearchSelectText"
                    label: "Select Text"
                    visible: overlay.hasBox && !overlay.textMode && !overlay.noTextHere
                    onActivated: overlay._selectText()
                }
                // Visual search of the same circled region. Offered when a vision
                // backend is configured and this result is not already an identify.
                ActionButton { label: "Identify"; visible: overlay.visionConfigured && overlay.hasBox && !overlay.isIdentify; onActivated: overlay._identify() }
                // Only offered when the primary action is not already a plain
                // web search — i.e. when the text held a link or number, so the
                // primary opened/dialled it. Otherwise it would duplicate it.
                ActionButton {
                    id: otherSearchButton
                    label: overlay.searchHasChoice ? "Search ▾" : "Search Web"
                    visible: overlay._firstUrl(overlay.shownText) !== "" || overlay._firstPhone(overlay.shownText) !== ""
                    onActivated: overlay._searchTapped(otherSearchButton)
                }
            }
        }
    }

    //! A list that opens from a button, right above it. A tap beside it closes it.
    component DropDown: MouseArea {
        id: dropDown
        //! The rows, { code, name }, and what each is called for the tests
        property var rows: []
        property string rowName: ""
        //! The button: from its left, or to its right side, and up from its top
        property real buttonLeft: 0
        property real buttonRight: 0
        property real buttonTop: 0
        signal chosen(string code)
        signal dismissed()

        anchors.fill: parent
        onClicked: dismissed()

        Rectangle {
            objectName: dropDown.objectName + "Panel"
            readonly property real edge: Units.gu(1)
            width: Math.min(parent.width - 2 * edge, Units.gu(22))
            height: Math.min(list.contentHeight + 2 * list.y, parent.height * 0.6,
                             dropDown.buttonTop - Units.gu(0.5) - edge)
            x: Math.max(edge, Math.min(dropDown.buttonRight > 0 ? dropDown.buttonRight - width : dropDown.buttonLeft,
                                      parent.width - width - edge))
            y: dropDown.buttonTop - Units.gu(0.5) - height
            color: "transparent"

            Art {
                anchors.fill: parent
                anchors.margins: -Units.gu(0.9)
                source: overlay.artDir + "menu-background.png"
                border { left: 24; top: 24; right: 24; bottom: 24 }
            }

            MouseArea { anchors.fill: parent }

            ListView {
                id: list
                objectName: dropDown.objectName + "List"
                x: Units.gu(0.8)
                y: Units.gu(0.8)
                width: parent.width - 2 * x
                height: parent.height - 2 * y
                clip: true
                interactive: contentHeight > height
                boundsBehavior: Flickable.StopAtBounds
                model: dropDown.rows
                onVisibleChanged: if (visible) positionViewAtBeginning()
                delegate: Rectangle {
                    objectName: dropDown.rowName + modelData.code
                    width: ListView.view ? ListView.view.width : 0
                    height: Units.gu(5)
                    color: rowTap.pressed ? "#40000000" : "transparent"
                    // The rule under a row: dark, and a light one below it
                    Rectangle {
                        visible: index < dropDown.rows.length - 1
                        y: parent.height - 2 * height
                        width: parent.width
                        height: Math.max(1, Units.gu(0.1))
                        color: "#adadad"
                    }
                    Rectangle {
                        visible: index < dropDown.rows.length - 1
                        y: parent.height - height
                        width: parent.width
                        height: Math.max(1, Units.gu(0.1))
                        color: "#ececec"
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        x: Units.gu(1.2)
                        text: modelData.name
                        color: overlay.textColor
                        font.pixelSize: Units.gu(1.9)
                    }
                    MouseArea { id: rowTap; anchors.fill: parent; onClicked: dropDown.chosen(modelData.code) }
                }
            }

            // There is more than is in view
            Rectangle {
                objectName: dropDown.objectName + "ScrollBar"
                visible: list.interactive
                anchors.right: parent.right
                anchors.rightMargin: Units.gu(0.3)
                y: list.y + list.visibleArea.yPosition * list.height
                width: Units.gu(0.5)
                height: list.visibleArea.heightRatio * list.height
                radius: width / 2
                color: "#aeaeb2"
            }
        }
    }

    // Declared after the sheet so that they paint above it. Added up rather
    // than mapped, to follow the sheet while it still slides.
    DropDown {
        objectName: "circleSearchLanguages"
        visible: overlay.langPickerOpen
        rows: overlay.languages.filter(function (language) { return language.code !== overlay.sourceLang; })
        rowName: "circleSearchTo_"
        buttonRight: sheetColumn.x + actions.x + translateButton.x + translateButton.width
        buttonTop: sheet.y + sheetColumn.y + actions.y + translateButton.y
        onChosen: (code) => overlay._setTarget(code)
        onDismissed: overlay.langPickerOpen = false
    }
    DropDown {
        objectName: "circleSearchPicker"
        visible: overlay.searchPickerOpen
        rows: [{ code: "text", name: "Text" }, { code: "image", name: "Image" }]
        rowName: "circleSearchFor_"
        readonly property Item button: overlay.searchButton || primaryButton
        buttonLeft: sheetColumn.x + actions.x + button.x
        buttonTop: sheet.y + sheetColumn.y + actions.y + button.y
        onChosen: (code) => overlay._searchFor(code)
        onDismissed: overlay.searchPickerOpen = false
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
