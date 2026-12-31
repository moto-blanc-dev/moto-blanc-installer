#include "InstallerController.h"

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QTemporaryFile>
#include <QUrl>

namespace {

QStringList splitNmcliEscaped(const QString &line) {
    QStringList out;
    QString cur;
    bool esc = false;
    for (QChar c : line) {
        if (esc) {
            cur.append(c);
            esc = false;
        } else if (c == '\\') {
            esc = true;
        } else if (c == ':') {
            out.append(cur);
            cur.clear();
        } else {
            cur.append(c);
        }
    }
    out.append(cur);
    return out;
}

} // namespace

InstallerController::InstallerController(bool dryRun, const QString &manifestUrl, QObject *parent)
    : QObject(parent)
    , m_dryRun(dryRun)
    , m_manifestUrl(manifestUrl) {
    validateAccount();
    m_netPollTimer.setInterval(4000);
    connect(&m_netPollTimer, &QTimer::timeout, this, &InstallerController::pollWiredAndWifiStatus);
    m_netPollTimer.start();
    pollWiredAndWifiStatus();
}

void InstallerController::setLanguage(const QString &lang) {
    if (m_language == lang) {
        return;
    }
    m_language = lang;
    emit languageChanged();
    validateAccount();
}

void InstallerController::setSelectedDesktop(const QString &id) {
    if (m_selectedDesktop == id) {
        return;
    }
    m_selectedDesktop = id;
    if (pinOnlyMode()) {
        // Clear non-numeric password when switching into Robot Shell PIN-only mode
        static const QRegularExpression nonDigit(QStringLiteral("[^0-9]"));
        if (m_password.contains(nonDigit) || m_confirmPassword.contains(nonDigit)) {
            m_password.clear();
            m_confirmPassword.clear();
            emit accountChanged();
        }
    }
    emit selectionChanged();
    validateAccount();
}

void InstallerController::setSelectedAndroidVariant(const QString &id) {
    if (m_selectedAndroidVariant == id) {
        return;
    }
    m_selectedAndroidVariant = id;
    emit selectionChanged();
}

void InstallerController::setHostname(const QString &v) {
    const QString trimmed = v.trimmed();
    if (m_hostname == trimmed) {
        return;
    }
    m_hostname = trimmed;
    validateAccount();
}

void InstallerController::setUsername(const QString &v) {
    const QString trimmed = v.trimmed();
    if (m_username == trimmed) {
        return;
    }
    m_username = trimmed;
    validateAccount();
}

void InstallerController::setPassword(const QString &v) {
    if (m_password == v) {
        return;
    }
    m_password = v;
    validateAccount();
}

void InstallerController::setConfirmPassword(const QString &v) {
    if (m_confirmPassword == v) {
        return;
    }
    m_confirmPassword = v;
    validateAccount();
}

void InstallerController::validateAccount() {
    const bool zh = (m_language == QStringLiteral("zh_CN"));
    static const QRegularExpression hostRe(QStringLiteral("^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$"));
    static const QRegularExpression userRe(QStringLiteral("^[a-z_][a-z0-9_-]{0,31}$"));
    static const QRegularExpression pinRe(QStringLiteral("^[0-9]{4,16}$"));

    QString err;
    if (m_hostname.isEmpty() || !hostRe.match(m_hostname).hasMatch()) {
        err = zh ? QStringLiteral("设备名称仅支持字母、数字和连字符（不能以连字符开头或结尾）")
                 : QStringLiteral("Hostname may only contain letters, digits, and hyphens.");
    } else if (m_username.isEmpty() || !userRe.match(m_username).hasMatch()) {
        err = zh ? QStringLiteral("用户名需以小写字母开头，仅含小写字母、数字、下划线或连字符")
                 : QStringLiteral("Username must start with a lowercase letter and use only a-z, 0-9, _ or -.");
    } else if (m_username == QStringLiteral("root") || m_username == QStringLiteral("daemon")
               || m_username == QStringLiteral("nobody") || m_username == QStringLiteral("bin")) {
        err = zh ? QStringLiteral("该用户名为系统保留名称，请更换其他用户名")
                 : QStringLiteral("This username is reserved by the system.");
    } else if (pinOnlyMode()) {
        if (!pinRe.match(m_password).hasMatch()) {
            err = zh ? QStringLiteral("Robot Shell 仅支持 4–16 位纯数字密码")
                     : QStringLiteral("Robot Shell requires a 4-16 digit numeric PIN.");
        } else if (m_password != m_confirmPassword) {
            err = zh ? QStringLiteral("两次输入的数字密码不一致")
                     : QStringLiteral("PIN entries do not match.");
        }
    } else {
        if (m_password.size() < 4) {
            err = zh ? QStringLiteral("密码长度至少为 4 位")
                     : QStringLiteral("Password must be at least 4 characters.");
        } else if (m_password != m_confirmPassword) {
            err = zh ? QStringLiteral("两次输入的密码不一致")
                     : QStringLiteral("Passwords do not match.");
        }
    }

    m_accountError = err;
    m_accountValid = err.isEmpty();
    emit accountChanged();
}

