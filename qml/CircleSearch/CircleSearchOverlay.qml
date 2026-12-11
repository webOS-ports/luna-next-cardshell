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

/*!
 * Circle Search overlay: freeze the screen, let the user circle a region, OCR
 * the circled crop through com.webos.service.circlesearch and offer actions on
 * the recognised text (copy, translate, web search, open a link, dial a
 * number). Modal over a frozen copy of whatever was on screen; closing drops
 * straight back to it.
 *
 * P1 (text) only: object/visual search is a later, opt-in backend. Stage-2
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
    //! The circled region in captured-image pixels, kept so a visual search can
    //! reuse the exact crop OCR used (set by _recogniseSelection).
    property var selectionRect: null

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

    //! Translation target language code. On open it is loaded from a saved
    //! preference (circleSearchTranslateLang, written by the picker and by the
    //! Settings app) and, failing that, from the device language — so circled
    //! foreign text lands in the language the user reads, as Android's Circle to
    //! Search does. The picker saves the preference, so the choice persists
    //! across sessions and reboots.
    property string targetLang: "en"
    property bool langPickerOpen: false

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
        if (!overlay.screenShooter) {
            console.warn("CircleSearch: no ScreenShooter, cannot invoke");
            return;
        }
        overlay.recognisedText = "";
        overlay.displayText = "";
        overlay.translatedShown = false;
        overlay.langPickerOpen = false;
        overlay.statusText = "";
        overlay.selectionRect = null;
        overlay.isIdentify = false;
        strokeCanvas.reset();
        overlay.phase = "capturing";

        // Learn what the backend can do, to decide which actions to offer by the
        // time the result sheet appears (Translate, Identify).
        ocrService.call("luna://com.webos.service.circlesearch/getStatus", "{}",
            function (message) {
                try {
                    var s = JSON.parse(message.payload);
                    overlay.translateConfigured = !!s.translateConfigured;
                    overlay.visionConfigured = !!s.visionConfigured;
                } catch (e) {
                    overlay.translateConfigured = false;
                    overlay.visionConfigured = false;
                }
            },
            function (message) { overlay.translateConfigured = false; overlay.visionConfigured = false; });

        // Load the translate target: the saved preference if the user has ever
        // picked one, else the device language (Settings > Language). Best-
        // effort — if the read fails we keep the current target.
        ocrService.call("luna://com.palm.systemservice/getPreferences",
            "{\"keys\":[\"locale\",\"circleSearchTranslateLang\"]}",
            function (message) {
                try {
                    var r = JSON.parse(message.payload);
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
        var name = "circlesearch-frame-" + Date.now() + ".png";
        var path = overlay.screenShooter.capture(name);
        if (!path || path.length === 0) {
            overlay.statusText = "This screen can't be searched.";
            overlay.phase = "error";
            return;
        }
        overlay.framePath = path;
        // Cache-bust so a second invocation does not show the previous frame.
        frozen.source = "file://" + path + "?t=" + Date.now();
    }

    function close() {
        overlay.phase = "idle";
        frozen.source = "";
        strokeCanvas.reset();
        // The frozen frame is kept alive across OCR + Identify (deleteAfter is
        // false now), so drop it here when the overlay goes away.
        if (overlay.framePath && overlay.framePath.length > 0) {
            ocrService.call("luna://com.webos.service.circlesearch/discardFrame",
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
        anchors.fill: parent
        color: "black"
        opacity: overlay.phase === "selecting" ? 0.25 : 0.45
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
            ctx.strokeStyle = "#4c8bf5";
            ctx.globalAlpha = 0.9;
            ctx.beginPath();
            ctx.moveTo(points[0].x, points[0].y);
            for (let i = 1; i < points.length; i++)
                ctx.lineTo(points[i].x, points[i].y);
            ctx.stroke();
        }
    }

    MouseArea {
        id: strokeInput
        anchors.fill: parent
        enabled: overlay.phase === "selecting"
        preventStealing: true

        onPressed: (mouse) => { strokeCanvas.reset(); strokeCanvas.drawing = true; strokeCanvas.addPoint(mouse.x, mouse.y); }
        onPositionChanged: (mouse) => { if (strokeCanvas.drawing) strokeCanvas.addPoint(mouse.x, mouse.y); }
        onReleased: {
            strokeCanvas.drawing = false;
            overlay._recogniseSelection();
        }
    }

    // --- hint while selecting ----------------------------------------------

    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: Units.gu(4)
        visible: overlay.phase === "selecting" && strokeCanvas.points.length === 0
        text: "Circle anything to search"
        color: "white"
        font.pixelSize: Units.gu(2.2)
        style: Text.Outline
        styleColor: "#80000000"
    }

    // --- recognition --------------------------------------------------------

    function _recogniseSelection() {
        // Need a real area, not a stray tap.
        var w = strokeCanvas.maxX - strokeCanvas.minX;
        var h = strokeCanvas.maxY - strokeCanvas.minY;
        if (strokeCanvas.points.length < 3 || w < Units.gu(2) || h < Units.gu(2)) {
            strokeCanvas.reset();
            return;
        }

        // Overlay (item) pixels -> captured-image pixels.
        var sx = frozen.sourceSize.width > 0 ? frozen.sourceSize.width / overlay.width : 1;
        var sy = frozen.sourceSize.height > 0 ? frozen.sourceSize.height / overlay.height : 1;
        var rect = {
            "x": Math.round(strokeCanvas.minX * sx),
            "y": Math.round(strokeCanvas.minY * sy),
            "w": Math.round(w * sx),
            "h": Math.round(h * sy)
        };
        // Keep the crop so Identify can reuse the exact region (frame kept alive;
        // deleteAfter is false and close() drops it via discardFrame).
        overlay.selectionRect = rect;

        overlay.phase = "recognizing";
        ocrService.call("luna://com.webos.service.circlesearch/recognizeText",
            JSON.stringify({ "path": overlay.framePath, "rect": rect, "deleteAfter": false }),
            function (message) {
                var r = JSON.parse(message.payload);
                if (!r.returnValue) {
                    overlay.statusText = r.errorText || "Couldn't read that.";
                    overlay.phase = "error";
                    return;
                }
                var text = (r.text || "").trim();
                if (text.length === 0) {
                    // No text — if visual search is available, identify the image
                    // instead of dead-ending (circle a photo -> "what is this").
                    if (overlay.visionConfigured) {
                        overlay._identify();
                    } else {
                        overlay.statusText = "No text found in that area.";
                        overlay.phase = "error";
                    }
                    return;
                }
                overlay.recognisedText = text;
                overlay.displayText = text;
                overlay.translatedShown = false;
                overlay.isIdentify = false;
                overlay.phase = "result";
            },
            function (message) {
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
        ocrService.call("luna://com.webos.service.circlesearch/visualSearch",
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
        overlay._toast("Copied");
        overlay.close();
    }

    // Launch the user's default web search (the engine chosen in Just Type /
    // browser prefs, held by com.palm.universalsearch) rather than a hard-wired
    // one. Falls back to Google if that service cannot be reached.
    function _search(text) {
        ocrService.call("luna://com.palm.universalsearch/getUniversalSearchList", "{}",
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
        appLauncher.launch("org.webosports.app.atlas", { "target": url });
        overlay.close();
    }

    function _openUri(uri) {
        appLauncher.launch("org.webosports.app.atlas", { "target": uri });
        overlay.close();
    }

    function _dial(number) {
        appLauncher.launch("org.webosports.app.phone", { "target": "tel:" + number });
        overlay.close();
    }

    // Always translates the pristine recognised text (never a prior
    // translation) into overlay.targetLang; source is auto-detected.
    function _translate(text) {
        overlay.phase = "recognizing";
        ocrService.call("luna://com.webos.service.circlesearch/translate",
            JSON.stringify({ "text": text, "source": "auto", "target": overlay.targetLang }),
            function (message) {
                var r = JSON.parse(message.payload);
                if (!r.returnValue) {
                    overlay.statusText = r.errorText || "Couldn't translate that.";
                    overlay.phase = "error";
                    return;
                }
                overlay.displayText = r.translatedText;
                overlay.translatedShown = true;
                overlay.phase = "result";
            },
            function (message) {
                overlay.statusText = "Translation service is unavailable.";
                overlay.phase = "error";
            });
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
    // across sessions and reboots, close the picker, and re-translate in place
    // if a translation is already on screen.
    function _setTarget(code) {
        overlay.targetLang = code;
        overlay.langPickerOpen = false;
        ocrService.call("luna://com.palm.systemservice/setPreferences",
            JSON.stringify({ "circleSearchTranslateLang": code }),
            function (message) { }, function (message) { });
        if (overlay.translatedShown)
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
    Column {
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
            text: "Searching…"
            color: "white"
            font.pixelSize: Units.gu(2.4)
        }
    }

    MouseArea {
        // Tap outside the sheet, or anywhere in the error state, dismisses.
        anchors.fill: parent
        enabled: overlay.phase === "result" || overlay.phase === "error"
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
        width: btnLabel.implicitWidth + Units.gu(3)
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

    Rectangle {
        id: sheet
        anchors.left: parent.left
        anchors.right: parent.right
        height: Math.min(parent.height * 0.5, sheetColumn.implicitHeight + Units.gu(4))
        color: "#1e1e1e"
        radius: Units.gu(1.5)
        visible: overlay.phase === "result" || overlay.phase === "error"

        // The virtual gesture area owns the bottom strip of the screen. Reserve
        // its full depth (strip height plus any notch inset below it) so the
        // sheet rises to just above it rather than over it — taps on the buttons
        // are never read as gestures, and the back-swipe stays reachable.
        property real gestureReserve: overlay.gestureArea
            ? Math.max(0, overlay.height - overlay.gestureArea.y) : 0
        y: visible ? parent.height - height - gestureReserve : parent.height
        Behavior on y { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

        // While actions are shown, swallow taps so a stray one does not dismiss
        // the sheet. In the error state there is nothing to act on, so let a tap
        // anywhere close it — as the back gesture and a tap outside already do.
        MouseArea {
            anchors.fill: parent
            onClicked: if (overlay.phase === "error") overlay.close()
        }

        Column {
            id: sheetColumn
            anchors.fill: parent
            anchors.margins: Units.gu(2)
            spacing: Units.gu(1.5)

            Text {
                width: parent.width
                visible: overlay.phase === "result" && overlay.isIdentify && !overlay.translatedShown
                text: "Looks like"
                color: "#aaaaaa"
                font.pixelSize: Units.gu(1.7)
            }

            Text {
                width: parent.width
                text: overlay.phase === "error" ? overlay.statusText : overlay.displayText
                color: "white"
                wrapMode: Text.Wrap
                maximumLineCount: 6
                elide: Text.ElideRight
                font.pixelSize: Units.gu(2)
            }

            // Translation target: a label, a tappable language chip (opens the
            // picker), and — once translated — a way back to the original.
            Row {
                width: parent.width
                spacing: Units.gu(1)
                visible: overlay.phase === "result" && overlay.translateConfigured

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: overlay.translatedShown ? "Translated to" : "Translate to"
                    color: "#aaaaaa"
                    font.pixelSize: Units.gu(1.7)
                }
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    height: Units.gu(4)
                    width: chipRow.implicitWidth + Units.gu(2)
                    radius: Units.gu(0.6)
                    color: chipTap.pressed ? "#515153" : "#3a3a3c"
                    Row {
                        id: chipRow
                        anchors.centerIn: parent
                        spacing: Units.gu(0.5)
                        Text { text: overlay._langName(overlay.targetLang); color: "white"; font.pixelSize: Units.gu(1.7) }
                        Text { text: "▾"; color: "white"; font.pixelSize: Units.gu(1.7) }
                    }
                    MouseArea { id: chipTap; anchors.fill: parent; onClicked: overlay.langPickerOpen = true }
                }
                Item { width: Units.gu(0.5); height: 1 }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: overlay.translatedShown
                    text: "Show original"
                    color: "#4c8bf5"
                    font.pixelSize: Units.gu(1.7)
                    MouseArea {
                        anchors.fill: parent
                        onClicked: { overlay.displayText = overlay.recognisedText; overlay.translatedShown = false; }
                    }
                }
            }

            Flow {
                width: parent.width
                spacing: Units.gu(1.5)
                visible: overlay.phase === "result"

                ActionButton {
                    primary: true
                    label: overlay._firstUrl(overlay.recognisedText) !== "" ? "Open"
                         : overlay._firstPhone(overlay.recognisedText) !== "" ? "Call" : "Search"
                    onActivated: {
                        var url = overlay._firstUrl(overlay.recognisedText);
                        var phone = overlay._firstPhone(overlay.recognisedText);
                        if (url !== "") overlay._openUri(url);
                        else if (phone !== "") overlay._dial(phone);
                        else overlay._search(overlay.recognisedText);
                    }
                }
                ActionButton { label: "Copy"; onActivated: overlay._copy(overlay.displayText) }
                ActionButton { label: "Translate"; visible: overlay.translateConfigured; onActivated: overlay._translate(overlay.recognisedText) }
                // Visual search of the same circled region. Offered when a vision
                // backend is configured and this result is not already an identify.
                ActionButton { label: "Identify"; visible: overlay.visionConfigured && !overlay.isIdentify; onActivated: overlay._identify() }
                // Only offered when the primary action is not already a plain
                // web search — i.e. when the text held a link or number, so the
                // primary opened/dialled it. Otherwise it would duplicate it.
                ActionButton {
                    label: "Search Web"
                    visible: overlay._firstUrl(overlay.recognisedText) !== "" || overlay._firstPhone(overlay.recognisedText) !== ""
                    onActivated: overlay._search(overlay.recognisedText)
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

    // Back key / gesture: dismiss rather than leak to the frozen app underneath.
    Keys.onReleased: (event) => {
        if (event.key === Qt.Key_Back || event.key === Qt.Key_Escape) {
            if (overlay.langPickerOpen)
                overlay.langPickerOpen = false;
            else
                overlay.close();
            event.accepted = true;
        }
    }
}
