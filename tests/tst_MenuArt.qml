import QtQuick 2.0
import QtTest 1.0
import LunaNext.Common 0.1

import "../qml/StatusBar/SystemMenu"
import "../qml/LockScreen"

/*
 * The menu and the lock pads draw webOS's art through ArtBorderImage: it has
 * to be found from there, at webOS's size.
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

    SystemMenu { id: systemMenu }
    PinPasswordLock { id: pin }
    PatternLock { id: pattern }

    TestCase {
        name: "MenuArt"
        when: windowShown

        function background(item) {
            for (var i = 0; i < item.children.length; i++)
                if (item.children[i].border !== undefined && item.children[i].source !== undefined)
                    return item.children[i];
            fail("no background");
        }

        function test_background_data() {
            return [
                { tag: "system menu", item: systemMenu, image: "menu-dropdown-bg.png" },
                { tag: "PIN pad", item: pin, image: "popup-bg.png" },
                { tag: "pattern", item: pattern, image: "popup-bg.png" }
            ];
        }

        function test_background(data) {
            var art = background(data.item);
            verify(art.source.toString().indexOf(data.image) > 0);
            tryCompare(art, "status", Image.Ready);
            var image = art.children[0];
            fuzzyCompare(image.scale, Units.gu(100) / 1000, 0.01);
            fuzzyCompare(image.width * image.scale, art.width, 0.5);
            fuzzyCompare(image.height * image.scale, art.height, 0.5);
        }

        function test_longDateFits() {
            function dateOf(item) {
                if (item.localeName !== undefined && item.updateText)
                    return item;
                for (var i = 0; i < item.children.length; i++) {
                    var found = dateOf(item.children[i]);
                    if (found)
                        return found;
                }
                return null;
            }
            var width = systemMenu.width;
            systemMenu.width = Units.gu(30);
            var date = dateOf(systemMenu);
            verify(date !== null);
            var text = date.content;
            text.text = "segunda-feira, 20 de dezembro de 2027";
            tryVerify(function() { return text.contentWidth > 0 && text.contentWidth <= date.width - 2 * date.ident + 1; });
            compare(text.truncated, false);
            date.updateText();
            systemMenu.width = width;
        }

        // LockScreen's buttons, not the ones in Utils.
        function test_buttons() {
            var found = 0;
            function look(item) {
                if (item.affirmative !== undefined) {
                    compare(item.inactiveOpacity, 1.0);
                    found++;
                }
                for (var i = 0; i < item.children.length; i++)
                    look(item.children[i]);
            }
            look(pin);
            compare(found, 2);
        }
    }
}
