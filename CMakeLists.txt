cmake_minimum_required(VERSION 3.20)
project(moto-blanc-installer VERSION 1.0.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)

find_package(Qt6 REQUIRED COMPONENTS Core Gui Qml Quick QuickControls2 Network)

qt_add_executable(moto-blanc-installer
    src/main.cpp
    src/InstallerController.h
    src/InstallerController.cpp
    qml.qrc
)

target_link_libraries(moto-blanc-installer PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Qml
    Qt6::Quick
    Qt6::QuickControls2
    Qt6::Network
)

install(TARGETS moto-blanc-installer
    RUNTIME DESTINATION bin
)
install(PROGRAMS
    backend/moto-blanc-install-backend
    DESTINATION lib/moto-blanc-installer
)
install(PROGRAMS
    session/moto-blanc-installer-session
    DESTINATION bin
)
install(FILES
    systemd/moto-blanc-installer.service
    DESTINATION lib/systemd/system
)
install(FILES
    manifest.json
    DESTINATION share/moto-blanc-installer
)
install(FILES
    arch-ports.pub
    DESTINATION share/moto-blanc-installer
)
