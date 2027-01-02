import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import qs.Widgets
import qs.Modals.Common
import qs.Modals.DLauncherV2.Components
import "order.js" as Order

Item {
    id: root

    property string pluginId: ""
    property var pluginService: null

    // Long enough for a cold Ardia start to map its first window.
    readonly property int newWindowTimeoutMs: 10000

    property string url: ""
    property var menu: null
    property int selected: 0
    // Where the link was opened from; New window and cancel return here.
    property var origin: ({
            window: null,
            workspace: null
        })
    // The confirmed row; null when the picker closes any other way.
    property var chosen: null
    property bool showing: false
    // Rows animating under a still cursor also report pointer motion, so hover only selects
    // once the cursor itself has moved on screen.
    property point lastPointer: Qt.point(NaN, NaN)
    property bool pointerMoved: false

    property var ardiaBefore: []

    readonly property var newWindowRow: ({
            kind: "new"
        })

    function selectedRow() {
        return menu.rows[menu.selectable[selected]];
    }

    function focusFor(row) {
        if (row.kind === "window")
            NiriService.focusWindow(row.id);
        else if (origin.window !== null)
            NiriService.focusWindow(origin.window);
        else if (origin.workspace !== null)
            NiriService.switchToWorkspace(origin.workspace);
    }

    function notePointer(screenPos) {
        if (Math.abs(screenPos.x - lastPointer.x) > 1 || Math.abs(screenPos.y - lastPointer.y) > 1)
            pointerMoved = true;
        lastPointer = screenPos;
    }

    function select(index) {
        if (!showing)
            return;
        const clamped = Math.max(0, Math.min(index, menu.selectable.length - 1));
        if (clamped === selected)
            return;
        selected = clamped;
        focusFor(selectedRow());
    }

    function confirm() {
        chosen = selectedRow();
        closeModals();
    }

    function openModals() {
        for (const modal of modals.instances)
            modal.open();
    }

    function closeModals() {
        for (const modal of modals.instances)
            if (modal.shouldBeVisible)
                modal.close();
    }

    function ardiaIds() {
        return NiriService.windows.filter(Order.isArdia).map(w => w.id);
    }

    function launchArdia(args) {
        const entry = DesktopEntries.heuristicLookup(Order.ARDIA_APP_ID);
        if (entry)
            SessionService.launchDesktopEntry(entry, false, args);
        else
            Quickshell.execDetached(["ardia-browser"].concat(args));
    }

    function openNewWindow(url) {
        ardiaBefore = ardiaIds();
        newWindowTimeout.restart();
        // On a cold start --new-window adds a window beside the restored session.
        launchArdia(ardiaBefore.length ? ["--new-window", url] : [url]);
    }

    function checkNewWindow() {
        if (!newWindowTimeout.running)
            return;
        const opened = NiriService.windows.find(w => Order.isArdia(w) && !ardiaBefore.includes(w.id));
        if (!opened)
            return;
        newWindowTimeout.stop();
        NiriService.focusWindow(opened.id);
    }

    function finish() {
        showing = false;
        closeModals();
        const row = chosen ?? newWindowRow;
        focusFor(row);
        if (!chosen)
            return;
        if (row.kind === "window")
            launchArdia([url]);
        else
            openNewWindow(url);
    }

    function handleKey(event) {
        const ctrl = event.modifiers & Qt.ControlModifier;
        if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab || (ctrl && event.key === Qt.Key_P))
            select(selected - 1);
        else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab || (ctrl && event.key === Qt.Key_N))
            select(selected + 1);
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
            confirm();
        else if (ctrl && event.key === Qt.Key_C) {
            Quickshell.clipboardText = url;
            closeModals();
        } else
            return;
        event.accepted = true;
    }

    Timer {
        id: newWindowTimeout
        interval: root.newWindowTimeoutMs
    }

    Connections {
        target: NiriService
        function onWindowsChanged() {
            root.checkNewWindow();
        }
    }

    IpcHandler {
        target: "browserWindowPicker"

        // browser-picker opens the link in Ardia itself unless this answers "ok".
        function open(url: string): string {
            if (!CompositorService.isNiri) {
                root.launchArdia([url]);
                return "ok";
            }
            // Focus now follows the preview, so keep the origin and menu of the open picker.
            if (root.showing) {
                root.url = url;
                return "ok";
            }
            const windows = NiriService.windows;
            const workspaces = Object.values(NiriService.workspaces);
            const focused = windows.find(w => w.is_focused);
            const focusedWorkspace = workspaces.find(ws => ws.is_focused);
            const menu = Order.menu(windows, workspaces, focused ? focused.id : null);
            if (menu.selectable.length === 1) {
                root.openNewWindow(url);
                return "ok";
            }
            root.url = url;
            root.origin = {
                window: focused ? focused.id : null,
                workspace: focusedWorkspace ? focusedWorkspace.id : null
            };
            root.chosen = null;
            root.lastPointer = Qt.point(NaN, NaN);
            root.pointerMoved = false;
            root.showing = true;
            root.menu = menu;
            root.selected = menu.default;
            root.focusFor(root.selectedRow());
            root.openModals();
            return "ok";
        }
    }

    Variants {
        id: modals
        model: Quickshell.screens

        delegate: DModal {
            required property var modelData

            readonly property real rowsHeight: {
                if (!root.menu)
                    return 0;
                return root.menu.rows.reduce((h, row, i) => h + (row.kind === "header" ? LauncherMetrics.sectionHeight : LauncherMetrics.rowHeight) + (i > 0 ? LauncherMetrics.rowGap : 0), 0);
            }

            layerNamespace: "dms:browser-window-picker"
            showBackground: false
            modalWidth: 520
            modalHeight: Theme.spacingM * 2 + LauncherMetrics.sectionHeight + Theme.spacingS + Math.min(rowsHeight, LauncherMetrics.maxVisibleRows * (LauncherMetrics.rowHeight + LauncherMetrics.rowGap))
            targetScreen: modelData
            allowStacking: true
            onBackgroundClicked: root.closeModals()
            onShouldBeVisibleChanged: {
                if (!shouldBeVisible && root.showing)
                    root.finish();
            }

            content: Component {
                FocusScope {
                    anchors.fill: parent
                    focus: true
                    Keys.onPressed: event => root.handleKey(event)

                    HoverHandler {
                        onPointChanged: root.notePointer(parent.mapToGlobal(point.position))
                    }

                    Connections {
                        target: root
                        function onSelectedChanged() {
                            if (root.menu)
                                list.positionViewAtIndex(root.menu.selectable[root.selected], ListView.Contain);
                        }
                    }

                    Row {
                        id: urlRow
                        x: Theme.spacingM
                        y: Theme.spacingM
                        width: parent.width - Theme.spacingM * 2
                        height: LauncherMetrics.sectionHeight
                        spacing: Theme.spacingS

                        DankIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: "link"
                            size: Theme.iconSizeSmall
                            color: Theme.primary
                        }

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - Theme.iconSizeSmall - parent.spacing
                            text: root.url
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.surfaceTextMedium
                            elide: Text.ElideMiddle
                        }
                    }

                    ListView {
                        id: list
                        x: Theme.spacingM
                        anchors.top: urlRow.bottom
                        anchors.topMargin: Theme.spacingS
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: Theme.spacingM
                        width: parent.width - Theme.spacingM * 2
                        clip: true
                        spacing: LauncherMetrics.rowGap
                        boundsBehavior: Flickable.StopAtBounds
                        model: root.menu ? root.menu.rows : []

                        delegate: Item {
                            id: delegate

                            required property var modelData
                            required property int index
                            readonly property bool isHeader: modelData.kind === "header"
                            readonly property int position: root.menu ? root.menu.selectable.indexOf(index) : -1
                            readonly property var previous: index > 0 ? root.menu.rows[index - 1] : null
                            readonly property var next: root.menu ? root.menu.rows[index + 1] ?? null : null

                            width: ListView.view.width
                            height: isHeader ? LauncherMetrics.sectionHeight : LauncherMetrics.rowHeight

                            Row {
                                visible: delegate.isHeader
                                anchors.verticalCenter: parent.verticalCenter
                                x: LauncherMetrics.headerInset
                                spacing: Theme.spacingS

                                DankIcon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: "desktop_windows"
                                    size: Theme.iconSizeSmall
                                    color: Theme.primary
                                }

                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: delegate.modelData.label ?? ""
                                    font.pixelSize: Theme.fontSizeSmall
                                    font.weight: Theme.fontWeightMedium
                                    color: Theme.primary
                                }
                            }

                            LauncherRow {
                                visible: !delegate.isHeader
                                showDescription: false
                                firstInGroup: !delegate.previous || delegate.previous.kind !== "window"
                                lastInGroup: delegate.modelData.kind === "new" || !delegate.next || delegate.next.kind !== "window"
                                isSelected: delegate.position === root.selected
                                item: delegate.modelData.kind === "new" ? {
                                    name: I18n.tr("New window"),
                                    icon: "add",
                                    iconType: "material"
                                } : {
                                    name: delegate.modelData.title ?? "",
                                    icon: Order.ARDIA_APP_ID,
                                    iconType: "image"
                                }
                                onPointerMoved: {
                                    if (root.pointerMoved)
                                        root.select(delegate.position);
                                }
                                onClicked: {
                                    root.select(delegate.position);
                                    root.confirm();
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