bool InstallerController::isUsbGadgetInterface(const QString &iface) const {
    if (iface.isEmpty()) {
        return true;
    }
    // Always exclude local USB gadget interface names (e.g. usb0)
    if (iface.startsWith(QStringLiteral("usb"))) {
        return true;
    }
    const QString netDir = QStringLiteral("/sys/class/net/") + iface;
    QFile ueventFile(netDir + QStringLiteral("/uevent"));
    if (ueventFile.open(QIODevice::ReadOnly)) {
        const QString uevent = QString::fromUtf8(ueventFile.readAll());
        if (uevent.contains(QStringLiteral("DEVTYPE=gadget"), Qt::CaseInsensitive)) {
            return true;
        }
    }
    const QFileInfo devInfo(netDir + QStringLiteral("/device"));
    if (devInfo.exists()) {
        const QString canonical = devInfo.canonicalFilePath();
        // Device-side USB ConfigFS / UDC gadgets live under .../gadget... or match /sys/class/udc/*
        if (canonical.contains(QStringLiteral("/gadget"), Qt::CaseInsensitive)) {
            return true;
        }
        QDir udcDir(QStringLiteral("/sys/class/udc"));
        const QStringList udcs = udcDir.entryList(QDir::Dirs | QDir::NoDotAndDotDot);
        for (const QString &udc : udcs) {
            const QString udcReal = QFileInfo(QStringLiteral("/sys/class/udc/") + udc).canonicalFilePath();
            if (!udcReal.isEmpty() && canonical.startsWith(udcReal)) {
                return true;
            }
        }
        const QFileInfo drvInfo(netDir + QStringLiteral("/device/driver"));
        if (drvInfo.exists()) {
            const QString drvName = QFileInfo(drvInfo.canonicalFilePath()).fileName();
            if (drvName == QStringLiteral("g_ether") || drvName == QStringLiteral("configfs-gadget")
                || drvName.contains(QStringLiteral("gadget"), Qt::CaseInsensitive)) {
                return true;
            }
        }
    }
    return false;
}

