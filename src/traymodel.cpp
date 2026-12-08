// SPDX-License-Identifier: MIT
#include "traymodel.h"

#include <QAction>
#include <QActionGroup>
#include <QCoreApplication>
#include <QCursor>
#include <QDBusArgument>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusServiceWatcher>
#include <QDBusVariant>
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFuture>
#include <QIcon>
#include <QMenu>
#include <QPixmap>
#include <QQuickItem>
#include <QQuickWindow>
#include <QTimer>
#include <QtEndian>

#include <KWaylandExtras>
#include <KWindowSystem>

using namespace Qt::StringLiterals;

namespace
{
const QString kWatcherService = u"org.kde.StatusNotifierWatcher"_s;
const QString kWatcherPath = u"/StatusNotifierWatcher"_s;
const QString kWatcherIface = u"org.kde.StatusNotifierWatcher"_s;
const QString kItemIface = u"org.kde.StatusNotifierItem"_s;
const QString kPropsIface = u"org.freedesktop.DBus.Properties"_s;
const QString kMenuIface = u"com.canonical.dbusmenu"_s;

int s_hostCounter = 0;

// ---- SNI icon helpers ------------------------------------------------------

// a(iiay): ARGB32, network byte order
QList<QImage> parsePixmaps(const QVariant &v)
{
    QList<QImage> out;
    if (!v.canConvert<QDBusArgument>()) {
        return out;
    }
    const QDBusArgument arg = v.value<QDBusArgument>();
    if (arg.currentType() != QDBusArgument::ArrayType) {
        return out;
    }
    arg.beginArray();
    while (!arg.atEnd()) {
        int w = 0, h = 0;
        QByteArray bytes;
        arg.beginStructure();
        arg >> w >> h >> bytes;
        arg.endStructure();
        if (w <= 0 || h <= 0 || bytes.size() < w * h * 4) {
            continue;
        }
        QImage img(w, h, QImage::Format_ARGB32);
        const auto *src = reinterpret_cast<const quint32 *>(bytes.constData());
        for (int y = 0; y < h; ++y) {
            auto *line = reinterpret_cast<quint32 *>(img.scanLine(y));
            for (int x = 0; x < w; ++x) {
                line[x] = qFromBigEndian(src[y * w + x]);
            }
        }
        out << img;
    }
    arg.endArray();
    return out;
}

QString findInThemePath(const QString &themePath, const QString &name)
{
    if (themePath.isEmpty() || name.isEmpty()) {
        return {};
    }
    static const QStringList exts{u".svg"_s, u".svgz"_s, u".png"_s, u".xpm"_s};
    QString best;
    int bestSize = -1;
    QDirIterator it(themePath, QDir::Files, QDirIterator::Subdirectories | QDirIterator::FollowSymlinks);
    while (it.hasNext()) {
        const QString f = it.next();
        const QString base = it.fileInfo().fileName();
        for (const QString &e : exts) {
            if (base == name + e) {
                // prefer scalable, then the biggest raster
                const int size = e.startsWith(u".svg"_s) ? INT_MAX : it.fileInfo().size();
                if (size > bestSize) {
                    best = f;
                    bestSize = size;
                }
            }
        }
    }
    return best;
}

QVariant resolveIcon(const QString &name, const QVariant &pixmaps, const QString &themePath)
{
    if (!name.isEmpty()) {
        if (QDir::isAbsolutePath(name) && QFile::exists(name)) {
            return QIcon(name);
        }
        const QString file = findInThemePath(themePath, name);
        if (!file.isEmpty()) {
            return QIcon(file);
        }
        if (QIcon::hasThemeIcon(name)) {
            return name; // keep it a name so Kirigami can recolor symbolic icons
        }
    }
    const QList<QImage> imgs = parsePixmaps(pixmaps);
    if (!imgs.isEmpty()) {
        QIcon icon;
        for (const QImage &img : imgs) {
            icon.addPixmap(QPixmap::fromImage(img));
        }
        return icon;
    }
    return name.isEmpty() ? QVariant() : QVariant(name);
}

// ---- dbusmenu ----------------------------------------------------------------

struct MenuNode {
    int id = 0;
    QVariantMap props;
    QList<MenuNode> children;
};

void parseMenuNode(const QDBusArgument &arg, MenuNode &node)
{
    arg.beginStructure();
    arg >> node.id >> node.props;
    arg.beginArray();
    while (!arg.atEnd()) {
        QDBusVariant dv;
        arg >> dv;
        const QVariant v = dv.variant();
        if (v.canConvert<QDBusArgument>()) {
            MenuNode child;
            parseMenuNode(v.value<QDBusArgument>(), child);
            node.children << child;
        }
    }
    arg.endArray();
    arg.endStructure();
}

QString fixMnemonic(QString label)
{
    // dbusmenu uses '_' as accelerator marker and "__" for a literal underscore
    label.replace(u'&', u"&&"_s);
    QString out;
    out.reserve(label.size());
    for (int i = 0; i < label.size(); ++i) {
        if (label[i] == u'_') {
            if (i + 1 < label.size() && label[i + 1] == u'_') {
                out += u'_';
                ++i;
            } else {
                out += u'&';
            }
        } else {
            out += label[i];
        }
    }
    return out;
}

void sendMenuEvent(const QString &service, const QString &path, int id, const QString &eventId)
{
    auto msg = QDBusMessage::createMethodCall(service, path, kMenuIface, u"Event"_s);
    msg << id << eventId << QVariant::fromValue(QDBusVariant(0)) << static_cast<uint>(QDateTime::currentSecsSinceEpoch());
    QDBusConnection::sessionBus().asyncCall(msg);
}

void buildMenu(QMenu *menu, const MenuNode &node, const QString &service, const QString &path)
{
    QActionGroup *radioGroup = nullptr;
    for (const MenuNode &child : node.children) {
        const QVariantMap &p = child.props;
        if (p.contains(u"visible"_s) && !p.value(u"visible"_s).toBool()) {
            continue;
        }
        if (p.value(u"type"_s).toString() == u"separator"_s) {
            menu->addSeparator();
            radioGroup = nullptr;
            continue;
        }
        const QString label = fixMnemonic(p.value(u"label"_s).toString());
        QAction *action;
        if (!child.children.isEmpty() || p.value(u"children-display"_s).toString() == u"submenu"_s) {
            QMenu *sub = menu->addMenu(label);
            buildMenu(sub, child, service, path);
            const int id = child.id;
            QObject::connect(sub, &QMenu::aboutToShow, sub, [service, path, id] {
                sendMenuEvent(service, path, id, u"opened"_s);
            });
            action = sub->menuAction();
        } else {
            action = menu->addAction(label);
            const int id = child.id;
            QObject::connect(action, &QAction::triggered, action, [service, path, id] {
                sendMenuEvent(service, path, id, u"clicked"_s);
            });
        }

        const QString iconName = p.value(u"icon-name"_s).toString();
        if (!iconName.isEmpty()) {
            action->setIcon(QIcon::fromTheme(iconName));
        } else if (p.contains(u"icon-data"_s)) {
            QPixmap pm;
            if (pm.loadFromData(p.value(u"icon-data"_s).toByteArray())) {
                action->setIcon(QIcon(pm));
            }
        }
        if (p.contains(u"enabled"_s)) {
            action->setEnabled(p.value(u"enabled"_s).toBool());
        }
        const QString toggle = p.value(u"toggle-type"_s).toString();
        if (toggle == u"checkmark"_s || toggle == u"radio"_s) {
            action->setCheckable(true);
            action->setChecked(p.value(u"toggle-state"_s).toInt() == 1);
            if (toggle == u"radio"_s) {
                if (!radioGroup) {
                    radioGroup = new QActionGroup(menu);
                }
                radioGroup->addAction(action);
            }
        }
    }
}

} // namespace

