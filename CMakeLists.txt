cmake_minimum_required(VERSION 3.20)
project(windowstray VERSION 1.0.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

include(GNUInstallDirs)

find_package(Qt6 6.5 REQUIRED COMPONENTS Core Gui Widgets DBus Qml Quick)
find_package(KF6WindowSystem 6.0 REQUIRED)

# Where the QML module goes. Distros: Qt's own qml dir; NixOS: lib/qt-6/qml.
if(NOT QML_INSTALL_DIR)
    get_target_property(_qmake Qt6::qmake IMPORTED_LOCATION)
    execute_process(COMMAND ${_qmake} -query QT_INSTALL_QML OUTPUT_VARIABLE _qtqml OUTPUT_STRIP_TRAILING_WHITESPACE)
    set(QML_INSTALL_DIR "${_qtqml}")
endif()
set(PLASMOID_INSTALL_DIR "${CMAKE_INSTALL_DATADIR}/plasma/plasmoids" CACHE PATH "Plasmoid install dir")

add_library(windowstrayplugin MODULE
    src/plugin.cpp
    src/traymodel.cpp
    src/traymodel.h
)
# Only link what the plugin really uses, so a prebuilt copy loads anywhere plasmashell runs.
target_link_options(windowstrayplugin PRIVATE "LINKER:--as-needed")
target_link_libraries(windowstrayplugin PRIVATE
    Qt6::Core Qt6::Gui Qt6::Widgets Qt6::DBus Qt6::Qml Qt6::Quick
    KF6::WindowSystem
)

set(_moddir "${QML_INSTALL_DIR}/org/windowstray/private")
install(TARGETS windowstrayplugin DESTINATION "${_moddir}")
install(FILES src/qmldir DESTINATION "${_moddir}")
install(DIRECTORY package/ DESTINATION "${PLASMOID_INSTALL_DIR}/org.windowstray")
