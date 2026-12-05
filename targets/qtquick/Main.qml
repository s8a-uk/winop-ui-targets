// Qt Quick standard screen (protocol: PROTOCOL.md). Geometry in device-independent px (96 DPI), the layout table of
// PROTOCOL.md. Each standard control has objectName (found by main.cpp) and Accessible.id (the UIA AutomationId) set to
// its standard name. Shown by main.cpp, not here, so it can be shown without activation.
// Basic style with plain Windows-like backgrounds; text is Segoe UI 12 px (9 pt at 96 DPI).
import QtQuick
import QtQuick.Controls.Basic

ApplicationWindow {
    id: root
    title: "WinOp Test Target - Qt Quick"
    width: 420 // client area
    height: 560
    visible: false
    color: "#f0f0f0"
    font.family: "Segoe UI"
    font.pixelSize: 12

    property int counter: 0

    component FieldBackground: Rectangle {
        property bool focused: false
        color: "white"
        border.color: focused ? "#0078d7" : "#7a7a7a"
    }

    Label { x: 10; y: 10; width: 200; height: 20; verticalAlignment: Text.AlignVCenter; text: "Single line" }
    TextField {
        id: singleLine
        objectName: "singleLine"
        x: 10; y: 30; width: 400; height: 24
        padding: 2; leftPadding: 4; rightPadding: 4
        verticalAlignment: TextInput.AlignVCenter
        focus: true
        background: FieldBackground { focused: singleLine.activeFocus }
        Accessible.name: "Single line"
        Accessible.id: "singleLine"
    }

    Label { x: 10; y: 64; width: 200; height: 20; verticalAlignment: Text.AlignVCenter; text: "Multi line" }
    // 4 rows; the rect reported for multiLine is this view, the editor inside may be taller
    ScrollView {
        id: multiLineView
        objectName: "multiLineView"
        x: 10; y: 84; width: 400; height: 72
        background: FieldBackground { focused: multiLine.activeFocus }
        TextArea {
            id: multiLine
            objectName: "multiLine"
            wrapMode: TextEdit.Wrap
            padding: 2; leftPadding: 4; rightPadding: 4
            background: null
            Accessible.name: "Multi line"
            Accessible.id: "multiLine"
            // Enter is a newline (TextArea default); Tab and Shift+Tab move focus instead of inserting a tab
            Keys.onTabPressed: (event) => { multiLine.nextItemInFocusChain(true).forceActiveFocus(Qt.TabFocusReason); event.accepted = true }
            Keys.onBacktabPressed: (event) => { multiLine.nextItemInFocusChain(false).forceActiveFocus(Qt.BacktabFocusReason); event.accepted = true }
        }
    }

    // A bordered push button
    Button {
        id: incrementButton
        objectName: "incrementButton"
        x: 10; y: 166; width: 120; height: 30
        text: "Increment"
        Accessible.id: "incrementButton"
        onClicked: root.counter++
        contentItem: Text {
            text: incrementButton.text
            font: incrementButton.font
            color: "black"
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
        background: Rectangle {
            color: incrementButton.down ? "#cce4f7" : incrementButton.hovered ? "#e5f1fb" : "#fdfdfd"
            border.color: incrementButton.activeFocus || incrementButton.hovered ? "#0078d7" : "#adadad"
            border.width: incrementButton.activeFocus ? 2 : 1
            radius: 3
        }
    }

    Label {
        id: counterLabel
        objectName: "counterLabel"
        x: 10; y: 206; width: 200; height: 20
        verticalAlignment: Text.AlignVCenter
        text: "Count: " + root.counter
        Accessible.role: Accessible.StaticText
        Accessible.name: text
        Accessible.id: "counterLabel"
    }

    Label { x: 10; y: 236; width: 200; height: 20; verticalAlignment: Text.AlignVCenter; text: "Items" }
    Rectangle { x: 10; y: 256; width: 400; height: 140; color: "white" }
    ListView {
        id: itemList
        objectName: "itemList"
        x: 10; y: 256; width: 400; height: 140 // about 8 rows of 17 inside a 1 px border
        topMargin: 1; bottomMargin: 1
        clip: true
        activeFocusOnTab: true
        boundsBehavior: Flickable.StopAtBounds
        model: 200
        currentIndex: -1
        Accessible.role: Accessible.List
        Accessible.name: "Items"
        Accessible.id: "itemList"
        highlightMoveDuration: 0
        highlight: Rectangle { color: "#cce8ff"; x: 1 }
        delegate: ItemDelegate {
            id: row
            required property int index
            x: 1
            width: ListView.view.width - 19 // room for the scroll bar
            height: 17
            padding: 0
            leftPadding: 3
            focusPolicy: Qt.NoFocus
            highlighted: ListView.isCurrentItem
            background: null
            contentItem: Text { text: row.text; font: row.font; color: "black"; verticalAlignment: Text.AlignVCenter }
            text: "Item " + String(index + 1).padStart(3, "0")
            onClicked: { itemList.currentIndex = index; itemList.forceActiveFocus(Qt.MouseFocusReason) }
        }
        ScrollBar.vertical: ScrollBar {
            policy: ScrollBar.AlwaysOn
            width: 17
            topPadding: 2; bottomPadding: 2; leftPadding: 5; rightPadding: 5
            background: Rectangle { color: "#f0f0f0" }
        }
    }
    // The list's border, drawn over its rows
    Rectangle {
        x: 10; y: 256; width: 400; height: 140
        color: "transparent"
        border.color: itemList.activeFocus ? "#0078d7" : "#828790"
    }

    Label { x: 10; y: 406; width: 200; height: 20; verticalAlignment: Text.AlignVCenter; text: "Value" }
    Slider {
        id: slider
        objectName: "slider"
        x: 10; y: 426; width: 400; height: 45
        from: 0; to: 100; value: 0; stepSize: 1
        snapMode: Slider.SnapAlways
        leftPadding: 10; rightPadding: 10; topPadding: 0; bottomPadding: 0
        Accessible.name: "Value"
        Accessible.id: "slider"
        // Groove near the top and tick marks below it, as a Win32 trackbar with TBS_BOTTOM ticks
        background: Item {
            Rectangle {
                x: slider.leftPadding; y: 9; width: slider.availableWidth; height: 4
                color: "#e7eaea"; border.color: "#d6d6d6"
            }
            Repeater {
                model: 11
                Rectangle {
                    required property int index
                    x: slider.leftPadding + index * slider.availableWidth / 10; y: 27; width: 1; height: 4
                    color: "#a0a0a0"
                }
            }
        }
        handle: Rectangle {
            x: slider.leftPadding + slider.visualPosition * slider.availableWidth - width / 2
            y: 1; width: 11; height: 21; radius: 2
            color: slider.pressed ? "#005a9e" : "#0078d7"
        }
    }
}
