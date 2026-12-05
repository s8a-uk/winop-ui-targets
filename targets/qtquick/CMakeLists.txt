# QtQuickTarget.exe: the Qt Quick standard screen, Main.qml compiled into the exe. Qt is found through CMAKE_PREFIX_PATH
# (build.ps1 passes $env:QT_ROOT_DIR)
cmake_minimum_required(VERSION 3.21)
project(QtQuickTarget LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(Qt6 REQUIRED COMPONENTS Quick)
qt_standard_project_setup(REQUIRES 6.8)

qt_add_executable(QtQuickTarget WIN32 main.cpp ../../shared/qt/target_protocol.h)
qt_add_qml_module(QtQuickTarget URI WinOpQtQuick VERSION 1.0 QML_FILES Main.qml)
target_include_directories(QtQuickTarget PRIVATE ../../shared/qt) # protocol 1, shared with qt
target_link_libraries(QtQuickTarget PRIVATE Qt6::Quick user32 shell32)
target_compile_definitions(QtQuickTarget PRIVATE UNICODE _UNICODE NOMINMAX WIN32_LEAN_AND_MEAN)
if(MSVC)
    target_compile_options(QtQuickTarget PRIVATE /W4 /utf-8)
endif()
