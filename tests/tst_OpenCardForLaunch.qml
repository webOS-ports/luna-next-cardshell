import QtQuick 2.0
import QtTest 1.0
import WebOSCoreCompositor 1.0

import "../qml/CardView"
import "../qml/WindowStateStub.js" as WindowState

/*
 * A launch of an application that has a card opens that card at once
 * (CardView.openCardForLaunch, called by the launcher before it would go to
 * the card view). It used to go to the card view and wait for WAM to raise the
 * window, and for the card that had been open WAM raised nothing: a tap on
 * Messaging's toast over Messaging left its card in the stack.
 *
 * Run against luneos-components' compositor mock, as tst_RaiseOnLaunch is.
 */
TestCase {
    name: "OpenCardForLaunch"
    width: 480
    height: 800

    Compositor { id: compositor }

    Item {
        id: windowManager
        property int nbRegisteredTapActionsBeforeTap: 0
        signal switchToMaximize(Item window)
        signal switchToFullscreen(Item window)
        signal switchToCardView()
        signal switchToLauncherView()
        signal backAction(int modifiers)
        signal switchToLockscreen()
        signal switchToDockMode()
        function isScreenLocked() { return false; }
    }

    Item {
        id: gestureArea
        signal tapGesture()
        signal swipeUpGesture(int modifiers)
        signal swipeLeftGesture(int modifiers)
        signal swipeDownGesture(int modifiers)
    }

    CardView {
        id: cardView
        width: 480
        height: 800
        compositorInstance: compositor
        gestureAreaInstance: gestureArea
        windowManagerInstance: windowManager
    }

    SignalSpy { id: toCardView; target: windowManager; signalName: "switchToCardView" }

    function openCard(appId) {
        compositor.createFakeWindow("DummyWindow", { id: appId });
        var window = compositor.surfaceModel.get(compositor.surfaceModel.count - 1).obj;
        // A new card is selected, and so opened, 10 ms after it is inserted.
        tryCompare(cardView, "state", "maximizedCard");
        tryVerify(function() { return cardView.currentActiveWindow() === window; });
        return window;
    }

    function init() {
        toCardView.clear();
    }

    function cleanup() {
        while (compositor.surfaceModel.count > 0)
            compositor.closeWindow(compositor.surfaceModel.get(0).obj);
        windowManager.switchToCardView();
    }

    // The toast over its own application: the card stays open, and nothing
    // sends it to the card view on the way.
    function test_open_card_stays_open() {
        var window = openCard("org.test.messaging");
        toCardView.clear();

        verify(cardView.openCardForLaunch("org.test.messaging"));
        compare(cardView.state, "maximizedCard");
        compare(cardView.currentActiveWindow(), window);
        compare(toCardView.count, 0);
    }

    // The toast from the card view: the card comes out of the stack.
    function test_carded_card_is_opened() {
        var window = openCard("org.test.messaging");
        cardView.setCurrentCardState(WindowState.Carded);
        compare(cardView.state, "cardList");

        verify(cardView.openCardForLaunch("org.test.messaging"));
        compare(cardView.state, "maximizedCard");
        compare(cardView.currentActiveWindow(), window);
    }

    // The toast over another application.
    function test_card_comes_over_another() {
        var messaging = openCard("org.test.messaging");
        var calendar = openCard("org.test.calendar");
        compare(cardView.currentActiveWindow(), calendar);

        verify(cardView.openCardForLaunch("org.test.messaging"));
        compare(cardView.state, "maximizedCard");
        compare(cardView.currentActiveWindow(), messaging);
    }

    // An application that is not running is left to the launch: nothing
    // changes here, and the launcher goes on to the card view as before.
    function test_no_card_is_left_to_the_launch() {
        var calendar = openCard("org.test.calendar");

        verify(!cardView.openCardForLaunch("org.test.messaging"));
        compare(cardView.state, "maximizedCard");
        compare(cardView.currentActiveWindow(), calendar);

        verify(!cardView.openCardForLaunch(""));
        verify(!cardView.openCardForLaunch(undefined));
    }
}
