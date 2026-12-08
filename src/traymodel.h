// SPDX-License-Identifier: MIT
#pragma once

#include <QAbstractListModel>
#include <QDBusConnection>
#include <QImage>
#include <QPointer>
#include <QVariantMap>

class QDBusServiceWatcher;
class QQuickItem;
class QTimer;

// One StatusNotifierItem living on the session bus.
class SniItem : public QObject
{
    Q_OBJECT
public:
    SniItem(const QString &id, QObject *parent);

    QString id;      // as registered in the watcher: "<service><path>"
    QString service; // bus name
    QString path;    // object path

    QString title;
    QString status;
    QString category;
    QString toolTipTitle;
    QString toolTipText;
    QString menuPath;
    bool itemIsMenu = false;
    QVariant icon; // QString (theme icon name) or QIcon
    bool loaded = false;

    void refresh();

Q_SIGNALS:
    void changed(SniItem *item);

private:
    void applyProperties(const QVariantMap &props);
    QTimer *m_refreshTimer;
};

// StatusNotifierHost + list model for QML.
class TrayModel : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(int count READ count NOTIFY countChanged)
public:
    enum Roles {
        IdRole = Qt::UserRole + 1,
        TitleRole,
        IconRole,
        StatusRole,
        CategoryRole,
        ToolTipTitleRole,
        ToolTipTextRole,
        ItemIsMenuRole,
        HasMenuRole,
    };
    Q_ENUM(Roles)

    explicit TrayModel(QObject *parent = nullptr);
    ~TrayModel() override;

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;
    int count() const { return m_items.size(); }

    Q_INVOKABLE void activate(int row, QQuickItem *item);
    Q_INVOKABLE void secondaryActivate(int row, QQuickItem *item);
    Q_INVOKABLE void scroll(int row, int delta, bool horizontal);
    Q_INVOKABLE void showContextMenu(int row, QQuickItem *item);

Q_SIGNALS:
    void countChanged();

private Q_SLOTS:
    void onItemRegistered(const QString &id);
    void onItemUnregistered(const QString &id);

private:
    void initWatcher();
    void clear();
    int rowOf(const QString &id) const;
    void itemChanged(SniItem *item);
    void callItem(SniItem *item, const QString &method, const QVariantList &args);
    void showDBusMenu(SniItem *item, QQuickItem *anchor);
    static QPoint globalPos(QQuickItem *item);

    QDBusConnection m_bus;
    QString m_hostName;
    QDBusServiceWatcher *m_watcherWatcher;
    QList<SniItem *> m_items;
};
