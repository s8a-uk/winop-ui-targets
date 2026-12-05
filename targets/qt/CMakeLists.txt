# QtTarget.exe: the Qt Widgets standard screen. Qt is found through CMAKE_PREFIX_PATH (build.ps1 passes $env:QT_ROOT_DIR)
cmake_minimum_required(VERSION 3.21)
project(QtTarget LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(Qt6 REQUIRED COMPONENTS Widgets)
qt_standard_project_setup()

qt_add_executable(QtTarget WIN32 main.cpp ../../shared/qt/target_protocol.h)
target_include_directories(QtTarget PRIVATE ../../shared/qt) # protocol 1, shared with qtquick
target_link_libraries(QtTarget PRIVATE Qt6::Widgets user32 shell32)
target_compile_definitions(QtTarget PRIVATE UNICODE _UNICODE NOMINMAX WIN32_LEAN_AND_MEAN)
if(MSVC)
    target_compile_options(QtTarget PRIVATE /W4 /utf-8)
endif()