void InstallerController::pollWiredAndWifiStatus() {
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus) {
        const QString out = QString::fromUtf8(proc->readAllStandardOutput());
        proc->deleteLater();
        if (exitCode != 0) {
            return;
        }

        bool wifiConn = false;
        QString ssid;
        bool wiredConn = false;
        QString wiredIf;
        QString wiredIp;

        const QStringList lines = out.split('\n', Qt::SkipEmptyParts);
        for (const QString &line : lines) {
            const QStringList cols = splitNmcliEscaped(line);
            if (cols.size() < 4) {
                continue;
            }
            const QString dev = cols[0];
            const QString type = cols[1];
            const QString state = cols[2];
            const QString conn = cols[3];

            if (type == QStringLiteral("wifi") && state == QStringLiteral("connected")) {
                wifiConn = true;
                ssid = conn;
            } else if (type == QStringLiteral("ethernet") && state == QStringLiteral("connected")) {
                if (!isUsbGadgetInterface(dev)) {
                    wiredConn = true;
                    wiredIf = dev;
                }
            }
        }

        if (wiredConn && !wiredIf.isEmpty()) {
            QProcess ipProc;
            ipProc.start(QStringLiteral("nmcli"),
                         {QStringLiteral("-g"), QStringLiteral("IP4.ADDRESS"),
                          QStringLiteral("device"), QStringLiteral("show"), wiredIf});
            if (ipProc.waitForFinished(1500)) {
                const QString ipLine = QString::fromUtf8(ipProc.readAllStandardOutput()).trimmed();
                wiredIp = ipLine.section('\n', 0, 0).section('/', 0, 0);
            }
        }

        if (wifiConn != m_wifiConnected || ssid != m_connectedSsid
            || wiredConn != m_wiredConnected || wiredIf != m_wiredInterface
            || wiredIp != m_wiredIp) {
            m_wifiConnected = wifiConn;
            m_connectedSsid = ssid;
            m_wiredConnected = wiredConn;
            m_wiredInterface = wiredIf;
            m_wiredIp = wiredIp;
            emit networkChanged();
        }
    });
    proc->start(QStringLiteral("nmcli"),
                {QStringLiteral("-t"), QStringLiteral("-f"),
                 QStringLiteral("DEVICE,TYPE,STATE,CONNECTION"),
                 QStringLiteral("device")});
}

void InstallerController::refreshNetwork() {
    pollWiredAndWifiStatus();
    scanWifi();
}

void InstallerController::scanWifi() {
    if (m_scanningWifi) {
        return;
    }
    m_scanningWifi = true;
    m_wifiError.clear();
    emit networkChanged();

    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus) {
        const QString out = QString::fromUtf8(proc->readAllStandardOutput());
        const QString err = QString::fromUtf8(proc->readAllStandardError()).trimmed();
        proc->deleteLater();
        m_scanningWifi = false;
        if (exitCode == 0) {
            parseWifiListOutput(out);
        } else if (!err.isEmpty()) {
            m_wifiError = err;
        }
        emit networkChanged();
    });
    proc->start(QStringLiteral("nmcli"),
                {QStringLiteral("-t"), QStringLiteral("-f"),
                 QStringLiteral("IN-USE,SSID,SIGNAL,SECURITY"),
                 QStringLiteral("device"), QStringLiteral("wifi"), QStringLiteral("list"),
                 QStringLiteral("--rescan"), QStringLiteral("auto")});
}

void InstallerController::parseWifiListOutput(const QString &output) {
    QMap<QString, QVariantMap> bestBySsid;
    const QStringList lines = output.split('\n', Qt::SkipEmptyParts);
    for (const QString &line : lines) {
        const QStringList cols = splitNmcliEscaped(line);
        if (cols.size() < 4) {
            continue;
        }
        const bool inUse = (cols[0] == QStringLiteral("*"));
        const QString ssid = cols[1].trimmed();
        if (ssid.isEmpty()) {
            continue;
        }
        const int signal = cols[2].toInt();
        const QString sec = cols[3].trimmed();
        const bool secured = (!sec.isEmpty() && sec != QStringLiteral("--"));

        if (!bestBySsid.contains(ssid)
            || inUse
            || (!bestBySsid[ssid][QStringLiteral("connected")].toBool()
                && signal > bestBySsid[ssid][QStringLiteral("signal")].toInt())) {
            QVariantMap item;
            item[QStringLiteral("ssid")] = ssid;
            item[QStringLiteral("signal")] = signal;
            item[QStringLiteral("secured")] = secured;
            item[QStringLiteral("security")] = sec;
            item[QStringLiteral("connected")] = inUse;
            bestBySsid[ssid] = item;
        }
    }

    QList<QVariantMap> sorted = bestBySsid.values();
    std::sort(sorted.begin(), sorted.end(), [](const QVariantMap &a, const QVariantMap &b) {
        const bool ca = a[QStringLiteral("connected")].toBool();
        const bool cb = b[QStringLiteral("connected")].toBool();
        if (ca != cb) {
            return ca;
        }
        return a[QStringLiteral("signal")].toInt() > b[QStringLiteral("signal")].toInt();
    });

    m_wifiNetworks.clear();
    for (const auto &m : sorted) {
        m_wifiNetworks.append(m);
    }
}