// ============================================================================
// SniItem
// ============================================================================

SniItem::SniItem(const QString &id_, QObject *parent)
    : QObject(parent)
    , id(id_)
    , m_refreshTimer(new QTimer(this))
{
    const int slash = id.indexOf(u'/');
    if (slash > 0) {
        service = id.left(slash);
        path = id.mid(slash);
    } else {
        service = id;
        path = u"/StatusNotifierItem"_s;
    }

    // Coalesce bursts of New* signals into one GetAll.
    m_refreshTimer->setSingleShot(true);
    m_refreshTimer->setInterval(30);
    connect(m_refreshTimer, &QTimer::timeout, this, &SniItem::refresh);

    auto bus = QDBusConnection::sessionBus();
    for (const char *sig : {"NewTitle", "NewIcon", "NewAttentionIcon", "NewOverlayIcon", "NewToolTip", "NewMenu"}) {
        bus.connect(service, path, kItemIface, QString::fromLatin1(sig), m_refreshTimer, SLOT(start()));
    }
    // NewStatus carries an argument; a plain no-arg slot still matches.
    bus.connect(service, path, kItemIface, u"NewStatus"_s, m_refreshTimer, SLOT(start()));
}

void SniItem::refresh()
{
    auto msg = QDBusMessage::createMethodCall(service, path, kPropsIface, u"GetAll"_s);
    msg << kItemIface;
    auto *w = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(msg), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *w) {
        w->deleteLater();
        QDBusPendingReply<QVariantMap> reply = *w;
        if (reply.isError()) {
            return;
        }
        applyProperties(reply.value());
    });
}

