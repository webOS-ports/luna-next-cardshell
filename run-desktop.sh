#!/bin/sh
# Run the card shell on a development machine.
#
# The C++ plugins that need webOS system libraries (luna-service2 and friends)
# are not built here: luneos-components ships pure QML mocks for all of them
# under test/imports, which is what the qmlproject's importPaths point at.
# Only LuneOS.Components and QtQuick.Controls.LuneOS have to be built.
#
# Arguments go to the shell, not to the qml runtime, so a device profile can be
# picked: ./run-desktop.sh --profile=tp (profiles are in luneos-components'
# test/imports/LunaNext/Common/SettingsStub.js).
#
# No QT_QUICK_CONTROLS_STYLE: the shell does not run with one on the device
# (see LockScreen/ActionButton.qml) and imports the LuneOS style by name where
# it wants it. Setting it here also broke every QtQuick.Controls item under
# Qt 6, which took "LuneOS" for a module of that name ("module "LuneOS" is not
# installed"); the full name would be QtQuick.Controls.LuneOS.
#
# Override COMPONENTS or QMLBIN if your checkout or Qt lives elsewhere.
COMPONENTS=${COMPONENTS:-../../luneos-components}
QMLBIN=${QMLBIN:-$(command -v qml || ls -d "$HOME"/Qt/6.*/gcc_64/bin/qml 2>/dev/null | sort -V | tail -1)}

cd "$(dirname "$0")/qml" || exit 1

if [ ! -x "$QMLBIN" ]; then
    echo "qml runtime not found; set QMLBIN to your Qt's bin/qml" >&2
    exit 1
fi

exec "$QMLBIN" -I "$COMPONENTS/modules" -I "$COMPONENTS/test/imports" mainDesktop.qml -- "$@"
