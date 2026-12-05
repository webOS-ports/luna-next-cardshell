import QtQuick 2.0
import QtTest 1.0

import "../qml"

/*
 * A PDK title in front holds the screen upright: webOS never turned one
 * (AppOrientationLock). Any other application, and the shell's own UI, turn
 * with the phone as before.
 */
TestCase {
    name: "AppOrientationLock"

    // Application types as getAppInfo would give them; an id missing here
    // could not be found out (done(null)).
    property var types: ({ "com.jakyl.tilestorm": "pdk",
                           "com.palm.app.email": "web",
                           "org.webosports.app.settings": "" })
    property var asked: []
    // Answers held back, to answer later: [id, done] pairs.
    property bool holdAnswers: false
    property var held: []

    function fakeLookUp(id, done) {
        asked.push(id);
        if (holdAnswers) {
            held.push([id, done]);
            return;
        }
        done(types.hasOwnProperty(id) ? types[id] : null);
    }

    Item { id: pdkWindow; property string appId: "com.jakyl.tilestorm" }
    Item { id: webWindow; property string appId: "com.palm.app.email" }
    Item { id: noTypeWindow; property string appId: "org.webosports.app.settings" }
    Item { id: unknownWindow; property string appId: "com.example.gone" }
    Item { id: noIdWindow }

    Component {
        id: lockComponent
        AppOrientationLock { }
    }

    Item {
        id: screen
        width: 400
        height: 800

        OrientationHelper { id: helper }
    }

    property AppOrientationLock lock: null

    function init() {
        asked = [];
        held = [];
        holdAnswers = false;
        lock = createTemporaryObject(lockComponent, this, { "lookUp": fakeLookUp });
        verify(lock !== null);
        helper.appAngle = -1;
        helper.setLocked(false);
    }

    function test_nothing_in_front() {
        compare(lock.angle, -1);
        compare(asked.length, 0);
    }

    function test_a_pdk_title_holds_it_upright() {
        lock.window = pdkWindow;
        compare(lock.angle, 0);
        compare(asked, ["com.jakyl.tilestorm"]);
    }

    function test_other_applications_leave_it() {
        lock.window = webWindow;
        compare(lock.angle, -1);
        lock.window = noTypeWindow;
        compare(lock.angle, -1);
        lock.window = noIdWindow;
        compare(lock.angle, -1);
        compare(asked, ["com.palm.app.email", "org.webosports.app.settings"]);
    }

    function test_released_when_it_leaves_the_front() {
        lock.window = pdkWindow;
        compare(lock.angle, 0);
        lock.window = null;
        compare(lock.angle, -1);
        lock.window = webWindow;
        compare(lock.angle, -1);
        lock.window = pdkWindow;
        compare(lock.angle, 0);
    }

    function test_each_application_asked_about_once() {
        lock.window = pdkWindow;
        lock.window = webWindow;
        lock.window = pdkWindow;
        lock.window = webWindow;
        compare(asked, ["com.jakyl.tilestorm", "com.palm.app.email"]);
    }

    function test_asked_again_when_it_could_not_be_found_out() {
        lock.window = unknownWindow;
        compare(lock.angle, -1);
        lock.window = null;
        lock.window = unknownWindow;
        compare(asked, ["com.example.gone", "com.example.gone"]);
    }

    function test_upright_once_the_answer_comes() {
        holdAnswers = true;
        lock.window = pdkWindow;
        compare(lock.angle, -1);
        // in front again before the answer: not asked twice
        lock.window = null;
        lock.window = pdkWindow;
        compare(asked, ["com.jakyl.tilestorm"]);
        held[0][1]("pdk");
        compare(lock.angle, 0);
    }

    function test_an_answer_for_one_gone_by_is_kept() {
        holdAnswers = true;
        lock.window = pdkWindow;
        lock.window = webWindow;
        held[0][1]("pdk");                  // the title is no longer in front
        compare(lock.angle, -1);
        held[1][1]("web");
        compare(lock.angle, -1);
        lock.window = pdkWindow;
        compare(lock.angle, 0);
        compare(asked.length, 2);
    }

    // OrientationHelper's DeviceOrientation, which has no id outside it.
    function sensor() {
        for (var i = 0; i < helper.data.length; ++i) {
            var child = helper.data[i];
            if (child && typeof child.sample === "function" && child.settleInterval !== undefined)
                return child;
        }
        return null;
    }

    function hold(angle) {
        var g = 9.80665;
        var s = sensor();
        if (angle === 0) s.sample(0, g, 0);
        else if (angle === 90) s.sample(-g, 0, 0);
        else if (angle === 180) s.sample(0, -g, 0);
        else s.sample(g, 0, 0);
        tryCompare(s, "angle", angle);
    }

    function test_the_screen_stays_upright_while_held_sideways() {
        hold(0);
        helper.appAngle = 0;
        hold(90);
        compare(helper.orientationAngle, 0);
        hold(270);
        compare(helper.orientationAngle, 0);
        helper.appAngle = -1;               // the title left the front
        tryCompare(helper, "orientationAngle", 270);
        hold(0);
        tryCompare(helper, "orientationAngle", 0);
    }

    function test_it_goes_before_a_lock_and_a_key() {
        hold(90);
        tryCompare(helper, "orientationAngle", 90);
        helper.setLocked(true);             // a finger down, sideways
        helper.appAngle = 0;
        compare(helper.orientationAngle, 0);
        helper.setLocked(false);
        compare(helper.orientationAngle, 0);
        helper.setOrientation(180);         // F8
        compare(helper.orientationAngle, 0);
        helper.appAngle = -1;
        compare(helper.orientationAngle, 180);
        hold(0);
        tryCompare(helper, "orientationAngle", 0);
    }

    function test_the_shell_wires_it() {
        // LuneOSViewRoot hands the window in front to the lock and its angle
        // to the helper; a quick look that both bindings are there.
        var xhr = new XMLHttpRequest();
        xhr.open("GET", Qt.resolvedUrl("../qml/LuneOSViewRoot.qml"), false);
        xhr.send();
        var text = xhr.responseText;
        verify(/AppOrientationLock\s*\{[^}]*window:\s*foregroundView\.currentItem/.test(text));
        verify(/appAngle:\s*appOrientationLock\.angle/.test(text));
    }
}