void SniItem::applyProperties(const QVariantMap &props)
{
    title = props.value(u"Title"_s).toString();
    status = props.value(u"Status"_s).toString();
    category = props.value(u"Category"_s).toString();
    itemIsMenu = props.value(u"ItemIsMenu"_s).toBool();

    const QVariant menu = props.value(u"Menu"_s);
    menuPath = menu.canConvert<QDBusObjectPath>() ? menu.value<QDBusObjectPath>().path() : menu.toString();
    if (menuPath == u"/NO_DBUSMENU"_s || menuPath == u"/"_s) {
        menuPath.clear();
    }

    toolTipTitle.clear();
    toolTipText.clear();
    const QVariant tt = props.value(u"ToolTip"_s);
    if (tt.canConvert<QDBusArgument>()) {
        const QDBusArgument arg = tt.value<QDBusArgument>();
        if (arg.currentType() == QDBusArgument::StructureType) {
            QString iconName;
            arg.beginStructure();
            arg >> iconName;
            // skip a(iiay)
            arg.beginArray();
            while (!arg.atEnd()) {
                int w, h;
                QByteArray b;
                arg.beginStructure();
                arg >> w >> h >> b;
                arg.endStructure();
            }
            arg.endArray();
            arg >> toolTipTitle >> toolTipText;
            arg.endStructure();
        }
    }

    const QString themePath = props.value(u"IconThemePath"_s).toString();
    QVariant newIcon;
    if (status == u"NeedsAttention"_s) {
        newIcon = resolveIcon(props.value(u"AttentionIconName"_s).toString(), props.value(u"AttentionIconPixmap"_s), themePath);
    }
    if (!newIcon.isValid()) {
        newIcon = resolveIcon(props.value(u"IconName"_s).toString(), props.value(u"IconPixmap"_s), themePath);
    }
    icon = newIcon.isValid() ? newIcon : QVariant(u"application-x-executable"_s);

    Q_EMIT changed(this);
}

// ============================================================================
// TrayModel
// ============================================================================

TrayModel::TrayModel(QObject *parent)
    : QAbstractListModel(parent)
    , m_bus(QDBusConnection::sessionBus())
    , m_watcherWatcher(new QDBusServiceWatcher(kWatcherService, m_bus, QDBusServiceWatcher::WatchForOwnerChange, this))
{
    m_hostName = u"org.kde.StatusNotifierHost-%1-wt%2"_s.arg(QCoreApplication::applicationPid()).arg(++s_hostCounter);
    m_bus.registerService(m_hostName);

    connect(m_watcherWatcher, &QDBusServiceWatcher::serviceOwnerChanged, this, [this](const QString &, const QString &, const QString &newOwner) {
        clear();
        if (!newOwner.isEmpty()) {
            initWatcher();
        }
    });

    m_bus.connect(kWatcherService, kWatcherPath, kWatcherIface, u"StatusNotifierItemRegistered"_s, this, SLOT(onItemRegistered(QString)));
    m_bus.connect(kWatcherService, kWatcherPath, kWatcherIface, u"StatusNotifierItemUnregistered"_s, this, SLOT(onItemUnregistered(QString)));

    if (m_bus.interface()->isServiceRegistered(kWatcherService)) {
        initWatcher();
    } else {
        // kded normally provides the watcher; ask D-Bus to start it if it isn't up yet
        m_bus.interface()->startService(kWatcherService);
    }
}

TrayModel::~TrayModel()
{
    m_bus.unregisterService(m_hostName);
}

