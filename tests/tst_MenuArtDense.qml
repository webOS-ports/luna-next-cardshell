import QtQuick 2.0
import QtTest 1.0
import LunaNext.Common 0.1

/*
 * tst_MenuArt runs with webOS's own grid unit, where an image pixel drawn to a
 * screen pixel is right. Here the grid unit is another one, as on most devices.
 */
Item {
    id: root
    width: 800
    height: 1280

    // What the status bar gives the menus. Short, so that the menu scrolls.
    property int availableHeight: 400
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

    // Loaded once the profile is set
    Loader { id: menu }
    Loader { id: field }

    TestCase {
        name: "MenuArtDense"
        when: windowShown

        function initTestCase() {
            Settings.setProfile("n7");
            verify(Units.gu(10) !== 100);
            menu.setSource("../qml/StatusBar/SystemMenu/SystemMenu.qml");
            field.setSource("../qml/LockScreen/PasswordField.qml", { isPIN: false, width: Units.gu(31.6) });
            compare(menu.status, Loader.Ready);
            compare(field.status, Loader.Ready);
        }

        // Every item drawing that image
        function art(item, image) {
            var found = [];
            if (item.border !== undefined && item.source !== undefined
                    && item.source.toString().indexOf(image) >= 0)
                found.push(item);
            for (var i = 0; i < item.children.length; i++)
                found = found.concat(art(item.children[i], image));
            return found;
        }

        // The menu's image has 10 clear pixels at each side, and the fades end
        // one inside of it: wider, they stick out of the menu.
        function test_fadesStayInsideTheMenu() {
            ["top", "bottom"].forEach(function(end) {
                var fades = art(menu.item, "menu-dropdown-scrollfade-" + end + ".png");
                verify(fades.length > 0);
                var x = fades[0].mapToItem(menu.item, 0, 0).x;
                fuzzyCompare(x, Units.gu(1.1), 1.01);
                fuzzyCompare(x + fades[0].width, menu.item.width - Units.gu(1.1), 1.01);
            });
        }

        // Redrawn at four times webOS's size
        function test_passwordField() {
            var image = art(field.item, "password-lock-field.png")[0].children[0];
            tryCompare(image, "status", Image.Ready);
            fuzzyCompare(image.sourceSize.width * image.scale, Units.gu(31), 1);
            fuzzyCompare(image.width * image.scale, field.item.width, 0.5);
            fuzzyCompare(image.height * image.scale, field.item.height, 0.5);
            fuzzyCompare(image.border.left * image.scale, Units.gu(3), 1);
        }
    }
}
