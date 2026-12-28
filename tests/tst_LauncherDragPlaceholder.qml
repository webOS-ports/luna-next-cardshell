import QtQuick 2.15
import QtTest 1.0

import "../qml/LaunchBar"

/*
 * An icon picked up in the launcher leaves a placeholder where it was, to
 * keep its place in the grid. webOS left that place empty; it must not be
 * drawn as an app with no icon (the generic LuneOS logo, and in edit mode
 * its frame).
 */
Item {
    id: root
    width: 800; height: 600

    ListModel {
        id: apps
        signal appsModelRefreshed()
        // "id" cannot be a ListElement role
        Component.onCompleted: {
            append({ id: "com.palm.app.email", title: "Email", icon: "", category: "" });
            append({ id: "com.palm.app.calendar", title: "Calendar", icon: "", category: "" });
        }
    }

    FullLauncher {
        id: launcher
        width: 800; height: 600
        commonAppsModel: apps
    }

    TestCase {
        name: "LauncherDragPlaceholder"
        when: windowShown

        function find(item, test) {
            if (test(item))
                return item;
            var kids = item.children || [];
            for (var i = 0; i < kids.length; ++i) {
                var found = find(kids[i], test);
                if (found)
                    return found;
            }
            return null;
        }
        function icon(id) {
            return find(launcher, function(o) { return o.modelId === id && o.visible && !o.draggingActive && o.modelIndex >= 0; });
        }

        function test_the_dragged_icons_place_stays_empty() {
            launcher.state = "visible";
            tryVerify(function() { return !!icon("com.palm.app.calendar"); }, 3000);
            wait(500);  // the launcher opening
            launcher.isEditionActive = true;
            wait(50);
            var calendar = icon("com.palm.app.calendar");
            var from = calendar.mapToItem(launcher, launcher.webOSCellWidth / 2, launcher.webOSCellHeight / 2);
            mousePress(launcher, from.x, from.y);
            for (var i = 1; i <= 6; ++i) { mouseMove(launcher, from.x + i * 4, from.y + i * 2); wait(16); }
            wait(150);
            // the grid's row with no app in it
            var placeholder = find(launcher, function(o) { return o.modelId === "" && o.modelIndex >= 0 && o.draggingActive === false; });
            verify(!!placeholder, "no placeholder in the grid");
            verify(!placeholder.visible, "the placeholder is drawn");
            mouseRelease(launcher, from.x + 24, from.y + 12);
            wait(300);
            launcher.isEditionActive = false;
        }
    }
}