void TrayModel::initWatcher()
{
    auto reg = QDBusMessage::createMethodCall(kWatcherService, kWatcherPath, kWatcherIface, u"RegisterStatusNotifierHost"_s);
    reg << m_hostName;
    m_bus.asyncCall(reg);

    auto get = QDBusMessage::createMethodCall(kWatcherService, kWatcherPath, kPropsIface, u"Get"_s);
    get << kWatcherIface << u"RegisteredStatusNotifierItems"_s;
    auto *w = new QDBusPendingCallWatcher(m_bus.asyncCall(get), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *w) {
        w->deleteLater();
        QDBusPendingReply<QDBusVariant> reply = *w;
        if (reply.isError()) {
            return;
        }
        const QStringList ids = reply.value().variant().toStringList();
        for (const QString &id : ids) {
            onItemRegistered(id);
        }
    });
}

void TrayModel::clear()
{
    if (m_items.isEmpty()) {
        return;
    }
    beginResetModel();
    qDeleteAll(m_items);
    m_items.clear();
    endResetModel();
    Q_EMIT countChanged();
}

int TrayModel::rowOf(const QString &id) const
{
    for (int i = 0; i < m_items.size(); ++i) {
        if (m_items[i]->id == id) {
            return i;
        }
    }
    return -1;
}

void TrayModel::onItemRegistered(const QString &id)
{
    if (id.isEmpty() || rowOf(id) >= 0) {
        return;
    }
    auto *item = new SniItem(id, this);
    connect(item, &SniItem::changed, this, &TrayModel::itemChanged);
    // The row appears only once its properties are known, so QML never shows an empty tile.
    item->refresh();
    m_items.append(item);
}

void TrayModel::onItemUnregistered(const QString &id)
{
    const int row = rowOf(id);
    if (row < 0) {
        return;
    }
    SniItem *item = m_items[row];
    const bool visible = item->loaded;
    if (visible) {
        // visible rows are the loaded ones; compute visible index
        int vrow = 0;
        for (int i = 0; i < row; ++i) {
            vrow += m_items[i]->loaded ? 1 : 0;
        }
        beginRemoveRows({}, vrow, vrow);
        m_items.removeAt(row);
        endRemoveRows();
        Q_EMIT countChanged();
    } else {
        m_items.removeAt(row);
    }
    item->deleteLater();
}

void TrayModel::itemChanged(SniItem *item)
{
    int vrow = 0;
    for (SniItem *it : std::as_const(m_items)) {
        if (it == item) {
            break;
        }
        vrow += it->loaded ? 1 : 0;
    }
    if (!item->loaded) {
        beginInsertRows({}, vrow, vrow);
        item->loaded = true;
        endInsertRows();
        Q_EMIT countChanged();
    } else {
        const QModelIndex idx = index(vrow);
        Q_EMIT dataChanged(idx, idx);
    }
}

int TrayModel::rowCount(const QModelIndex &parent) const
{
    if (parent.isValid()) {
        return 0;
    }
    int n = 0;
    for (SniItem *it : m_items) {
        n += it->loaded ? 1 : 0;
    }
    return n;
}

static SniItem *visibleAt(const QList<SniItem *> &items, int row)
{
    if (row < 0) {
        return nullptr;
    }
    for (SniItem *it : items) {
        if (!it->loaded) {
            continue;
        }
        if (row-- == 0) {
            return it;
        }
    }
    return nullptr;
}

QVariant TrayModel::data(const QModelIndex &index, int role) const
{
    SniItem *it = visibleAt(m_items, index.row());
    if (!it) {
        return {};
    }
    switch (role) {
    case IdRole:
        return it->id;
    case Qt::DisplayRole:
    case TitleRole:
        return it->title;
    case IconRole:
        return it->icon;
    case StatusRole:
        return it->status;
    case CategoryRole:
        return it->category;
    case ToolTipTitleRole:
        return it->toolTipTitle.isEmpty() ? it->title : it->toolTipTitle;
    case ToolTipTextRole:
        return it->toolTipText;
    case ItemIsMenuRole:
        return it->itemIsMenu;
    case HasMenuRole:
        return !it->menuPath.isEmpty();
    }
    return {};
}

QHash<int, QByteArray> TrayModel::roleNames() const
{
    return {
        {IdRole, "itemId"},
        {TitleRole, "title"},
        {IconRole, "icon"},
        {StatusRole, "status"},
        {CategoryRole, "category"},
        {ToolTipTitleRole, "toolTipTitle"},
        {ToolTipTextRole, "toolTipText"},
        {ItemIsMenuRole, "itemIsMenu"},
        {HasMenuRole, "hasMenu"},
    };
}

