import QtQuick 2.6
import QtTest 1.1
import LunaNext.Common 0.1

// The lock pads' buttons and the room around them, against webOS's
// UnlockPanel.qml and ActionButton.qml, whose measures are in tenths of a grid
// unit.
Item {
    id: root
    width: 800
    height: 1200

    Loader { id: pad }

    SignalSpy { id: canceled; target: pad.item; signalName: "canceled" }

    TestCase {
        name: "LockButtons"
        when: windowShown

        function find(item, test) {
            var found = test(item) ? [item] : [];
            for (var i = 0; i < item.children.length; i++)
                found = found.concat(find(item.children[i], test));
            return found;
        }

        function button(caption) {
            return find(pad.item, function(i) { return i.caption === caption && i.affirmative !== undefined; })[0];
        }

        function art(item) {
            return find(item, function(i) { return i.border !== undefined && i.density !== undefined; })[0];
        }

        function open(profile, file) {
            pad.source = "";
            Settings.setProfile(profile);
            pad.setSource("../qml/LockScreen/" + file);
            compare(pad.status, Loader.Ready);
            pad.item.visible = true;
            canceled.clear();
        }

        function test_room_data() {
            return [ { tag: "PIN, tp", profile: "tp", file: "PinPasswordLock.qml", pin: true },
                     { tag: "PIN, n7", profile: "n7", file: "PinPasswordLock.qml", pin: true },
                     { tag: "PIN, n5", profile: "n5", file: "PinPasswordLock.qml", pin: true },
                     { tag: "password, n7", profile: "n7", file: "PinPasswordLock.qml", pin: false },
                     { tag: "pattern, n7", profile: "n7", file: "PatternLock.qml" } ];
        }

        function test_room(data) {
            open(data.profile, data.file);
            if (data.pin !== undefined)
                pad.item.isPINEntry = data.pin;
            var cancel = button("Cancel");
            fuzzyCompare(cancel.height, Units.gu(5.2), 0.51);
            var bottom = cancel.mapToItem(pad.item, 0, cancel.height).y;
            fuzzyCompare(pad.item.height - bottom, Units.gu(1.7), 1.01);
            tryCompare(art(cancel), "status", Image.Ready);
        }

        // The image has to be at webOS's size: 52 pixels
        function test_art() {
            open("n7", "PinPasswordLock.qml");
            ["Cancel", "Done"].forEach(function(caption) {
                var image = art(button(caption)).children[0];
                tryCompare(image, "status", Image.Ready);
                fuzzyCompare(image.sourceSize.height * image.scale, Units.gu(5.2), 1);
            });
            verify(art(button("Cancel")).source.toString().indexOf("button-black.png") > 0);
            verify(art(button("Done")).source.toString().indexOf("button-green.png") > 0);
        }

        // Done is faded until something is typed
        function test_fade() {
            open("n7", "PinPasswordLock.qml");
            var done = button("Done");
            compare(art(done).opacity, 0.7);
            compare(art(button("Cancel")).opacity, 1);
            var field = find(pad.item, function(i) { return i.enteredText !== undefined && i.clearAll !== undefined; })[0];
            field.keyInput("1", true);
            compare(art(done).opacity, 1);
            field.clearAll();
            compare(art(done).opacity, 0.7);
        }

        function test_press() {
            open("n7", "PinPasswordLock.qml");
            var cancel = button("Cancel"), done = button("Done");
            mousePress(cancel);
            verify(art(cancel).source.toString().indexOf("button-black-press.png") > 0);
            tryCompare(art(cancel), "status", Image.Ready);
            mouseRelease(cancel);
            verify(art(cancel).source.toString().indexOf("button-black.png") > 0);
            compare(canceled.count, 1);
            // Inactive: does not look pressed
            mousePress(done);
            verify(art(done).source.toString().indexOf("button-green.png") > 0);
            mouseRelease(done);
        }
    }
}
