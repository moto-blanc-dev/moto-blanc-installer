#pragma once

#include <QNetworkAccessManager>
#include <QObject>
#include <QProcess>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

class InstallerController : public QObject {
    Q_OBJECT

    Q_PROPERTY(QString language READ language WRITE setLanguage NOTIFY languageChanged)
    Q_PROPERTY(bool dryRun READ dryRun CONSTANT)
    Q_PROPERTY(QString manifestUrl READ manifestUrl CONSTANT)

    // Network state
    Q_PROPERTY(bool scanningWifi READ scanningWifi NOTIFY networkChanged)
    Q_PROPERTY(bool connectingWifi READ connectingWifi NOTIFY networkChanged)
    Q_PROPERTY(QString wifiError READ wifiError NOTIFY networkChanged)
    Q_PROPERTY(bool wifiConnected READ wifiConnected NOTIFY networkChanged)
    Q_PROPERTY(QString connectedSsid READ connectedSsid NOTIFY networkChanged)
    Q_PROPERTY(bool wiredConnected READ wiredConnected NOTIFY networkChanged)
    Q_PROPERTY(QString wiredInterface READ wiredInterface NOTIFY networkChanged)
    Q_PROPERTY(QString wiredIp READ wiredIp NOTIFY networkChanged)
    Q_PROPERTY(bool networkReady READ networkReady NOTIFY networkChanged)
    Q_PROPERTY(QVariantList wifiNetworks READ wifiNetworks NOTIFY networkChanged)

    // Manifest & selection state
    Q_PROPERTY(bool loadingManifest READ loadingManifest NOTIFY manifestChanged)
    Q_PROPERTY(bool manifestLoaded READ manifestLoaded NOTIFY manifestChanged)
    Q_PROPERTY(QString manifestError READ manifestError NOTIFY manifestChanged)
    Q_PROPERTY(QString releaseVersion READ releaseVersion NOTIFY manifestChanged)
    Q_PROPERTY(QVariantList desktopOptions READ desktopOptions NOTIFY manifestChanged)
    Q_PROPERTY(QVariantList androidVariants READ androidVariants NOTIFY manifestChanged)

    Q_PROPERTY(QString selectedDesktop READ selectedDesktop WRITE setSelectedDesktop NOTIFY selectionChanged)
    Q_PROPERTY(QString selectedAndroidVariant READ selectedAndroidVariant WRITE setSelectedAndroidVariant NOTIFY selectionChanged)

    // Account state
    Q_PROPERTY(QString hostname READ hostname WRITE setHostname NOTIFY accountChanged)
    Q_PROPERTY(QString username READ username WRITE setUsername NOTIFY accountChanged)
    Q_PROPERTY(QString password READ password WRITE setPassword NOTIFY accountChanged)
    Q_PROPERTY(QString confirmPassword READ confirmPassword WRITE setConfirmPassword NOTIFY accountChanged)
    Q_PROPERTY(bool pinOnlyMode READ pinOnlyMode NOTIFY selectionChanged)
    Q_PROPERTY(QString accountError READ accountError NOTIFY accountChanged)
    Q_PROPERTY(bool accountValid READ accountValid NOTIFY accountChanged)

    // Installation state
    Q_PROPERTY(bool installing READ installing NOTIFY installChanged)
    Q_PROPERTY(bool installFinished READ installFinished NOTIFY installChanged)
    Q_PROPERTY(bool installSuccess READ installSuccess NOTIFY installChanged)
    Q_PROPERTY(int installProgress READ installProgress NOTIFY installChanged)
    Q_PROPERTY(QString installStage READ installStage NOTIFY installChanged)
    Q_PROPERTY(QString installError READ installError NOTIFY installChanged)
    Q_PROPERTY(QString installLog READ installLog NOTIFY installLogChanged)

public:
    explicit InstallerController(bool dryRun, const QString &manifestUrl, QObject *parent = nullptr);

    QString language() const { return m_language; }
    void setLanguage(const QString &lang);

    bool dryRun() const { return m_dryRun; }
    QString manifestUrl() const { return m_manifestUrl; }

