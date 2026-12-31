import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

ApplicationWindow {
    id: win
    visible: true
    width: 744
    height: 828
    title: zh ? "系统安装器" : "System Installer"

    Material.theme: Material.Light
    Material.primary: "#0B57D0"
    Material.accent: "#0B57D0"
    color: "#F7F9FC"

    readonly property bool zh: installer.language === "zh_CN"
    property int step: 0 // 0=Lang, 1=Network, 2=Desktop, 3=Account, 4=Confirm/Install, 5=Done
    property var activeInput: null
    property bool activeInputNumericOnly: false

    // Wi-Fi password modal state
    property string wifiModalSsid: ""
    property bool wifiModalShowPass: false

    function tr(zhText, enText) {
        return zh ? zhText : enText
    }

    function desktopTitleById(id) {
        for (var i = 0; i < installer.desktopOptions.length; ++i) {
            var d = installer.desktopOptions[i]
            if (d.id === id) return zh ? d.name_zh : d.name_en
        }
        return id
    }

    function androidVariantTitleById(id) {
        for (var i = 0; i < installer.androidVariants.length; ++i) {
            var v = installer.androidVariants[i]
            if (v.id === id) return zh ? v.name_zh : v.name_en
        }
        return id
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // Top progress rail (clean Material 3 linear indicator, zero decorative badges)
        ProgressBar {
            Layout.fillWidth: true
            from: 0
            to: 5
            value: win.step
            indeterminate: false
        }

        // Main centered responsive container
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            ColumnLayout {
                id: pageFrame
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.topMargin: 20
                anchors.bottomMargin: 12
                width: Math.min(parent.width - 32, 620)
                spacing: 16

                // ==========================================================
                // STEP 0: LANGUAGE SELECTION
                // ==========================================================
                ColumnLayout {
                    visible: win.step === 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 20

                    Item { Layout.preferredHeight: 24 }

                    Label {
                        Layout.fillWidth: true
                        text: tr("欢迎使用 Arch Linux 安装器", "Welcome to Arch Linux Installer")
                        font.pixelSize: 28
                        font.weight: Font.DemiBold
                        color: "#1B1B1F"
                        wrapMode: Text.WordWrap
                    }

                    Label {
                        Layout.fillWidth: true
                        text: tr("选择安装和系统的默认语言", "Choose your preferred language")
                        font.pixelSize: 16
                        color: "#44474F"
                        wrapMode: Text.WordWrap
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        Repeater {
                            model: [
                                { code: "zh_CN", title: "简体中文", sub: "中国大陆" },
                                { code: "en_US", title: "English", sub: "United States" }
                            ]
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool selected: installer.language === modelData.code
                                Layout.fillWidth: true
                                Layout.preferredHeight: 74
                                radius: 18
                                color: selected ? "#D3E3FD" : "#FFFFFF"
                                border.color: selected ? "#0B57D0" : "#DCE1EA"
                                border.width: selected ? 2 : 1

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 20
                                    anchors.rightMargin: 20
                                    spacing: 12

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Label {
                                            text: modelData.title
                                            font.pixelSize: 19
                                            font.weight: Font.Medium
                                            color: "#1B1B1F"
                                        }
                                        Label {
                                            text: modelData.sub
                                            font.pixelSize: 13
                                            color: "#44474F"
                                        }
                                    }

                                    RadioButton {
                                        checked: selected
                                        onClicked: installer.language = modelData.code
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: installer.language = modelData.code
                                }
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }
                }

                // ==========================================================
                // STEP 1: NETWORK CONNECTION (Wi-Fi + non-gadget USB Ethernet)
                // ==========================================================
                ColumnLayout {
                    visible: win.step === 1
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 14

                    RowLayout {
                        Layout.fillWidth: true
                        Label {
                            Layout.fillWidth: true
                            text: tr("连接网络", "Connect to Network")
                            font.pixelSize: 26
                            font.weight: Font.DemiBold
                            color: "#1B1B1F"
                        }
                        Button {
                            text: installer.scanningWifi ? tr("扫描中...", "Scanning...") : tr("刷新", "Refresh")
                            enabled: !installer.scanningWifi
                            flat: true
                            onClicked: installer.refreshNetwork()
                        }
                    }

                    Label {
                        Layout.fillWidth: true
                        text: tr("连接 Wi-Fi 或外接 USB 有线网卡以获取安装清单和软件包。",
                                 "Connect to Wi-Fi or an external USB Ethernet adapter to continue.")
                        font.pixelSize: 14
                        color: "#44474F"
                        wrapMode: Text.WordWrap
                    }

                    // Active wired USB Ethernet card
                    Rectangle {
                        visible: installer.wiredConnected
                        Layout.fillWidth: true
                        Layout.preferredHeight: 64
                        radius: 16
                        color: "#E3F5E8"
                        border.color: "#1E8E3E"
                        border.width: 1

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 16
                            spacing: 12
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Label {
                                    text: tr("有线网络已连接", "Wired Network Connected")
                                    font.pixelSize: 16
                                    font.weight: Font.DemiBold
                                    color: "#0D5325"
                                }
                                Label {
                                    text: installer.wiredInterface + (installer.wiredIp ? ("  " + installer.wiredIp) : "")
                                    font.pixelSize: 13
                                    color: "#1E6F36"
                                }
                            }
                        }
                    }

                    // Error banner (real status)
                    Rectangle {
                        visible: installer.wifiError.length > 0
                        Layout.fillWidth: true
                        implicitHeight: errLbl.implicitHeight + 20
                        radius: 14
                        color: "#FCE8E6"
                        Label {
                            id: errLbl
                            anchors.fill: parent
                            anchors.margins: 10
                            text: installer.wifiError
                            color: "#B3261E"
                            font.pixelSize: 13
                            wrapMode: Text.WordWrap
                        }
                    }

                    // Wi-Fi list
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: 18
                        color: "#FFFFFF"
                        border.color: "#DCE1EA"
                        border.width: 1
                        clip: true

                        ListView {
                            id: wifiList
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 6
                            model: installer.wifiNetworks

                            delegate: Rectangle {
                                required property var modelData
                                width: wifiList.width
                                height: 60
                                radius: 14
                                color: modelData.connected ? "#D3E3FD" : "#F7F9FC"

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 16
                                    anchors.rightMargin: 16
                                    spacing: 12

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Label {
                                            text: modelData.ssid
                                            font.pixelSize: 16
                                            font.weight: modelData.connected ? Font.DemiBold : Font.Normal
                                            color: "#1B1B1F"
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                        Label {
                                            visible: modelData.connected
                                            text: tr("已连接", "Connected")
                                            font.pixelSize: 12
                                            color: "#0B57D0"
                                        }
                                    }

                                    Label {
                                        text: (modelData.secured ? "🔒 " : "") + modelData.signal + "%"
                                        font.pixelSize: 13
                                        color: "#44474F"
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    enabled: !installer.connectingWifi
                                    onClicked: {
                                        if (modelData.connected) return
                                        if (!modelData.secured) {
                                            installer.connectWifi(modelData.ssid, "")
                                        } else {
                                            win.wifiModalSsid = modelData.ssid
                                            wifiPassField.text = ""
                                            win.wifiModalShowPass = false
                                            wifiDialog.open()
                                            win.activeInputNumericOnly = false
                                            win.activeInput = wifiPassField
                                        }
                                    }
                                }
                            }

                            Label {
                                anchors.centerIn: parent
                                visible: wifiList.count === 0
                                text: installer.scanningWifi
                                      ? tr("正在搜索附近的 Wi-Fi...", "Searching for Wi-Fi networks...")
                                      : tr("未发现 Wi-Fi 网络，请点击刷新或插入 USB 网卡",
                                           "No Wi-Fi networks found. Tap Refresh or connect USB Ethernet.")
                                color: "#5F6368"
                                font.pixelSize: 14
                            }
                        }
                    }
                }

                // ==========================================================
                // STEP 2: MANIFEST & DESKTOP ENVIRONMENT SELECTION
                // ==========================================================
                ColumnLayout {
                    visible: win.step === 2
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 14

                    Label {
                        Layout.fillWidth: true
                        text: tr("选择桌面环境", "Choose Desktop Environment")
                        font.pixelSize: 26
                        font.weight: Font.DemiBold
                        color: "#1B1B1F"
                    }

                    Label {
                        Layout.fillWidth: true
                        text: tr("已包含全部必需硬件支持的基础系统包，请选择一个图形界面方案。",
                                 "All required device base packages are included automatically. Select one graphical environment.")
                        font.pixelSize: 14
                        color: "#44474F"
                        wrapMode: Text.WordWrap
                    }

                    // Loading / Error state for GitHub manifest
                    ColumnLayout {
                        visible: installer.loadingManifest || !installer.manifestLoaded
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 16

                        Item { Layout.fillHeight: true }
                        BusyIndicator {
                            Layout.alignment: Qt.AlignHCenter
                            running: installer.loadingManifest
                            visible: installer.loadingManifest
                        }
                        Label {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            text: installer.loadingManifest
                                  ? tr("正在从 GitHub 读取安装清单...", "Fetching installation manifest from GitHub...")
                                  : (tr("读取安装清单失败：", "Failed to fetch manifest: ") + installer.manifestError)
                            color: installer.loadingManifest ? "#44474F" : "#B3261E"
                            font.pixelSize: 15
                            wrapMode: Text.WordWrap
                        }
                        Button {
                            visible: !installer.loadingManifest
                            Layout.alignment: Qt.AlignHCenter
                            text: tr("重试", "Retry")
                            highlighted: true
                            onClicked: installer.fetchManifest()
                        }
                        Item { Layout.fillHeight: true }
                    }

                    // Desktop choice cards (3 options)
                    Flickable {
                        visible: installer.manifestLoaded && !installer.loadingManifest
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        contentWidth: width
                        contentHeight: desktopCol.implicitHeight
                        clip: true

                        ColumnLayout {
                            id: desktopCol
                            width: parent.width
                            spacing: 12

                            Repeater {
                                model: installer.desktopOptions
                                delegate: Rectangle {
                                    required property var modelData
                                    readonly property bool selected: installer.selectedDesktop === modelData.id
                                    Layout.fillWidth: true
                                    implicitHeight: cardInner.implicitHeight + 32
                                    radius: 18
                                    color: selected ? "#D3E3FD" : "#FFFFFF"
                                    border.color: selected ? "#0B57D0" : "#DCE1EA"
                                    border.width: selected ? 2 : 1

                                    ColumnLayout {
                                        id: cardInner
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.margins: 16
                                        spacing: 8

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 10
                                            Label {
                                                Layout.fillWidth: true
                                                text: (zh ? modelData.name_zh : modelData.name_en)
                                                      + (modelData.recommended ? tr("（推荐）", " (Recommended)") : "")
                                                font.pixelSize: 18
                                                font.weight: Font.DemiBold
                                                color: "#1B1B1F"
                                                wrapMode: Text.WordWrap
                                            }
                                            RadioButton {
                                                checked: selected
                                                onClicked: installer.selectedDesktop = modelData.id
                                            }
                                        }

                                        Label {
                                            Layout.fillWidth: true
                                            text: zh ? modelData.description_zh : modelData.description_en
                                            font.pixelSize: 14
                                            color: "#3C4043"
                                            wrapMode: Text.WordWrap
                                        }

                                        // Inline Android variant chooser for Robot Shell
                                        ColumnLayout {
                                            visible: selected && modelData.id === "robot-shell" && installer.androidVariants.length > 0
                                            Layout.fillWidth: true
                                            Layout.topMargin: 8
                                            spacing: 8

                                            Label {
                                                text: tr("选择 Android 系统镜像版本：", "Select Android system image variant:")
                                                font.pixelSize: 13
                                                font.weight: Font.Medium
                                                color: "#0B57D0"
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 8

                                                Repeater {
                                                    model: installer.androidVariants
                                                    delegate: Rectangle {
                                                        required property var modelData
                                                        readonly property bool vSel: installer.selectedAndroidVariant === modelData.id
                                                        Layout.fillWidth: true
                                                        implicitHeight: varCol.implicitHeight + 20
                                                        radius: 14
                                                        color: vSel ? "#0B57D0" : "#F0F4FA"

                                                        ColumnLayout {
                                                            id: varCol
                                                            anchors.fill: parent
                                                            anchors.margins: 10
                                                            spacing: 2
                                                            Label {
                                                                Layout.fillWidth: true
                                                                text: zh ? modelData.name_zh : modelData.name_en
                                                                font.pixelSize: 14
                                                                font.weight: Font.DemiBold
                                                                color: vSel ? "#FFFFFF" : "#1B1B1F"
                                                                wrapMode: Text.WordWrap
                                                            }
                                                            Label {
                                                                Layout.fillWidth: true
                                                                text: modelData.size_human
                                                                font.pixelSize: 12
                                                                color: vSel ? "#D3E3FD" : "#44474F"
                                                            }
                                                        }

                                                        MouseArea {
                                                            anchors.fill: parent
                                                            onClicked: installer.selectedAndroidVariant = modelData.id
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        z: -1
                                        onClicked: installer.selectedDesktop = modelData.id
                                    }
                                }
                            }
                        }
                    }
                }

                // ==========================================================
                // STEP 3: USER, PASSWORD & HOSTNAME
                // ==========================================================
                ColumnLayout {
                    visible: win.step === 3
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 12

                    Label {
                        Layout.fillWidth: true
                        text: tr("创建管理员账户", "Create Administrator Account")
                        font.pixelSize: 26
                        font.weight: Font.DemiBold
                        color: "#1B1B1F"
                    }

                    Label {
                        Layout.fillWidth: true
                        text: installer.pinOnlyMode
                              ? tr("设置设备名称、管理员用户名与纯数字解锁密码（4–16 位数字）。",
                                   "Set your hostname, administrator username, and a 4-16 digit numeric PIN.")
                              : tr("设置设备名称、管理员用户名与登录密码。",
                                   "Set your hostname, administrator username, and login password.")
                        font.pixelSize: 14
                        color: "#44474F"
                        wrapMode: Text.WordWrap
                    }

                    Flickable {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        contentWidth: width
                        contentHeight: acctForm.implicitHeight + 16
                        clip: true

                        ColumnLayout {
                            id: acctForm
                            width: parent.width
                            spacing: 12

                            Label { text: tr("设备名称（Hostname）", "Hostname"); font.pixelSize: 13; color: "#44474F" }
                            TextField {
                                id: hostField
                                Layout.fillWidth: true
                                text: installer.hostname
                                placeholderText: "razr-fold"
                                font.pixelSize: 17
                                onTextChanged: installer.hostname = text
                                onActiveFocusChanged: {
                                    if (activeFocus) {
                                        win.activeInputNumericOnly = false
                                        win.activeInput = hostField
                                    }
                                }
                            }

                            Label { text: tr("管理员用户名", "Administrator Username"); font.pixelSize: 13; color: "#44474F" }
                            TextField {
                                id: userField
                                Layout.fillWidth: true
                                text: installer.username
                                placeholderText: tr("例如：alex", "e.g. alex")
                                font.pixelSize: 17
                                onTextChanged: installer.username = text
                                onActiveFocusChanged: {
                                    if (activeFocus) {
                                        win.activeInputNumericOnly = false
                                        win.activeInput = userField
                                    }
                                }
                            }

                            Label {
                                text: installer.pinOnlyMode ? tr("数字密码（PIN）", "Numeric PIN") : tr("密码", "Password")
                                font.pixelSize: 13
                                color: "#44474F"
                            }
                            TextField {
                                id: passField
                                Layout.fillWidth: true
                                text: installer.password
                                echoMode: TextInput.Password
                                placeholderText: installer.pinOnlyMode ? tr("请输入 4–16 位数字", "Enter 4-16 digits") : tr("至少 4 位字符", "At least 4 characters")
                                font.pixelSize: 17
                                onTextChanged: installer.password = text
                                onActiveFocusChanged: {
                                    if (activeFocus) {
                                        win.activeInputNumericOnly = installer.pinOnlyMode
                                        win.activeInput = passField
                                    }
                                }
                            }

                            Label {
                                text: installer.pinOnlyMode ? tr("确认数字密码", "Confirm PIN") : tr("确认密码", "Confirm Password")
                                font.pixelSize: 13
                                color: "#44474F"
                            }
                            TextField {
                                id: confirmField
                                Layout.fillWidth: true
                                text: installer.confirmPassword
                                echoMode: TextInput.Password
                                placeholderText: tr("再次输入密码", "Re-enter password")
                                font.pixelSize: 17
                                onTextChanged: installer.confirmPassword = text
                                onActiveFocusChanged: {
                                    if (activeFocus) {
                                        win.activeInputNumericOnly = installer.pinOnlyMode
                                        win.activeInput = confirmField
                                    }
                                }
                            }

                            Label {
                                visible: installer.accountError.length > 0 && (userField.text.length > 0 || passField.text.length > 0 || confirmField.text.length > 0)
                                Layout.fillWidth: true
                                text: installer.accountError
                                color: "#B3261E"
                                font.pixelSize: 13
                                wrapMode: Text.WordWrap
                            }
                        }
                    }
                }

                // ==========================================================
                // STEP 4: CONFIRMATION & LIVE INSTALLATION LOG
                // ==========================================================
                ColumnLayout {
                    visible: win.step === 4
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 14

                    Label {
                        Layout.fillWidth: true
                        text: installer.installing
                              ? tr("正在安装系统", "Installing System")
                              : (installer.installFinished
                                 ? (installer.installSuccess ? tr("安装完成", "Installation Complete") : tr("安装失败", "Installation Failed"))
                                 : tr("确认安装配置", "Review and Install"))
                        font.pixelSize: 26
                        font.weight: Font.DemiBold
                        color: "#1B1B1F"
                    }

                    // Pre-install summary card
                    Rectangle {
                        visible: !installer.installing && !installer.installFinished
                        Layout.fillWidth: true
                        implicitHeight: sumCol.implicitHeight + 32
                        radius: 18
                        color: "#FFFFFF"
                        border.color: "#DCE1EA"

                        ColumnLayout {
                            id: sumCol
                            anchors.fill: parent
                            anchors.margins: 16
                            spacing: 10

                            Label { text: tr("语言：", "Language: ") + (zh ? "简体中文" : "English"); font.pixelSize: 15 }
                            Label { text: tr("图形界面：", "Desktop: ") + win.desktopTitleById(installer.selectedDesktop); font.pixelSize: 15 }
                            Label {
                                visible: installer.selectedDesktop === "robot-shell"
                                text: tr("Android 镜像：", "Android Image: ") + win.androidVariantTitleById(installer.selectedAndroidVariant)
                                font.pixelSize: 15
                            }
                            Label { text: tr("管理员用户：", "Administrator: ") + installer.username; font.pixelSize: 15 }
                            Label { text: tr("设备名称：", "Hostname: ") + installer.hostname; font.pixelSize: 15 }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: warnLbl.implicitHeight + 16
                                radius: 12
                                color: "#FEF7E0"
                                Label {
                                    id: warnLbl
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    text: tr("继续安装将格式化设备的用户数据分区（userdata），请确认重要数据已备份。",
                                             "Installing will format the userdata partition. Ensure important data is backed up.")
                                    color: "#7B4F00"
                                    font.pixelSize: 13
                                    wrapMode: Text.WordWrap
                                }
                            }
                        }
                    }

                    // Progress & stage during/after installation
                    ColumnLayout {
                        visible: installer.installing || installer.installFinished
                        Layout.fillWidth: true
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            Label {
                                Layout.fillWidth: true
                                text: installer.installStage
                                font.pixelSize: 15
                                font.weight: Font.Medium
                                color: "#1B1B1F"
                                elide: Text.ElideRight
                            }
                            Label {
                                text: installer.installProgress + "%"
                                font.pixelSize: 14
                                color: "#0B57D0"
                            }
                        }

                        ProgressBar {
                            Layout.fillWidth: true
                            from: 0
                            to: 100
                            value: installer.installProgress
                        }

                        Label {
                            visible: installer.installError.length > 0
                            Layout.fillWidth: true
                            text: installer.installError
                            color: "#B3261E"
                            font.pixelSize: 14
                            wrapMode: Text.WordWrap
                        }
                    }

                    // Live monospace log viewer
                    Rectangle {
                        visible: installer.installing || installer.installFinished
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: 16
                        color: "#111318"

                        ScrollView {
                            id: logScroll
                            anchors.fill: parent
                            anchors.margins: 12
                            clip: true

                            TextArea {
                                id: logArea
                                readOnly: true
                                wrapMode: TextArea.WrapAnywhere
                                text: installer.installLog
                                color: "#E2E8F0"
                                font.family: "monospace"
                                font.pixelSize: 12
                                background: null
                                onTextChanged: {
                                    cursorPosition = length
                                }
                            }
                        }
                    }

                    Item {
                        visible: !installer.installing && !installer.installFinished
                        Layout.fillHeight: true
                    }
                }

                // ==========================================================
                // STEP 5: INSTALLATION COMPLETE
                // ==========================================================
                ColumnLayout {
                    visible: win.step === 5
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 20

                    Item { Layout.fillHeight: true }

                    Label {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: tr("安装完成", "Installation Complete")
                        font.pixelSize: 30
                        font.weight: Font.DemiBold
                        color: "#1B1B1F"
                    }

                    Label {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: tr("Arch Linux 已成功安装到设备，重启后将直接进入新系统。",
                                 "Arch Linux has been installed. Reboot to start your new system.")
                        font.pixelSize: 16
                        color: "#44474F"
                        wrapMode: Text.WordWrap
                    }

                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 14

                        Button {
                            Layout.preferredWidth: 160
                            Layout.preferredHeight: 54
                            text: tr("关机", "Power Off")
                            onClicked: installer.poweroffSystem()
                        }

                        Button {
                            Layout.preferredWidth: 180
                            Layout.preferredHeight: 54
                            text: tr("立即重启", "Reboot Now")
                            highlighted: true
                            onClicked: installer.rebootSystem()
                        }
                    }

                    Item { Layout.fillHeight: true }
                }

                // ==========================================================
                // EMBEDDED TOUCH KEYBOARD (auto-shown when a field is active)
                // ==========================================================
                TouchKeyboard {
                    visible: win.activeInput !== null && !wifiDialog.opened
                    Layout.fillWidth: true
                    targetField: win.activeInput
                    numericOnly: win.activeInputNumericOnly
                    zh: win.zh
                    onTargetFieldChanged: {
                        if (targetField === null) {
                            win.activeInput = null
                        }
                    }
                }

                // ==========================================================
                // BOTTOM NAVIGATION BAR
                // ==========================================================
                RowLayout {
                    visible: win.step < 5
                    Layout.fillWidth: true
                    Layout.preferredHeight: 56
                    spacing: 12

                    Button {
                        visible: win.step > 0 && !installer.installing && !(win.step === 4 && installer.installSuccess)
                        Layout.preferredWidth: 124
                        Layout.preferredHeight: 50
                        text: tr("上一步", "Back")
                        onClicked: {
                            win.activeInput = null
                            if (win.step > 0) win.step -= 1
                        }
                    }

                    Item { Layout.fillWidth: true }

                    Button {
                        visible: win.step === 0
                        Layout.preferredWidth: 150
                        Layout.preferredHeight: 50
                        text: tr("下一步", "Next")
                        highlighted: true
                        onClicked: {
                            win.step = 1
                            installer.refreshNetwork()
                        }
                    }

                    Button {
                        visible: win.step === 1
                        Layout.preferredWidth: 150
                        Layout.preferredHeight: 50
                        text: tr("下一步", "Next")
                        highlighted: true
                        enabled: installer.networkReady || installer.dryRun
                        onClicked: {
                            win.activeInput = null
                            win.step = 2
                            if (!installer.manifestLoaded) {
                                installer.fetchManifest()
                            }
                        }
                    }

                    Button {
                        visible: win.step === 2
                        Layout.preferredWidth: 150
                        Layout.preferredHeight: 50
                        text: tr("下一步", "Next")
                        highlighted: true
                        enabled: installer.manifestLoaded && installer.selectedDesktop.length > 0
                        onClicked: {
                            win.step = 3
                        }
                    }

                    Button {
                        visible: win.step === 3
                        Layout.preferredWidth: 150
                        Layout.preferredHeight: 50
                        text: tr("下一步", "Next")
                        highlighted: true
                        enabled: installer.accountValid
                        onClicked: {
                            win.activeInput = null
                            win.step = 4
                        }
                    }

                    Button {
                        visible: win.step === 4 && !installer.installing && !installer.installFinished
                        Layout.preferredWidth: 180
                        Layout.preferredHeight: 50
                        text: tr("开始安装", "Install Now")
                        highlighted: true
                        onClicked: installer.startInstall()
                    }

                    Button {
                        visible: win.step === 4 && installer.installFinished && !installer.installSuccess
                        Layout.preferredWidth: 160
                        Layout.preferredHeight: 50
                        text: tr("重试安装", "Retry")
                        highlighted: true
                        onClicked: installer.startInstall()
                    }

                    Button {
                        visible: win.step === 4 && installer.installFinished && installer.installSuccess
                        Layout.preferredWidth: 160
                        Layout.preferredHeight: 50
                        text: tr("完成", "Continue")
                        highlighted: true
                        onClicked: win.step = 5
                    }
                }
            }
        }
    }

    // Wi-Fi password dialog with embedded touch keyboard
    Dialog {
        id: wifiDialog
        modal: true
        anchors.centerIn: parent
        width: Math.min(win.width - 28, 560)
        title: win.wifiModalSsid
        standardButtons: Dialog.NoButton
        onClosed: win.activeInput = null

        ColumnLayout {
            width: parent.width
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                TextField {
                    id: wifiPassField
                    Layout.fillWidth: true
                    placeholderText: tr("输入 Wi-Fi 密码", "Enter Wi-Fi password")
                    echoMode: win.wifiModalShowPass ? TextInput.Normal : TextInput.Password
                    font.pixelSize: 17
                }
                Button {
                    text: win.wifiModalShowPass ? tr("隐藏", "Hide") : tr("显示", "Show")
                    flat: true
                    onClicked: win.wifiModalShowPass = !win.wifiModalShowPass
                }
            }

            TouchKeyboard {
                Layout.fillWidth: true
                targetField: wifiPassField
                numericOnly: false
                zh: win.zh
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                Item { Layout.fillWidth: true }
                Button {
                    text: tr("取消", "Cancel")
                    onClicked: wifiDialog.close()
                }
                Button {
                    text: tr("连接", "Connect")
                    highlighted: true
                    enabled: wifiPassField.text.length >= 8
                    onClicked: {
                        const ssid = win.wifiModalSsid
                        const pw = wifiPassField.text
                        wifiDialog.close()
                        installer.connectWifi(ssid, pw)
                    }
                }
            }
        }
    }
}