void InstallerController::connectWifi(const QString &ssid, const QString &password) {
    if (m_connectingWifi || ssid.isEmpty()) {
        return;
    }
    m_connectingWifi = true;
    m_wifiError.clear();
    emit networkChanged();

    QStringList args = {QStringLiteral("device"), QStringLiteral("wifi"),
                        QStringLiteral("connect"), ssid};
    if (!password.isEmpty()) {
        args << QStringLiteral("password") << password;
    }

    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus) {
        const QString err = QString::fromUtf8(proc->readAllStandardError()).trimmed();
        const QString out = QString::fromUtf8(proc->readAllStandardOutput()).trimmed();
        proc->deleteLater();
        m_connectingWifi = false;
        if (exitCode != 0) {
            m_wifiError = err.isEmpty() ? out : err;
        }
        pollWiredAndWifiStatus();
        scanWifi();
        emit networkChanged();
    });
    proc->start(QStringLiteral("nmcli"), args);
}

void InstallerController::fetchManifest() {
    if (m_loadingManifest) {
        return;
    }
    m_loadingManifest = true;
    m_manifestError.clear();
    emit manifestChanged();

    // Support local file path (for --manifest /path/to/manifest.json testing)
    if (QFileInfo::exists(m_manifestUrl)) {
        QFile f(m_manifestUrl);
        if (f.open(QIODevice::ReadOnly)) {
            parseManifestJson(f.readAll());
        } else {
            m_loadingManifest = false;
            m_manifestError = QStringLiteral("Cannot open local manifest: ") + m_manifestUrl;
            emit manifestChanged();
        }
        return;
    }

    QNetworkRequest req(QUrl{m_manifestUrl});
    req.setTransferTimeout(20000);
    req.setRawHeader("User-Agent", "moto-blanc-installer/1.0.0");
    QNetworkReply *reply = m_nam.get(req);
    connect(reply, &QNetworkReply::finished, this, [this, reply]() {
        const QByteArray body = reply->readAll();
        const auto netErr = reply->error();
        const QString errStr = reply->errorString();
        reply->deleteLater();

        if (netErr != QNetworkReply::NoError) {
            m_loadingManifest = false;
            m_manifestLoaded = false;
            m_manifestError = errStr;
            emit manifestChanged();
            return;
        }
        parseManifestJson(body);
    });
}