    bool scanningWifi() const { return m_scanningWifi; }
    bool connectingWifi() const { return m_connectingWifi; }
    QString wifiError() const { return m_wifiError; }
    bool wifiConnected() const { return m_wifiConnected; }
    QString connectedSsid() const { return m_connectedSsid; }
    bool wiredConnected() const { return m_wiredConnected; }
    QString wiredInterface() const { return m_wiredInterface; }
    QString wiredIp() const { return m_wiredIp; }
    bool networkReady() const { return m_wifiConnected || m_wiredConnected; }
    QVariantList wifiNetworks() const { return m_wifiNetworks; }

    bool loadingManifest() const { return m_loadingManifest; }
    bool manifestLoaded() const { return m_manifestLoaded; }
    QString manifestError() const { return m_manifestError; }
    QString releaseVersion() const { return m_releaseVersion; }
    QVariantList desktopOptions() const { return m_desktopOptions; }
    QVariantList androidVariants() const { return m_androidVariants; }

    QString selectedDesktop() const { return m_selectedDesktop; }
    void setSelectedDesktop(const QString &id);

    QString selectedAndroidVariant() const { return m_selectedAndroidVariant; }
    void setSelectedAndroidVariant(const QString &id);

    QString hostname() const { return m_hostname; }
    void setHostname(const QString &v);
    QString username() const { return m_username; }
    void setUsername(const QString &v);
    QString password() const { return m_password; }
    void setPassword(const QString &v);
    QString confirmPassword() const { return m_confirmPassword; }
    void setConfirmPassword(const QString &v);

    bool pinOnlyMode() const { return m_selectedDesktop == QStringLiteral("robot-shell"); }
    QString accountError() const { return m_accountError; }
    bool accountValid() const { return m_accountValid; }

    bool installing() const { return m_installing; }
    bool installFinished() const { return m_installFinished; }
    bool installSuccess() const { return m_installSuccess; }
    int installProgress() const { return m_installProgress; }
    QString installStage() const { return m_installStage; }
    QString installError() const { return m_installError; }
    QString installLog() const { return m_installLog; }

    Q_INVOKABLE void refreshNetwork();
    Q_INVOKABLE void scanWifi();
    Q_INVOKABLE void connectWifi(const QString &ssid, const QString &password);
    Q_INVOKABLE void fetchManifest();
    Q_INVOKABLE void startInstall();
    Q_INVOKABLE void rebootSystem();
    Q_INVOKABLE void poweroffSystem();

signals:
    void languageChanged();
    void networkChanged();
    void manifestChanged();
    void selectionChanged();
    void accountChanged();
    void installChanged();
    void installLogChanged();

private:
    bool isUsbGadgetInterface(const QString &iface) const;
    void pollWiredAndWifiStatus();
    void parseWifiListOutput(const QString &output);
    void parseManifestJson(const QByteArray &data);
    void validateAccount();
    void appendLogLine(const QString &line);
    QString resolveBackendPath() const;

    QString m_language = QStringLiteral("zh_CN");
    bool m_dryRun = false;
    QString m_manifestUrl;

    QNetworkAccessManager m_nam;
    QTimer m_netPollTimer;

    bool m_scanningWifi = false;
    bool m_connectingWifi = false;
    QString m_wifiError;
    bool m_wifiConnected = false;
    QString m_connectedSsid;
    bool m_wiredConnected = false;
    QString m_wiredInterface;
    QString m_wiredIp;
    QVariantList m_wifiNetworks;

    bool m_loadingManifest = false;
    bool m_manifestLoaded = false;
    QString m_manifestError;
    QString m_releaseVersion;
    QByteArray m_rawManifestBytes;
    QVariantList m_desktopOptions;
    QVariantList m_androidVariants;

    QString m_selectedDesktop = QStringLiteral("robot-shell");
    QString m_selectedAndroidVariant = QStringLiteral("vanilla");

    QString m_hostname = QStringLiteral("razr-fold");
    QString m_username;
    QString m_password;
    QString m_confirmPassword;
    QString m_accountError;
    bool m_accountValid = false;

    bool m_installing = false;
    bool m_installFinished = false;
    bool m_installSuccess = false;
    int m_installProgress = 0;
    QString m_installStage;
    QString m_installError;
    QString m_installLog;
    QString m_logBuffer;
    QProcess *m_installProc = nullptr;
    QString m_tempConfigPath;
    QString m_tempManifestPath;
};
