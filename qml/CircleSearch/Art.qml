import QtQuick 2.0
import LunaNext.Common 0.1

/*!
 * webOS's own art, stretched between its corners: Onyx's images-1.5 set, as in
 * luneos-components' style, which has 1.5 image pixels to a pixel of webOS's
 * stylesheets, and a grid unit has 10 of those.
 */
Item {
    id: art
    property alias source: image.source
    property alias border: image.border
    //! Image pixels to one of the stylesheets': 1 for the shell's own art
    property real density: 1.5

    BorderImage {
        id: image
        width: art.width / scale
        height: art.height / scale
        scale: Units.gu(1000) / 10000 / art.density
        transformOrigin: Item.TopLeft
        smooth: true
    }
}