void InstallerController::parseManifestJson(const QByteArray &data) {
    QJsonParseError jerr;
    const QJsonDocument doc = QJsonDocument::fromJson(data, &jerr);
    if (jerr.error != QJsonParseError::NoError || !doc.isObject()) {
        m_loadingManifest = false;
        m_manifestLoaded = false;
        m_manifestError = QStringLiteral("Invalid manifest JSON: ") + jerr.errorString();
        emit manifestChanged();
        return;
    }

    const QJsonObject root = doc.object();
    const QJsonArray desktops = root.value(QStringLiteral("desktops")).toArray();
    if (desktops.isEmpty()) {
        m_loadingManifest = false;
        m_manifestLoaded = false;
        m_manifestError = QStringLiteral("Manifest contains no desktop profiles.");
        emit manifestChanged();
        return;
    }

    m_rawManifestBytes = data;
    m_releaseVersion = root.value(QStringLiteral("release_version")).toString(QStringLiteral("1.0.0"));
    m_desktopOptions.clear();
    m_androidVariants.clear();

    for (const QJsonValue &dv : desktops) {
        const QJsonObject d = dv.toObject();
        QVariantMap opt;
        opt[QStringLiteral("id")] = d.value(QStringLiteral("id")).toString();
        opt[QStringLiteral("recommended")] = d.value(QStringLiteral("recommended")).toBool(false);
        opt[QStringLiteral("pin_only")] = d.value(QStringLiteral("pin_only")).toBool(false);
        opt[QStringLiteral("name_en")] = d.value(QStringLiteral("name_en")).toString();
        opt[QStringLiteral("name_zh")] = d.value(QStringLiteral("name_zh")).toString();
        opt[QStringLiteral("description_en")] = d.value(QStringLiteral("description_en")).toString();
        opt[QStringLiteral("description_zh")] = d.value(QStringLiteral("description_zh")).toString();
        m_desktopOptions.append(opt);

        if (d.value(QStringLiteral("id")).toString() == QStringLiteral("robot-shell")) {
            const QJsonArray variants = d.value(QStringLiteral("android_variants")).toArray();
            for (const QJsonValue &vv : variants) {
                const QJsonObject v = vv.toObject();
                QVariantMap vmap;
                vmap[QStringLiteral("id")] = v.value(QStringLiteral("id")).toString();
                vmap[QStringLiteral("name_en")] = v.value(QStringLiteral("name_en")).toString();
                vmap[QStringLiteral("name_zh")] = v.value(QStringLiteral("name_zh")).toString();
                vmap[QStringLiteral("description_en")] = v.value(QStringLiteral("description_en")).toString();
                vmap[QStringLiteral("description_zh")] = v.value(QStringLiteral("description_zh")).toString();
                vmap[QStringLiteral("size_human")] = v.value(QStringLiteral("size_human")).toString();
                vmap[QStringLiteral("url")] = v.value(QStringLiteral("url")).toString();
                m_androidVariants.append(vmap);
            }
        }
    }

    m_loadingManifest = false;
    m_manifestLoaded = true;
    m_manifestError.clear();
    emit manifestChanged();
    validateAccount();
}

QString InstallerController::resolveBackendPath() const {
    const QString appDir = QCoreApplication::applicationDirPath();
    const QStringList candidates = {
        QStringLiteral("/usr/lib/moto-blanc-installer/moto-blanc-install-backend"),
        appDir + QStringLiteral("/../backend/moto-blanc-install-backend"),
        appDir + QStringLiteral("/moto-blanc-install-backend"),
    };
    for (const QString &p : candidates) {
        if (QFileInfo::exists(p)) {
            return QFileInfo(p).canonicalFilePath();
        }
    }
    return candidates.first();
}

void InstallerController::appendLogLine(const QString &line) {
    if (line.startsWith(QStringLiteral("@@PROGRESS "))) {
        const QString rest = line.mid(11).trimmed();
        const int sp = rest.indexOf(' ');
        if (sp > 0) {
            m_installProgress = rest.left(sp).toInt();
            m_installStage = rest.mid(sp + 1).trimmed();
        } else {
            m_installProgress = rest.toInt();
        }
        emit installChanged();
        return;
    }

    m_installLog.append(line);
    m_installLog.append('\n');
    // Cap log buffer at ~256 KiB so QML TextArea stays smooth during pacstrap
    if (m_installLog.size() > 262144) {
        m_installLog = m_installLog.right(200000);
    }
    emit installLogChanged();
}

