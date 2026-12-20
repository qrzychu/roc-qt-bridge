# The C++ todos, and its UI tests: the runner of examples/qt-comparison, made of
# parts of roc-qt's host. See README.md for the commands.
cmake_minimum_required(VERSION 3.21)
project(TodoApp LANGUAGES CXX)
set(CMAKE_CXX_STANDARD 20)

find_package(Qt6 6.8 REQUIRED COMPONENTS Core Gui Network Qml Quick Sql)
qt_standard_project_setup(REQUIRES 6.8)

# Next to the programs, so they find Qt's plugins and QML modules without
# environment variables (only Qt's bin folder on PATH, for its DLLs).
file(WRITE "${CMAKE_BINARY_DIR}/qt.conf"
    "[Paths]\nPrefix = ${QT6_INSTALL_PREFIX}\nPlugins = ${QT6_INSTALL_PLUGINS}\nQmlImports = ${QT6_INSTALL_QML}\n")

set(HOST "${CMAKE_CURRENT_SOURCE_DIR}/../../../host/src")
set(COMPARISON "${CMAKE_CURRENT_SOURCE_DIR}/../../qt-comparison")

# The runner of the UI tests, as in examples/qt-comparison/CMakeLists.txt.
add_library(runner STATIC "${COMPARISON}/no_roc_app.cpp")
foreach(name UiScript UiDialogs TestServer Clock Network Motion Taskbar Drawing RocListModel RowType Service Sqlite QtValue runtime)
    file(GLOB sources "${HOST}/${name}.cpp" "${HOST}/${name}.h")
    target_sources(runner PRIVATE ${sources})
endforeach()
target_include_directories(runner PUBLIC "${HOST}")
target_compile_definitions(runner PRIVATE QT_NO_KEYWORDS)
if(MSVC)
    target_compile_options(runner PRIVATE /utf-8 /permissive- /Zc:__cplusplus)
endif()
target_link_libraries(runner PUBLIC Qt6::Core Qt6::CorePrivate Qt6::GuiPrivate Qt6::Network Qt6::Qml Qt6::Quick Qt6::Sql)

# todoapp is the app; todoapp-test the same QML and view models, run by the UI tests.
foreach(target todoapp todoapp-test)
    if(target STREQUAL "todoapp-test")
        qt_add_executable(${target} "${COMPARISON}/uitest_main.cpp")
        target_link_libraries(${target} PRIVATE runner)
        target_compile_definitions(${target} PRIVATE QML_MODULE="TodoApp")
    else()
        qt_add_executable(${target} main.cpp)
    endif()
    qt_add_qml_module(${target}
        URI TodoApp
        VERSION 1.0
        OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/${target}/TodoApp"
        QML_FILES
            Main.qml
            TodoItem.qml
            TodoDetails.qml
        SOURCES
            todo.h
            todomodel.h todomodel.cpp
            mainviewmodel.h mainviewmodel.cpp
    )
    if(MSVC)
        target_compile_options(${target} PRIVATE /utf-8)
    endif()
    target_link_libraries(${target} PRIVATE Qt6::Quick)
endforeach()
