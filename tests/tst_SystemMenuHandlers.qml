import QtQuick 2.0
import QtTest 1.0

import "../qml/StatusBar/SystemMenu"

/*
 * The system menus' handlers for their parts' signals. Qt 6 warns about a
 * handler that uses a signal's parameter without declaring it ("Parameter
 * "delayMs" is not declared"), once each time the handler runs, and a later
 * Qt drops the injection. Every part's signal with a parameter is emitted
 * here into both menus, the classic one and the new one, and a warning
 * fails the test. So does a slider's own handlers' mouse, dragged.
 *
 * And a drawer (Wi-Fi, Bluetooth, VPN, SIM) opens to the height of what is
 * in it. Taken from its own childrenRect, that height looped as it opened
 * ("Binding loop detected for property "height"").
 */
Item {
    id: root
    width: 480
    height: 800

    // What the status bar gives the menus.
    property int availableHeight: 800
    property QtObject airplaneModeService: QtObject {
        property bool active: false
        property bool inProgress: false
        property string modeText: "Turn on Airplane Mode"
    }
    property QtObject preferences: QtObject {
        property bool rotationLock: false
        property bool rotationInvalid: false
        property int rotationLockAngle: 0
        property string locale: "en_us"
    }
    property QtObject launcherInstance: QtObject {
        function launchApplication(id, params) { }
    }

    Component {
        id: classicComponent
        SystemMenu { width: 400; height: 700 }
    }

    Component {
        id: newComponent
        NewDeviceMenu { currentTab: "wifi" }
    }

    Component {
        id: drawerComponent
        Drawer {
            width: 300
            drawerHeader: MenuListEntry { content: Item { width: 300; height: 20 } }
            drawerBody: Column {
                width: parent.width
                property alias rows: rowRepeater.model
                Repeater {
                    id: rowRepeater
                    model: 2
                    Item { width: parent.width; height: 40 }
                }
            }
        }
    }

    Component {
        id: sliderComponent
        Slider { width: 300 }
    }

    SignalSpy {
        id: sliderSpy
        signalName: "valueChanged"
    }

    TestCase {
        name: "SystemMenuHandlers"
        when: windowShown

        function init() {
            failOnWarning(/is not declared|TypeError|ReferenceError/);
        }

        // Every object under (and with) item that has a function by that name.
        function itemsWith(item, name, found) {
            found = found || [];
            if (typeof item[name] === "function")
                found.push(item);
            // data, not children: a Timer is no Item.
            var children = item.data || [];
            for (var i = 0; i < children.length; i++)
                if (found.indexOf(children[i]) < 0)
                    itemsWith(children[i], name, found);
            return found;
        }

        // Each signal, its parameters, and how many of a menu's parts have it
        // at the least: a part missed would test nothing.
        function test_signals_data() {
            return [
                { tag: "classic menuCloseRequest", menu: classicComponent, signal: "menuCloseRequest", args: [1], least: 4 },
                { tag: "classic requestViewAdjustment", menu: classicComponent, signal: "requestViewAdjustment", args: [0], least: 4 },
                { tag: "classic flickOverride", menu: classicComponent, signal: "flickOverride", args: [false], least: 2 },
                { tag: "classic setFlickOverride", menu: classicComponent, signal: "setFlickOverride", args: [false], least: 2 },
                { tag: "classic valueChanged", menu: classicComponent, signal: "valueChanged", args: [0.5, true], least: 2 },
                { tag: "new flickOverride", menu: newComponent, signal: "flickOverride", args: [false], least: 4 },
                { tag: "new adjusted", menu: newComponent, signal: "adjusted", args: [0.5, true], least: 4 },
                { tag: "new setFlickOverride", menu: newComponent, signal: "setFlickOverride", args: [false], least: 4 },
                { tag: "new valueChanged", menu: newComponent, signal: "valueChanged", args: [0.5, true], least: 4 }
            ];
        }

        function test_signals(data) {
            var menu = createTemporaryObject(data.menu, root);
            verify(menu);
            var parts = itemsWith(menu, data.signal);
            verify(parts.length >= data.least,
                   data.signal + " on " + parts.length + " parts, not " + data.least);
            for (var i = 0; i < parts.length; i++)
                parts[i][data.signal].apply(parts[i], data.args);
        }

        // A slider (brightness, volume) dragged with the mouse: its own
        // MouseArea's handlers take the mouse event. It reports values as
        // it goes, the last one done.
        function test_a_slider_dragged() {
            var slider = createTemporaryObject(sliderComponent, root);
            sliderSpy.clear();
            sliderSpy.target = slider;
            // The handle, at the slider's starting value of a half.
            mousePress(slider, slider.width / 2, slider.height / 2);
            verify(slider.mouseDownOnHandle, "the press took the handle");
            for (var x = slider.width / 2 + 20; x <= 260; x += 20)
                mouseMove(slider, x, slider.height / 2);
            mouseRelease(slider, 260, slider.height / 2);
            verify(sliderSpy.count > 1, "values reported: " + sliderSpy.count);
            var last = sliderSpy.signalArguments[sliderSpy.count - 1];
            verify(last[1], "the last value is done");
            verify(last[0] > 0.5, "the slider went right: " + last[0]);
        }

        // The classic menu's handlers do what they are asked with the
        // parameter: closing after the delay given, the flick held while a
        // slider is dragged.
        function test_the_parameters_arrive() {
            var menu = createTemporaryObject(classicComponent, root);
            var closers = itemsWith(menu, "menuCloseRequest");
            closers[0].menuCloseRequest(1234);
            var timers = itemsWith(menu, "restart").filter(function(t) { return t.interval === 1234; });
            compare(timers.length, 1, "the close timer took the delay");
            verify(timers[0].running);

            // Brightness and volume are the parts whose flickOverride the
            // menu listens to.
            var flickers = itemsWith(menu, "flickOverride"), wired = 0;
            for (var i = 0; i < flickers.length; i++) {
                flickers[i].flickOverride(true);
                if (!menu.flickableOverride)
                    continue;
                ++wired;
                flickers[i].flickOverride(false);
                compare(menu.flickableOverride, false, "held off again");
            }
            compare(wired, 2, "brightness and volume hold the flick");
        }

        // Open, a drawer is as tall as what is in it, and follows it as it
        // grows (a network found while the Wi-Fi drawer is open); closed,
        // nothing of it shows.
        function test_a_drawer_is_as_tall_as_its_body() {
            failOnWarning(/Binding loop/);
            var drawer = createTemporaryObject(drawerComponent, root);
            var body = drawer.drawerBody.parent;
            drawer.open();
            tryCompare(body, "height", 80);
            drawer.drawerBody.rows = 3;
            tryCompare(body, "height", 120);
            drawer.close();
            tryCompare(body, "height", 0);
            verify(!drawer.isOpen());
        }

        function test_a_drawer_opens_without_a_binding_loop_data() {
            return [ { tag: "classic", menu: classicComponent } ];
        }

        function test_a_drawer_opens_without_a_binding_loop(data) {
            failOnWarning(/Binding loop/);
            var menu = createTemporaryObject(data.menu, root);
            var drawers = itemsWith(menu, "isOpen").filter(function(d) { return typeof d.open === "function"; });
            verify(drawers.length >= 4, "drawers: " + drawers.length);
            for (var i = 0; i < drawers.length; i++) {
                drawers[i].open();
                tryVerify(function() { return drawers[i].isOpen(); });
                wait(400);
                drawers[i].close();
                wait(400);
            }
        }
    }
}
