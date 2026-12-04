import QtQuick 2.0
import LunaNext.Common 0.1

MouseArea {
    id: swipeArea

    //! A tap: pressed and let go without a swipe or a hold. Not clicked(),
    //! which MouseArea already has (clicked(mouse)).
    signal tapped()
    signal swipeCanceled()
    signal swipeUpGesture(int modifiers)
    signal swipeDownGesture(int modifiers)
    signal swipeLeftGesture(int modifiers)
    signal swipeRightGesture(int modifiers)

    /* Gestures are told apart by distance alone, when the finger lifts, as
       webOS 2.2.4's gesture area did (hidd's libhidtouchpanel,
       GestureStateMachineFinger, with /etc/hidd's thresholds; no speed is
       looked at). In Pre3 pixels, scaled as the card shadows are
       (Units.gu(1) / 10):
       - a tap: the finger never went more than 12 px from where it went
         down (tapRadius);
       - up: the finger lifted 27 px or more above the area (the launcher,
         CheckLaunchGesture: released past extendedGestureBound);
       - left or right: 35 px across (back and forward, CheckSwipeGesture's
         BACK and MENU strokeLength);
       - down: 10 px down, more down than across (DOWN strokeLength).
       Before, a swipe had to go 0.2 px/ms at the end, or gu(25) when the
       finger paused before lifting. */
    readonly property real pre3Pixel: Units.gu(1) / 10
    property real tapRadius: 12 * pre3Pixel
    property real swipeUpDistance: 27 * pre3Pixel
    property real swipeDistance: 35 * pre3Pixel
    property real swipeDownDistance: 10 * pre3Pixel

    /* Where the finger went down */
    property real _startX: 0
    property real _startY: 0
    /* The finger went further than tapRadius from there */
    property bool _swipeInitiated: false

    onPressed: (mouse) => {
        _startX = mouse.x;
        _startY = mouse.y;
        _swipeInitiated = false;
    }

    onPressAndHold: (mouse) => {
        // just defining the function, so that mouse.wasHeld is true
        mouse.accepted = false;
    }

    onPositionChanged: (mouse) => {
        if (mouse.wasHeld) return;  // if the intent is a long press, ignore the movements
        var dx = mouse.x - _startX, dy = mouse.y - _startY;
        if( dx*dx + dy*dy > tapRadius*tapRadius )
            _swipeInitiated = true;
    }

    /* The gesture the finger made, in 2.2.4's order: up, across, down */
    function _emitGesture(mouse) {
        var dx = mouse.x - _startX;
        var dy = mouse.y - _startY;

        if( mouse.y <= -swipeUpDistance ) {
            swipeUpGesture(mouse.modifiers);
            return true;
        }
        if( dx < -swipeDistance ) {
            swipeLeftGesture(mouse.modifiers);
            return true;
        }
        if( dx > swipeDistance ) {
            swipeRightGesture(mouse.modifiers);
            return true;
        }
        if( dy > swipeDownDistance && Math.abs(dx) < dy ) {
            swipeDownGesture(mouse.modifiers);
            return true;
        }
        return false;
    }

    onReleased: (mouse) => {
        if (mouse.wasHeld) return; // don't interfere with long press events

        if( !_swipeInitiated )
            tapped();
        else if( !_emitGesture(mouse) )
            swipeCanceled();

        _swipeInitiated = false;
    }
}
