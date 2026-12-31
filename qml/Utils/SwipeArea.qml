import QtQuick 2.0
import LunaNext.Common 0.1

MouseArea {
    id: swipeArea

    //! A tap: pressed and let go without a swipe or a hold. Not clicked(),
    //! which MouseArea already has (clicked(mouse)).
    signal tapped()
    //! A long press that stays put: pressed and held past the hold timeout
    //! without moving beyond tapRadius. x and y are in this area's coordinates.
    //! Circle Search is invoked from this, the way Android's long-press on the
    //! navigation handle invokes Circle to Search.
    signal pressAndHoldGesture(real x, real y)
    //! A long press does something of its own (pressAndHoldGesture), so that
    //! nothing else comes of the touch. Otherwise it still ends as a tap or a
    //! swipe, when the finger lifts.
    property bool holdTaken: false
    signal swipeCanceled()
    signal swipeUpGesture(int modifiers)
    signal swipeDownGesture(int modifiers)
    signal swipeLeftGesture(int modifiers)
    signal swipeRightGesture(int modifiers)

    //! Swipe up and hold: the finger went up out of the area and stopped
    //! there (webOS 2.2.4's QUICK_LAUNCH). Then it moves on and lifts with
    //! quickLaunchMoved and quickLaunchEnded, and nothing else comes of the
    //! touch. Positions are the scene's. Only with quickLaunchEnabled.
    signal quickLaunchStarted(real sceneX, real sceneY)
    signal quickLaunchMoved(real sceneX, real sceneY)
    signal quickLaunchEnded(real sceneX, real sceneY)
    //! The touch was taken away (a cancelled touch, the area hidden)
    signal quickLaunchCanceled()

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

    /* Swipe up and hold, as hidd's QUICK_LAUNCH, checked all the time the
       finger is down: it went down in the area, is now swipeUpDistance or
       more above it, moves up or down at no more than 200 px/s, and
       450 ms have gone since it went down. hidd took the speed over its
       last six samples at 100 a second; here, over the last 60 ms. */
    property bool quickLaunchEnabled: false
    property int quickLaunchHoldTime: 450
    property real quickLaunchMaxSpeed: 200 * pre3Pixel   // px/s
    readonly property int _speedWindow: 60               // ms
    readonly property bool quickLaunching: _quickLaunching

    /* Where the finger went down */
    property real _startX: 0
    property real _startY: 0
    property double _startTime: 0
    /* The finger went further than tapRadius from there */
    property bool _swipeInitiated: false
    property bool _quickLaunching: false
    /* The long press of this touch was taken (holdTaken): it is no quick
       launch either, when the finger then goes up out of the area */
    property bool _holdUsed: false
    /* The last moves: { t, y } */
    property var _samples: []
    property real _lastX: 0
    property real _lastY: 0

    function _sceneOf(x, y) { return mapToItem(null, x, y); }

    // Once the wave is up, nothing above takes the touch away from it
    preventStealing: _quickLaunching

    function _sample(y) {
        var now = Date.now();
        _samples.push({ "t": now, "y": y });
        while( _samples.length > 1 && now - _samples[0].t > _speedWindow )
            _samples.shift();
    }

    // Up or down, in px/s, over the last _speedWindow ms: none in that time
    // is a finger at rest.
    function _verticalSpeed() {
        var now = Date.now();
        var recent = _samples.filter(function(e) { return now - e.t <= _speedWindow; });
        if( recent.length < 2 ) return 0;
        var first = recent[0], last = recent[recent.length - 1];
        var dt = Math.max(1, now - first.t);
        return (last.y - first.y) * 1000 / dt;
    }

    function _checkQuickLaunch() {
        if( !quickLaunchEnabled || _quickLaunching || _holdUsed || !pressed ) return;
        if( Date.now() - _startTime <= quickLaunchHoldTime ) return;
        if( _lastY > -swipeUpDistance ) return;
        if( Math.abs(_verticalSpeed()) > quickLaunchMaxSpeed ) return;
        _quickLaunching = true;
        var p = _sceneOf(_lastX, _lastY);
        quickLaunchStarted(p.x, p.y);
    }

    Timer {
        id: quickLaunchCheck
        interval: 16
        repeat: true
        running: swipeArea.pressed && swipeArea.quickLaunchEnabled && !swipeArea._quickLaunching && !swipeArea._holdUsed
        onTriggered: swipeArea._checkQuickLaunch()
    }

    onPressed: (mouse) => {
        _startX = mouse.x;
        _startY = mouse.y;
        _lastX = mouse.x;
        _lastY = mouse.y;
        _startTime = Date.now();
        _samples = [];
        _sample(mouse.y);
        _swipeInitiated = false;
        _quickLaunching = false;
        _holdUsed = false;
    }

    onPressAndHold: (mouse) => {
        // Accepting it makes mouse.wasHeld true, so that the press no longer
        // ends as a tap or a swipe (see onReleased). A press that has not
        // wandered past tapRadius is a deliberate long press: invoke here, the
        // moment the hold timeout fires, as Circle to Search does.
        mouse.accepted = holdTaken && !_swipeInitiated;
        _holdUsed = mouse.accepted;
        if (!_swipeInitiated)
            pressAndHoldGesture(mouse.x, mouse.y);
    }

    onPositionChanged: (mouse) => {
        _lastX = mouse.x;
        _lastY = mouse.y;
        if( _quickLaunching ) {
            var p = _sceneOf(mouse.x, mouse.y);
            quickLaunchMoved(p.x, p.y);
            return;
        }
        _sample(mouse.y);
        if (mouse.wasHeld) return;  // if the intent is a long press, ignore the movements
        var dx = mouse.x - _startX, dy = mouse.y - _startY;
        if( dx*dx + dy*dy > tapRadius*tapRadius )
            _swipeInitiated = true;
        _checkQuickLaunch();
    }

    onCanceled: {
        if( _quickLaunching ) {
            _quickLaunching = false;
            quickLaunchCanceled();
        }
        _swipeInitiated = false;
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
        if( _quickLaunching ) {
            _quickLaunching = false;
            _swipeInitiated = false;
            var p = _sceneOf(mouse.x, mouse.y);
            quickLaunchEnded(p.x, p.y);
            return;
        }
        if (mouse.wasHeld) return; // don't interfere with long press events

        if( !_swipeInitiated )
            tapped();
        else if( !_emitGesture(mouse) )
            swipeCanceled();

        _swipeInitiated = false;
    }
}
