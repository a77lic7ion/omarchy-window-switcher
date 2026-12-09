import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import qs.Ui
import qs.Commons
import qs.Commons as Commons

// A bar button that opens a centered Alt+Tab-style overview on hover.
// Windows are shown as live tiles; desktops are shown as chips. Clicking a
// tile focuses that window (and its workspace); clicking a chip switches to
// that workspace.
BarWidget {
  id: root
  moduleName: "shaun.window-switcher"

  property bool expanded: false
  property var windows: []
  property var desktops: []
  property int currentWorkspaceId: -99999
  property string focusedAddress: ""

  // Move-to-desktop picker state. When movingAddress is set the overview's
  // auto-close timers are paused and a scrim blocks the tiles.
  property string movingAddress: ""
  property string movingTitle: ""
  property int movingFrom: -99999
  property double lastMoveTap: 0

  readonly property var moveTargets: {
    var max = 9
    for (var i = 0; i < root.desktops.length; i++)
      max = Math.max(max, Number(root.desktops[i].id) || 0)
    var out = []
    for (var n = 1; n <= Math.min(20, max); n++) out.push(n)
    return out
  }

  readonly property var surfaceScreen: root.QsWindow.window ? root.QsWindow.window.screen : null

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  function refresh() {
    Hyprland.refreshToplevels()
    Hyprland.refreshWorkspaces()

    root.currentWorkspaceId = Hyprland.focusedWorkspace ? Number(Hyprland.focusedWorkspace.id) : -99999
    root.focusedAddress = Hyprland.activeToplevel && Hyprland.activeToplevel.address ? String(Hyprland.activeToplevel.address) : ""

    var tops = Hyprland.toplevels ? Hyprland.toplevels.values : []
    var list = []
    for (var i = 0; i < tops.length; i++) {
      var w = tops[i]
      if (!w || !w.address || !w.wayland) continue
      var ipc = w.lastIpcObject || {}
      if (ipc.mapped === false) continue
      var title = String(ipc.title || w.title || "")

      var cls = String(ipc["class"] || (w.wayland ? w.wayland.appId : "") || "")
      var ws = w.workspace || ipc.workspace || null
      var entry = null
      try { entry = cls !== "" ? DesktopEntries.heuristicLookup(cls) : null } catch (e) { entry = null }
      var iconName = entry && entry.icon ? String(entry.icon) : cls.toLowerCase()
      var appName = entry && entry.name ? String(entry.name) : cls
      if (title === "") title = appName

      list.push({
        address: String(w.address),
        wayland: w.wayland,
        title: title,
        appName: appName,
        icon: iconName !== "" ? Quickshell.iconPath(iconName, true) : "",
        workspaceId: ws ? Number(ws.id) : -99999,
        workspaceLabel: ws ? String(ws.name || ws.id) : "",
        focused: String(w.address) === root.focusedAddress
      })
    }
    list.sort(function(a, b) {
      // The current workspace comes first, then workspaces in order.
      var ac = a.workspaceId === root.currentWorkspaceId ? 0 : 1
      var bc = b.workspaceId === root.currentWorkspaceId ? 0 : 1
      if (ac !== bc) return ac - bc
      var aw = a.workspaceId > 0 ? a.workspaceId : 99999
      var bw = b.workspaceId > 0 ? b.workspaceId : 99999
      return aw !== bw ? aw - bw : a.title.localeCompare(b.title)
    })
    root.windows = list

    var wss = Hyprland.workspaces ? Hyprland.workspaces.values : []
    var desks = []
    for (var j = 0; j < wss.length; j++) {
      var workspace = wss[j]
      if (!workspace) continue
      var id = Number(workspace.id)
      var name = String(workspace.name || workspace.id)
      if (!isFinite(id) || id === 0 || name.indexOf("special:") === 0) continue
      desks.push({ id: id, name: name, label: name })
    }
    desks.sort(function(a, b) { return a.id - b.id })
    root.desktops = desks
  }

  function show() {
    refresh()
    expanded = true
  }

  function hide() {
    root.closeMovePicker()
    expanded = false
  }

  function toggle() {
    if (expanded) hide()
    else show()
  }

  function luaQuote(value) {
    return '"' + String(value).replace(/[\\"\u0000-\u001f\u007f]/g, function(character) {
      if (character === '"' || character === "\\") return "\\" + character
      return "\\" + ("00" + character.charCodeAt(0)).slice(-3)
    }) + '"'
  }

  function focusWindow(address) {
    var hex = String(address).replace(/^0x/i, "")
    if (!/^[0-9a-f]+$/i.test(hex)) return
    Hyprland.dispatch("hl.dsp.focus({ window = \"address:0x" + hex + "\" })")
    hide()
  }

  function focusWorkspace(desktop) {
    if (!desktop) return
    var selector = desktop.id > 0 ? String(desktop.id) : "name:" + desktop.name
    Hyprland.dispatch("hl.dsp.focus({ workspace = " + luaQuote(selector) + " })")
    hide()
  }

  function isOpenDesktop(number) {
    for (var i = 0; i < root.desktops.length; i++)
      if (Number(root.desktops[i].id) === Number(number)) return true
    return false
  }

  function openMovePicker(entry) {
    if (!entry || !entry.address) return
    root.movingAddress = String(entry.address)
    root.movingTitle = String(entry.title || entry.appName || "")
    root.movingFrom = Number(entry.workspaceId) || -99999
    root.lastMoveTap = Date.now()
    travelTimer.stop()
    closeTimer.stop()
  }

  function closeMovePicker() {
    root.movingAddress = ""
  }

  // Silent move: the window goes to the chosen desktop but focus stays here.
  function moveWindowTo(number) {
    var hex = String(root.movingAddress).replace(/^0x/i, "")
    if (!/^[0-9a-f]+$/i.test(hex)) return
    var n = parseInt(number, 10)
    if (isNaN(n) || n < 1) return
    Hyprland.dispatch("hl.dsp.window.move({ window = \"address:0x" + hex
      + "\", workspace = \"" + n + "\", follow = false })")
    root.closeMovePicker()
    root.refresh()
  }

  Timer {
    id: openTimer
    interval: 140
    onTriggered: root.show()
  }

  // The pointer needs time to travel from the bar to the centered card.
  Timer {
    id: travelTimer
    interval: 1100
    onTriggered: root.hide()
  }

  // Close soon after the pointer leaves the card.
  Timer {
    id: closeTimer
    interval: 350
    onTriggered: root.hide()
  }

  Connections {
    target: Hyprland
    function onActiveToplevelChanged() { if (root.expanded) root.refresh() }
  }

  Connections {
    target: Hyprland.toplevels
    function onValuesChanged() { if (root.expanded) root.refresh() }
  }

  Connections {
    target: Hyprland.workspaces
    function onValuesChanged() { if (root.expanded) root.refresh() }
  }

  HoverHandler {
    id: buttonHover
    onHoveredChanged: {
      if (buttonHover.hovered) {
        travelTimer.stop()
        closeTimer.stop()
        openTimer.restart()
      } else {
        openTimer.stop()
        if (root.expanded) travelTimer.restart()
      }
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "\uf00a"
    active: root.expanded
    tooltipText: "Open windows"
    onPressed: function(mouse) {
      if (mouse === Qt.LeftButton) root.toggle()
    }
  }

  IpcHandler {
    target: "shaun.window-switcher"

    function show(): void { root.show() }
    function hide(): void { root.hide() }
    function toggle(): void { root.toggle() }
    function state(): string {
      var point = root.mapToItem(null, 0, 0)
      return JSON.stringify({
        expanded: root.expanded,
        buttonHovered: buttonHover.hovered,
        cardHovered: cardHover.hovered,
        screen: root.surfaceScreen ? root.surfaceScreen.name : "",
        windows: root.windows.length,
        x: Math.round(point.x),
        y: Math.round(point.y),
        width: Math.round(root.width),
        height: Math.round(root.height)
      })
    }
  }

  PanelWindow {
    id: overlay
    visible: root.expanded && root.surfaceScreen !== null
    screen: root.surfaceScreen
    anchors { top: true; left: true; bottom: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "shaun-window-switcher"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    // Only the card takes input; the rest of the screen stays clickable.
    mask: Region { item: card }

    Rectangle {
      id: card
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.verticalCenter: parent.verticalCenter
      width: Math.min(940, Math.max(380, overlay.width * 0.72))
      height: Math.min(body.implicitHeight + 2 * 16, overlay.height - 96)
      radius: 18
      color: Commons.Color.popups.background
      border.width: 1
      border.color: Qt.tint(Commons.Color.popups.background, Commons.Util.alpha(Commons.Color.foreground, 0.28))

      HoverHandler {
        id: cardHover
        onHoveredChanged: {
          if (cardHover.hovered) {
            travelTimer.stop()
            closeTimer.stop()
          } else if (root.expanded && root.movingAddress === "") {
            closeTimer.restart()
          }
        }
      }

      Column {
        id: body
        anchors.fill: parent
        anchors.margins: 16
        spacing: 12

        Row {
          id: desktopRow
          spacing: 8
          visible: root.desktops.length > 0

          Repeater {
            model: root.desktops

            delegate: Rectangle {
              id: chip
              required property var modelData

              readonly property bool current: Number(modelData.id) === root.currentWorkspaceId
              readonly property bool hovered: chipHover.hovered

              width: chipLabel.implicitWidth + 20
              height: 24
              radius: 7
              color: current
                ? Commons.Color.accent
                : Qt.tint(Commons.Color.popups.background, Commons.Util.alpha(Commons.Color.foreground, hovered ? 0.16 : 0.06))
              border.width: 1
              border.color: current
                ? "transparent"
                : Qt.tint(Commons.Color.popups.background, Commons.Util.alpha(Commons.Color.foreground, 0.20))

              Text {
                id: chipLabel
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: chip.modelData.label
                color: chip.current ? Commons.Color.background : Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
              }

              HoverHandler {
                id: chipHover
                cursorShape: Qt.PointingHandCursor
              }

              TapHandler {
                onTapped: root.focusWorkspace(chip.modelData)
              }
            }
          }
        }

        Flickable {
          id: scroller
          width: parent.width
          height: Math.min(windowFlow.implicitHeight, overlay.height - 220)
          contentWidth: width
          contentHeight: windowFlow.implicitHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          flickableDirection: Flickable.VerticalFlick

          Flow {
            id: windowFlow
            width: scroller.width
            spacing: 10

            Repeater {
              model: root.windows
  
              delegate: Rectangle {
                id: tile
                required property var modelData
  
                readonly property bool hovered: tileHover.hovered
  
                width: 208
                height: 164
                radius: 12
                color: Qt.tint(Commons.Color.popups.background, Commons.Util.alpha(Commons.Color.foreground, hovered ? 0.10 : 0.04))
                border.width: tile.modelData.focused ? 2 : 1
                border.color: hovered || tile.modelData.focused
                  ? Commons.Color.accent
                  : Qt.tint(Commons.Color.popups.background, Commons.Util.alpha(Commons.Color.foreground, 0.22))
  
                ClippingRectangle {
                  id: preview
                  x: 6
                  y: 6
                  width: parent.width - 12
                  height: 118
                  radius: 8
                  color: Commons.Color.background
  
                  ScreencopyView {
                    anchors.fill: parent
                    anchors.margins: 1
                    captureSource: tile.modelData.wayland
                    constraintSize: Qt.size(Math.max(1, preview.width - 2), Math.max(1, preview.height - 2))
                    live: false
                    paintCursor: false
                  }
  
                  Rectangle {
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.margins: 5
                    visible: tile.modelData.workspaceId !== root.currentWorkspaceId
                    width: badge.implicitWidth + 10
                    height: 18
                    radius: 5
                    color: Qt.tint(Commons.Color.background, Commons.Util.alpha(Commons.Color.foreground, 0.55))
  
                    Text {
                      id: badge
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: tile.modelData.workspaceLabel
                      color: Commons.Color.foreground
                      font.family: Style.font.family
                      font.pixelSize: Style.font.bodySmall
                    }
                  }
                }
  
                // Small move button. Kept above the preview and guarded by a
                // timestamp so the tile's own TapHandler does not focus the
                // window when this is clicked.
                Rectangle {
                  id: moveButton
                  anchors.top: parent.top
                  anchors.left: parent.left
                  anchors.topMargin: 9
                  anchors.leftMargin: 9
                  width: 24
                  height: 18
                  radius: 5
                  z: 2
                  color: Qt.tint(Commons.Color.popups.background,
                    Commons.Util.alpha(Commons.Color.foreground, moveHover.hovered ? 0.18 : 0.08))
                  border.width: 1
                  border.color: Commons.Util.alpha(Commons.Color.foreground, 0.25)

                  Text {
                    anchors.centerIn: parent
                    text: "\u2192"
                    color: Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Style.font.bodySmall
                    font.bold: true
                  }

                  HoverHandler {
                    id: moveHover
                    cursorShape: Qt.PointingHandCursor
                  }

                  TapHandler {
                    onTapped: root.openMovePicker(tile.modelData)
                  }
                }

                Row {
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.bottom: parent.bottom
                  anchors.leftMargin: 8
                  anchors.rightMargin: 8
                  anchors.bottomMargin: 7
                  spacing: 6
  
                  Image {
                    source: tile.modelData.icon
                    width: 14
                    height: 14
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                    visible: source !== ""
                  }
  
                  Text {
                    width: parent.width - 20
                    textFormat: Text.PlainText
                    text: tile.modelData.title
                    elide: Text.ElideRight
                    color: Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Style.font.bodySmall
                  }
                }
  
                HoverHandler {
                  id: tileHover
                  cursorShape: Qt.PointingHandCursor
                }
  
                TapHandler {
                  onTapped: {
                    if (root.movingAddress !== "") return
                    if (Date.now() - root.lastMoveTap < 300) return
                    root.focusWindow(tile.modelData.address)
                  }
                }
              }
            }
          }
        }

        Text {
          width: parent.width
          visible: root.windows.length === 0
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          text: "No open windows"
          color: Qt.tint(Commons.Color.popups.text, Commons.Util.alpha(Commons.Color.foreground, 0.6))
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }
      }

      // Scrim blocks tile clicks while the move picker is open.
        Rectangle {
          z: 15
          visible: root.movingAddress !== ""
          anchors.fill: parent
          radius: parent.radius
          color: Qt.rgba(0, 0, 0, 0.42)

          TapHandler { onTapped: root.closeMovePicker() }
        }

        Rectangle {
          id: picker
          z: 20
          visible: root.movingAddress !== ""
          anchors.centerIn: parent
          width: Math.min(340, parent.width - 32)
          height: pickerBody.implicitHeight + 24
          radius: 14
          color: Commons.Color.popups.background
          border.width: 1
          border.color: Commons.Color.accent

          Column {
            id: pickerBody
            anchors.fill: parent
            anchors.margins: 12
            spacing: 10

            Text {
              width: parent.width
              text: "Move to desktop"
              color: Commons.Color.foreground
              font.family: Style.font.family
              font.pixelSize: Style.font.title
              font.bold: true
            }

            Text {
              width: parent.width
              text: root.movingTitle
              color: Commons.Color.popups.text
              opacity: 0.82
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
              textFormat: Text.PlainText
            }

            Grid {
              width: parent.width
              columns: 6
              spacing: 6

              Repeater {
                model: root.moveTargets

                delegate: Rectangle {
                  required property int modelData

                  readonly property bool openNow: root.isOpenDesktop(modelData)
                  readonly property bool here: modelData === root.movingFrom

                  width: 44
                  height: 32
                  radius: 7
                  color: Qt.tint(Commons.Color.popups.background,
                    Commons.Util.alpha(Commons.Color.foreground, numberHover.hovered ? 0.18 : (openNow ? 0.12 : 0.05)))
                  border.width: openNow ? 1 : 0
                  border.color: Commons.Color.accent
                  opacity: here ? 0.45 : 1

                  Text {
                    anchors.centerIn: parent
                    text: String(modelData)
                    color: Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Style.font.body
                    font.bold: openNow
                  }

                  HoverHandler {
                    id: numberHover
                    cursorShape: Qt.PointingHandCursor
                  }

                  TapHandler {
                    onTapped: root.moveWindowTo(modelData)
                  }
                }
              }
            }

            Text {
              width: parent.width
              text: "Silent move — you stay on this desktop. Outlined numbers are open."
              color: Commons.Color.popups.text
              opacity: 0.65
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }
          }
        }
    }
  }
}
