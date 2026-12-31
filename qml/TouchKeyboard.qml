import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

Rectangle {
    id: kb
    property bool numericOnly: false
    property bool shifted: false
    property bool symbolMode: false
    property var targetField: null
    property bool zh: false

    color: "#E8ECF4"
    radius: 20
    implicitHeight: numericOnly ? 260 : 276

    function insertText(txt) {
        if (!targetField) return
        var pos = targetField.cursorPosition
        var cur = targetField.text
        targetField.text = cur.slice(0, pos) + txt + cur.slice(pos)
        targetField.cursorPosition = pos + txt.length
        if (shifted && !numericOnly && !symbolMode) {
            shifted = false
        }
    }

    function backspace() {
        if (!targetField) return
        var pos = targetField.cursorPosition
        if (pos <= 0) return
        var cur = targetField.text
        targetField.text = cur.slice(0, pos - 1) + cur.slice(pos)
        targetField.cursorPosition = pos - 1
    }

    function clearAll() {
        if (!targetField) return
        targetField.text = ""
        targetField.cursorPosition = 0
    }

    readonly property var row1Alpha: ["q","w","e","r","t","y","u","i","o","p"]
    readonly property var row2Alpha: ["a","s","d","f","g","h","j","k","l"]
    readonly property var row3Alpha: ["z","x","c","v","b","n","m"]

    readonly property var row1Sym: ["1","2","3","4","5","6","7","8","9","0"]
    readonly property var row2Sym: ["-","_",".","@","/","!","#","$","%","&"]
    readonly property var row3Sym: ["*","+","=","?","~",":",","]

    // Pure numeric PIN keypad (used for Robot Shell password)
    GridLayout {
        anchors.fill: parent
        anchors.margins: 10
        columns: 3
        rowSpacing: 8
        columnSpacing: 8
        visible: kb.numericOnly

        Repeater {
            model: ["1","2","3","4","5","6","7","8","9","CLR","0","⌫"]
            delegate: Button {
                required property string modelData
                Layout.fillWidth: true
                Layout.fillHeight: true
                font.pixelSize: 22
                font.weight: Font.Medium
                text: modelData === "CLR" ? (kb.zh ? "清空" : "Clear") : modelData
                Material.background: (modelData === "CLR" || modelData === "⌫") ? "#D5DEEE" : "#FFFFFF"
                Material.foreground: "#1B1B1F"
                Material.elevation: 0
                onClicked: {
                    if (modelData === "⌫") kb.backspace()
                    else if (modelData === "CLR") kb.clearAll()
                    else kb.insertText(modelData)
                }
            }
        }
    }

    // Full touch QWERTY + Symbols keyboard
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 8
        spacing: 6
        visible: !kb.numericOnly

        // Row 1
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 5
            Repeater {
                model: kb.symbolMode ? kb.row1Sym : kb.row1Alpha
                delegate: Button {
                    required property string modelData
                    readonly property string outChar: (!kb.symbolMode && kb.shifted) ? modelData.toUpperCase() : modelData
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    padding: 0
                    text: outChar
                    font.pixelSize: 18
                    font.weight: Font.Medium
                    Material.background: "#FFFFFF"
                    Material.foreground: "#1B1B1F"
                    Material.elevation: 0
                    onClicked: kb.insertText(outChar)
                }
            }
        }

        // Row 2
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.leftMargin: kb.symbolMode ? 0 : 14
            Layout.rightMargin: kb.symbolMode ? 0 : 14
            spacing: 5
            Repeater {
                model: kb.symbolMode ? kb.row2Sym : kb.row2Alpha
                delegate: Button {
                    required property string modelData
                    readonly property string outChar: (!kb.symbolMode && kb.shifted) ? modelData.toUpperCase() : modelData
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    padding: 0
                    text: outChar
                    font.pixelSize: 18
                    font.weight: Font.Medium
                    Material.background: "#FFFFFF"
                    Material.foreground: "#1B1B1F"
                    Material.elevation: 0
                    onClicked: kb.insertText(outChar)
                }
            }
        }

        // Row 3 (Shift + letters + Backspace)
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 5

            Button {
                Layout.preferredWidth: 56
                Layout.fillHeight: true
                padding: 0
                text: kb.symbolMode ? "ABC" : (kb.shifted ? "⇧" : "⇧")
                font.pixelSize: 16
                font.weight: Font.DemiBold
                Material.background: kb.shifted ? "#0B57D0" : "#D5DEEE"
                Material.foreground: kb.shifted ? "#FFFFFF" : "#1B1B1F"
                Material.elevation: 0
                onClicked: {
                    if (kb.symbolMode) {
                        kb.symbolMode = false
                    } else {
                        kb.shifted = !kb.shifted
                    }
                }
            }

            Repeater {
                model: kb.symbolMode ? kb.row3Sym : kb.row3Alpha
                delegate: Button {
                    required property string modelData
                    readonly property string outChar: (!kb.symbolMode && kb.shifted) ? modelData.toUpperCase() : modelData
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    padding: 0
                    text: outChar
                    font.pixelSize: 18
                    font.weight: Font.Medium
                    Material.background: "#FFFFFF"
                    Material.foreground: "#1B1B1F"
                    Material.elevation: 0
                    onClicked: kb.insertText(outChar)
                }
            }

            Button {
                Layout.preferredWidth: 62
                Layout.fillHeight: true
                padding: 0
                text: "⌫"
                font.pixelSize: 18
                Material.background: "#D5DEEE"
                Material.foreground: "#1B1B1F"
                Material.elevation: 0
                autoRepeat: true
                onClicked: kb.backspace()
            }
        }

        // Row 4 (123 + Space + Done)
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 6

            Button {
                Layout.preferredWidth: 82
                Layout.fillHeight: true
                padding: 0
                text: kb.symbolMode ? "ABC" : "123"
                font.pixelSize: 16
                font.weight: Font.Medium
                Material.background: "#D5DEEE"
                Material.foreground: "#1B1B1F"
                Material.elevation: 0
                onClicked: kb.symbolMode = !kb.symbolMode
            }

            Button {
                Layout.fillWidth: true
                Layout.fillHeight: true
                padding: 0
                text: kb.zh ? "空格" : "Space"
                font.pixelSize: 16
                Material.background: "#FFFFFF"
                Material.foreground: "#1B1B1F"
                Material.elevation: 0
                onClicked: kb.insertText(" ")
            }

            Button {
                Layout.preferredWidth: 82
                Layout.fillHeight: true
                padding: 0
                text: kb.zh ? "收起" : "Hide"
                font.pixelSize: 16
                font.weight: Font.Medium
                Material.background: "#0B57D0"
                Material.foreground: "#FFFFFF"
                Material.elevation: 0
                onClicked: kb.targetField = null
            }
        }
    }
}
