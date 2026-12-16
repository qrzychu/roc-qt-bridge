# The C++ versions of the apps, and their UI tests: the same .scm files that test
# the Roc versions. From a VS 2022 x64 prompt, with Qt's bin folder on PATH:
#
#   cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_PREFIX_PATH=<qt prefix>
#   cmake --build build
#   build\calculator-cpp.exe
#   build\calculator-cpp-test.exe calculator\tests
cmake_minimum_required(VERSION 3.21)
project(qt_comparison LANGUAGES CXX)
set(CMAKE_CXX_STANDARD 20)
find_package(Qt6 6.8 REQUIRED COMPONENTS Core Gui Network Qml Quick Sql)
qt_standard_project_setup(REQUIRES 6.8)

set(HOST "${CMAKE_CURRENT_SOURCE_DIR}/../../host/src")

# The runner of the UI tests, with the parts of roc-qt's host it uses.
add_library(runner STATIC no_roc_app.cpp)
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

function(comparison_app name module)
    foreach(target ${name}-cpp ${name}-cpp-test)
        if(target MATCHES "-test$")
            add_executable(${target} uitest_main.cpp)
            target_link_libraries(${target} PRIVATE runner)
            target_compile_definitions(${target} PRIVATE QML_MODULE="${module}")
        else()
            add_executable(${target} ${name}/cpp/main.cpp)
        endif()
        set_source_files_properties(${name}/cpp/Main.qml PROPERTIES QT_RESOURCE_ALIAS Main.qml)
        qt_add_qml_module(${target} URI ${module} VERSION 1.0 OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/${target}/${module}"
            QML_FILES ${name}/cpp/Main.qml SOURCES ${ARGN})
        target_include_directories(${target} PRIVATE ${name}/cpp)
        target_compile_options(${target} PRIVATE /utf-8)
        target_link_libraries(${target} PRIVATE Qt6::Core Qt6::Gui Qt6::Qml Qt6::Quick)
    endforeach()
endfunction()

comparison_app(calculator CalculatorApp calculator/cpp/calculator.cpp calculator/cpp/calculator.h)
comparison_app(subscription SubscriptionApp subscription/cpp/subscription.cpp subscription/cpp/subscription.h)
