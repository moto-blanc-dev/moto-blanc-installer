#include "InstallerController.h"

#include <QCommandLineOption>
#include <QCommandLineParser>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>

int main(int argc, char *argv[]) {
    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("Arch Linux Installer"));
    app.setApplicationVersion(QStringLiteral("1.0.1"));

    QCommandLineParser parser;
    parser.addHelpOption();
    parser.addVersionOption();

    QCommandLineOption dryRunOpt(QStringLiteral("dry-run"),
                                 QStringLiteral("Run installer without modifying disk partitions."));
    QCommandLineOption manifestOpt(QStringLiteral("manifest"),
                                   QStringLiteral("Override manifest URL or local JSON path."),
                                   QStringLiteral("url"),
                                   QStringLiteral("https://raw.githubusercontent.com/moto-blanc-dev/moto-blanc-installer/main/manifest.json"));
    parser.addOption(dryRunOpt);
    parser.addOption(manifestOpt);
    parser.process(app);

    QQuickStyle::setStyle(QStringLiteral("Material"));

    InstallerController controller(parser.isSet(dryRunOpt), parser.value(manifestOpt));

    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty(QStringLiteral("installer"), &controller);
    const QUrl url(QStringLiteral("qrc:/qml/Main.qml"));
    QObject::connect(
        &engine, &QQmlApplicationEngine::objectCreationFailed,
        &app, []() { QCoreApplication::exit(-1); },
        Qt::QueuedConnection);
    engine.load(url);

    return app.exec();
}