QPoint TrayModel::globalPos(QQuickItem *item)
{
    if (!item) {
        return QCursor::pos();
    }
    return item->mapToGlobal(QPointF(item->width() / 2, item->height() / 2)).toPoint();
}

void TrayModel::callItem(SniItem *item, const QString &method, const QVariantList &args)
{
    auto msg = QDBusMessage::createMethodCall(item->service, item->path, kItemIface, method);
    msg.setArguments(args);
    m_bus.asyncCall(msg);
}

void TrayModel::activate(int row, QQuickItem *anchor)
{
    SniItem *it = visibleAt(m_items, row);
    if (!it) {
        return;
    }
    const QPoint p = globalPos(anchor);
    const QVariantList args{p.x(), p.y()};

    QWindow *win = anchor ? anchor->window() : nullptr;
    if (KWindowSystem::isPlatformWayland() && win) {
        // Hand the app an activation token so KWin lets it raise its window.
        QPointer<SniItem> guard(it);
        KWaylandExtras::xdgActivationToken(win, QString()).then(this, [this, guard, args](const QString &token) {
            if (!guard) {
                return;
            }
            if (!token.isEmpty()) {
                callItem(guard, u"ProvideXdgActivationToken"_s, {token});
            }
            callItem(guard, u"Activate"_s, args);
        });
        return;
    }
    callItem(it, u"Activate"_s, args);
}

void TrayModel::secondaryActivate(int row, QQuickItem *anchor)
{
    if (SniItem *it = visibleAt(m_items, row)) {
        const QPoint p = globalPos(anchor);
        callItem(it, u"SecondaryActivate"_s, {p.x(), p.y()});
    }
}

void TrayModel::scroll(int row, int delta, bool horizontal)
{
    if (SniItem *it = visibleAt(m_items, row)) {
        callItem(it, u"Scroll"_s, {delta, horizontal ? u"horizontal"_s : u"vertical"_s});
    }
}

void TrayModel::showContextMenu(int row, QQuickItem *anchor)
{
    SniItem *it = visibleAt(m_items, row);
    if (!it) {
        return;
    }
    if (!it->menuPath.isEmpty()) {
        showDBusMenu(it, anchor);
    } else {
        const QPoint p = globalPos(anchor);
        callItem(it, u"ContextMenu"_s, {p.x(), p.y()});
    }
}

void TrayModel::showDBusMenu(SniItem *item, QQuickItem *anchor)
{
    const QString service = item->service;
    const QString path = item->menuPath;
    QPointer<QQuickItem> anchorGuard(anchor);

    auto about = QDBusMessage::createMethodCall(service, path, kMenuIface, u"AboutToShow"_s);
    about << 0;
    m_bus.asyncCall(about);

    auto get = QDBusMessage::createMethodCall(service, path, kMenuIface, u"GetLayout"_s);
    get << 0 << -1 << QStringList();
    auto *w = new QDBusPendingCallWatcher(m_bus.asyncCall(get), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [service, path, anchorGuard](QDBusPendingCallWatcher *w) {
        w->deleteLater();
        const QDBusMessage reply = w->reply();
        if (reply.type() != QDBusMessage::ReplyMessage || reply.arguments().size() < 2) {
            return;
        }
        MenuNode root;
        parseMenuNode(reply.arguments().at(1).value<QDBusArgument>(), root);
        if (root.children.isEmpty()) {
            return;
        }

        auto *menu = new QMenu;
        menu->setAttribute(Qt::WA_DeleteOnClose);
        buildMenu(menu, root, service, path);
        QObject::connect(menu, &QMenu::aboutToShow, menu, [service, path] {
            sendMenuEvent(service, path, 0, u"opened"_s);
        });
        QObject::connect(menu, &QMenu::aboutToHide, menu, [service, path] {
            sendMenuEvent(service, path, 0, u"closed"_s);
        });

        QPoint pos = QCursor::pos();
        if (anchorGuard && anchorGuard->window()) {
            // On Wayland a menu needs a transient parent to become an xdg_popup.
            menu->winId();
            menu->windowHandle()->setTransientParent(anchorGuard->window());
            pos = anchorGuard->mapToGlobal(QPointF(anchorGuard->width() / 2, anchorGuard->height() / 2)).toPoint();
        }
        menu->popup(pos);
    });
}