void InstallerController::startInstall() {
    if (m_installing || !m_manifestLoaded || !m_accountValid) {
        return;
    }

    m_installing = true;
    m_installFinished = false;
    m_installSuccess = false;
    m_installProgress = 0;
    m_installStage = (m_language == QStringLiteral("zh_CN"))
                         ? QStringLiteral("准备安装环境...")
                         : QStringLiteral("Preparing installation...");
    m_installError.clear();
    m_installLog.clear();
    m_logBuffer.clear();
    emit installChanged();
    emit installLogChanged();

    // Write fetched manifest & install config into private 0600 temp files (password never in argv!)
    {
        QTemporaryFile mf(QDir::tempPath() + QStringLiteral("/blanc-manifest-XXXXXX.json"));
        mf.setAutoRemove(false);
        if (!mf.open()) {
            m_installing = false;
            m_installFinished = true;
            m_installError = QStringLiteral("Failed to stage manifest file.");
            emit installChanged();
            return;
        }
        mf.write(m_rawManifestBytes);
        mf.flush();
        m_tempManifestPath = mf.fileName();
    }

    {
        QJsonObject cfg;
        cfg[QStringLiteral("language")] = m_language;
        cfg[QStringLiteral("desktop")] = m_selectedDesktop;
        cfg[QStringLiteral("android_variant")] = m_selectedAndroidVariant;
        cfg[QStringLiteral("hostname")] = m_hostname;
        cfg[QStringLiteral("username")] = m_username;
        cfg[QStringLiteral("password")] = m_password;
        cfg[QStringLiteral("dry_run")] = m_dryRun;

        QTemporaryFile cf(QDir::tempPath() + QStringLiteral("/blanc-install-cfg-XXXXXX.json"));
        cf.setAutoRemove(false);
        if (!cf.open()) {
            m_installing = false;
            m_installFinished = true;
            m_installError = QStringLiteral("Failed to write install config.");
            emit installChanged();
            return;
        }
        cf.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner);
        cf.write(QJsonDocument(cfg).toJson(QJsonDocument::Indented));
        cf.flush();
        m_tempConfigPath = cf.fileName();
    }

    m_installProc = new QProcess(this);
    m_installProc->setProcessChannelMode(QProcess::MergedChannels);

    connect(m_installProc, &QProcess::readyReadStandardOutput, this, [this]() {
        m_logBuffer.append(QString::fromUtf8(m_installProc->readAllStandardOutput()));
        int nl = -1;
        while ((nl = m_logBuffer.indexOf('\n')) >= 0) {
            QString line = m_logBuffer.left(nl);
            if (line.endsWith('\r')) {
                line.chop(1);
            }
            m_logBuffer.remove(0, nl + 1);
            appendLogLine(line);
        }
    });

    connect(m_installProc, &QProcess::finished, this, [this](int exitCode, QProcess::ExitStatus status) {
        if (!m_logBuffer.isEmpty()) {
            appendLogLine(m_logBuffer);
            m_logBuffer.clear();
        }
        QFile::remove(m_tempConfigPath);
        QFile::remove(m_tempManifestPath);
        m_tempConfigPath.clear();
        m_tempManifestPath.clear();

        m_installing = false;
        m_installFinished = true;
        m_installSuccess = (status == QProcess::NormalExit && exitCode == 0);
        if (m_installSuccess) {
            m_installProgress = 100;
            m_installStage = (m_language == QStringLiteral("zh_CN"))
                                 ? QStringLiteral("安装完成")
                                 : QStringLiteral("Installation complete");
        } else {
            m_installError = (m_language == QStringLiteral("zh_CN"))
                                 ? QStringLiteral("安装过程出错（退出码 %1），请检查下方日志。").arg(exitCode)
                                 : QStringLiteral("Installation failed (exit code %1). Check log below.").arg(exitCode);
        }
        m_installProc->deleteLater();
        m_installProc = nullptr;
        emit installChanged();
    });

    const QString backend = resolveBackendPath();
    m_installProc->start(QStringLiteral("/usr/bin/python3"),
                         {QStringLiteral("-u"), backend,
                          QStringLiteral("--manifest"), m_tempManifestPath,
                          QStringLiteral("--config"), m_tempConfigPath});
}

void InstallerController::rebootSystem() {
    if (m_dryRun) {
        QCoreApplication::quit();
        return;
    }
    QProcess::startDetached(QStringLiteral("systemctl"), {QStringLiteral("reboot")});
}

void InstallerController::poweroffSystem() {
    if (m_dryRun) {
        QCoreApplication::quit();
        return;
    }
    QProcess::startDetached(QStringLiteral("systemctl"), {QStringLiteral("poweroff")});
}
