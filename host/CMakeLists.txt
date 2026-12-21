cmake_minimum_required(VERSION 3.21)
# Compiler checks build static libraries instead of linking test exes, which
# endpoint security here sometimes locks (LNK1168). Elsewhere CMake
# needs a real link to find out where the system keeps its libraries.
if(CMAKE_HOST_WIN32)
    set(CMAKE_TRY_COMPILE_TARGET_TYPE STATIC_LIBRARY)
endif()
project(roc_qt_host LANGUAGES CXX)

# The Roc linker (lld-link) links host.lib with the app object; it reads only
# the files listed under `targets.x64win` in platform/main.roc, all from
# platform/targets/x64win. So this project builds host.lib there and copies
# every import library the host needs next to it.

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
# Must match Qt's DLL CRT; lld-link then resolves it via msvcrt.lib.
set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreadedDLL")
# No /GL: lld-link can't read MSVC link-time-code-generation objects.
set(CMAKE_INTERPROCEDURAL_OPTIMIZATION OFF)
set(CMAKE_AUTOMOC ON)

# `roc-qt host` passes CMAKE_PREFIX_PATH. Without it (an editor's own
# configure), look where the CLI looks: ROC_QT_PREFIX, or tools\qtenv\Library
# next to the bridge.
if(NOT CMAKE_PREFIX_PATH AND NOT Qt6_DIR)
    if(DEFINED ENV{ROC_QT_PREFIX})
        list(APPEND CMAKE_PREFIX_PATH "$ENV{ROC_QT_PREFIX}")
    else()
        list(APPEND CMAKE_PREFIX_PATH "${CMAKE_CURRENT_SOURCE_DIR}/../../tools/qtenv/Library")
    endif()
endif()
find_package(Qt6 REQUIRED COMPONENTS Core Gui Network Qml Quick Sql)

if(WIN32)
    set(ROC_TARGET x64win)
else()
    set(ROC_TARGET x64glibc)
    # The Roc linker makes position independent executables.
    set(CMAKE_POSITION_INDEPENDENT_CODE ON)
endif()
set(TARGET_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../platform/targets/${ROC_TARGET}")

# Everything but the entry point: shared by host.lib (release) and the dev exe.
set(HOST_SOURCES
    src/runtime.cpp
    src/Host.cpp
    src/Host.h
    src/RocApp.h
    src/RocObject.cpp
    src/RocObject.h
    src/Service.cpp
    src/Service.h
    src/services.cpp
    src/Clipboard.cpp
    src/Clipboard.h
    src/Files.cpp
    src/Files.h
    src/Clock.cpp
    src/Clock.h
    src/Http.cpp
    src/Http.h
    src/Network.cpp
    src/Network.h
    src/Tcp.cpp
    src/Tcp.h
    src/Telemetry.cpp
    src/Telemetry.h
    src/Devices.h
    src/Pty.h
    src/WindowFrame.cpp
    src/WindowFrame.h
    src/Motion.cpp
    src/Motion.h
    src/Taskbar.cpp
    src/Taskbar.h
    src/Translations.cpp
    src/Translations.h
    src/Sqlite.cpp
    src/Sqlite.h
    src/Drawing.cpp
    src/Drawing.h
    src/RocGroup.cpp
    src/RocGroup.h
    src/RocListModel.cpp
    src/RocListModel.h
    src/QmlTypes.cpp
    src/QmlTypes.h
    src/TypeInfo.cpp
    src/TypeInfo.h
    src/RowType.cpp
    src/RowType.h
    src/QtValue.cpp
    src/QtValue.h
    src/roc_rt.h
    src/generated/roc_platform_abi.h
)

# These are written for the Windows API. Elsewhere they only say so.
if(WIN32)
    list(APPEND HOST_SOURCES src/Devices.cpp src/Pty.cpp)
else()
    list(APPEND HOST_SOURCES src/NotAvailable.cpp)
endif()

add_library(host STATIC src/main.cpp src/PackageCheck.cpp src/PackageCheck.h src/static_app.cpp ${HOST_SOURCES})
target_include_directories(host PRIVATE src)
# The generated ABI header has fields named `signals`; Qt's keyword macros
# would rewrite them.
target_compile_definitions(host PRIVATE QT_NO_KEYWORDS)
target_link_libraries(host PRIVATE Qt6::Core Qt6::CorePrivate Qt6::Gui Qt6::Network Qt6::Qml Qt6::Quick Qt6::Sql)
# /Zl: don't embed default-library directives; the platform lists the CRT
# libraries explicitly and lld-link runs with /nodefaultlib anyway.
if(MSVC)
    target_compile_options(host PRIVATE /Zl /utf-8 /permissive- /Zc:__cplusplus)
endif()
set_target_properties(host PROPERTIES
    OUTPUT_NAME host
    ARCHIVE_OUTPUT_DIRECTORY "${TARGET_DIR}"
    ARCHIVE_OUTPUT_DIRECTORY_RELEASE "${TARGET_DIR}"
    ARCHIVE_OUTPUT_DIRECTORY_DEBUG "${TARGET_DIR}"
)

# MSVC CRT and Windows SDK import libraries, from the vcvars environment (LIB).
set(SYSTEM_LIBS msvcrt.lib vcruntime.lib msvcprt.lib ucrt.lib oldnames.lib
    kernel32.lib user32.lib shell32.lib advapi32.lib ole32.lib dxgi.lib iphlpapi.lib pdh.lib cfgmgr32.lib hid.lib)
set(DEV_SYSTEM_LIBS msvcrt.lib vcruntime.lib ucrt.lib oldnames.lib kernel32.lib)
set(LIB_SEARCH_DIRS $ENV{LIB})
set(QT_LIB_PREFIX "")
set(QT_LIB_SUFFIX .lib)
if(NOT WIN32)
    # The C startup files and the C and C++ libraries, from where the compiler has them.
    set(SYSTEM_LIBS Scrt1.o crti.o crtbeginS.o libstdc++.so.6 libm.so.6 libgcc_s.so.1
        libc.so.6 libc_nonshared.a crtendS.o crtn.o)
    set(DEV_SYSTEM_LIBS libm.so.6 libc.so.6)
    set(LIB_SEARCH_DIRS)
    foreach(lib IN LISTS SYSTEM_LIBS)
        execute_process(COMMAND ${CMAKE_CXX_COMPILER} -print-file-name=${lib}
            OUTPUT_VARIABLE file OUTPUT_STRIP_TRAILING_WHITESPACE)
        get_filename_component(dir "${file}" DIRECTORY)
        list(APPEND LIB_SEARCH_DIRS "${dir}")
    endforeach()
    set(QT_LIB_PREFIX lib)
    set(QT_LIB_SUFFIX .so)
endif()
set(COPY_COMMANDS)
foreach(lib IN LISTS SYSTEM_LIBS)
    string(MAKE_C_IDENTIFIER "SYSLIB_${lib}" var)
    find_file(${var} ${lib} PATHS ${LIB_SEARCH_DIRS} NO_DEFAULT_PATH NO_CACHE)
    if(NOT ${var})
        message(FATAL_ERROR "${lib} not found; on Windows, run from a vcvars64 environment")
    endif()
    list(APPEND COPY_COMMANDS COMMAND ${CMAKE_COMMAND} -E copy_if_different "${${var}}" "${TARGET_DIR}/${lib}")
endforeach()
foreach(qt IN ITEMS Core Gui Network Qml Quick Sql)
    list(APPEND COPY_COMMANDS COMMAND ${CMAKE_COMMAND} -E copy_if_different
        "$<TARGET_LINKER_FILE:Qt6::${qt}>" "${TARGET_DIR}/${QT_LIB_PREFIX}Qt6${qt}${QT_LIB_SUFFIX}")
endforeach()

add_custom_command(TARGET host POST_BUILD ${COPY_COMMANDS} VERBATIM)

# ---- Hot reload (`roc-qt dev`) -------------------------------------------------
# platform/dev.roc links the app as a DLL from platform/targets-dev/x64win:
# shim.lib (no Qt; forwards Roc's runtime and hosted functions to the exe) plus
# CRT import libraries. roc_qt_dev.exe owns Qt and loads that DLL.

set(DEV_TARGET_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../platform/targets-dev/${ROC_TARGET}")

add_library(shim STATIC src/shim.cpp src/dev_api.h src/RocApp.h src/generated/roc_platform_abi.h)
target_include_directories(shim PRIVATE src)
# No C++ runtime use, no security cookie: links with just the C runtime.
if(MSVC)
    target_compile_options(shim PRIVATE /Zl /utf-8 /permissive- /GS-)
else()
    # Export only roc_qt_dev_attach: every loaded build uses its own copy of the rest.
    target_compile_options(shim PRIVATE -fvisibility=hidden)
endif()
set_target_properties(shim PROPERTIES
    AUTOMOC OFF
    OUTPUT_NAME shim
    ARCHIVE_OUTPUT_DIRECTORY "${DEV_TARGET_DIR}"
    ARCHIVE_OUTPUT_DIRECTORY_RELEASE "${DEV_TARGET_DIR}"
    ARCHIVE_OUTPUT_DIRECTORY_DEBUG "${DEV_TARGET_DIR}"
)
set(DEV_COPY_COMMANDS)
foreach(lib IN LISTS DEV_SYSTEM_LIBS)
    string(MAKE_C_IDENTIFIER "SYSLIB_${lib}" var)
    list(APPEND DEV_COPY_COMMANDS COMMAND ${CMAKE_COMMAND} -E copy_if_different "${${var}}" "${DEV_TARGET_DIR}/${lib}")
endforeach()
add_custom_command(TARGET shim POST_BUILD ${DEV_COPY_COMMANDS} VERBATIM)

add_executable(roc_qt_dev src/dev_main.cpp src/dev_api.h src/DocsProbe.cpp src/DocsProbe.h src/UiScript.cpp src/UiScript.h src/UiDialogs.cpp src/UiDialogs.h src/TestServer.cpp src/TestServer.h ${HOST_SOURCES})
target_include_directories(roc_qt_dev PRIVATE src)
target_compile_definitions(roc_qt_dev PRIVATE QT_NO_KEYWORDS)
if(MSVC)
    target_compile_options(roc_qt_dev PRIVATE /utf-8 /permissive- /Zc:__cplusplus)
endif()
target_link_libraries(roc_qt_dev PRIVATE Qt6::Core Qt6::CorePrivate Qt6::Gui Qt6::GuiPrivate Qt6::Network Qt6::Qml Qt6::Quick Qt6::Sql)
if(WIN32)
    target_link_libraries(roc_qt_dev PRIVATE dxgi iphlpapi pdh cfgmgr32 hid)
endif()
set_target_properties(roc_qt_dev PROPERTIES RUNTIME_OUTPUT_DIRECTORY "${DEV_TARGET_DIR}")

# ---- RocQt.Audio -----------------------------------------------------------------
# A QML module of its own for what Qt Multimedia only offers to C++ (audio/), so
# that only apps that import it need Qt6Multimedia.dll. roc-qt adds
# platform/targets/qml to the folders where QML looks for modules.

find_package(Qt6 QUIET OPTIONAL_COMPONENTS Multimedia)
if(TARGET Qt6::Multimedia)
    set(QML_MODULES_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../platform/targets/qml")
    qt_policy(SET QTP0001 NEW)
    add_library(rocqtaudio SHARED)
    qt_add_qml_module(rocqtaudio
        URI RocQt.Audio
        VERSION 1.0
        PLUGIN_TARGET rocqtaudio
        NO_PLUGIN_OPTIONAL
        OUTPUT_DIRECTORY "${QML_MODULES_DIR}/RocQt/Audio"
        DEPENDENCIES QtMultimedia
        SOURCES
            audio/Listener.cpp audio/Listener.h
            audio/Synth.cpp audio/Synth.h
            audio/ToneGenerator.cpp audio/ToneGenerator.h
    )
    # Only what QML needs goes into that folder, not the import library.
    set_target_properties(rocqtaudio PROPERTIES ARCHIVE_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}")
    target_include_directories(rocqtaudio PRIVATE audio)
    if(MSVC)
        target_compile_options(rocqtaudio PRIVATE /utf-8 /permissive- /Zc:__cplusplus)
    endif()
    target_link_libraries(rocqtaudio PRIVATE Qt6::Gui Qt6::Multimedia Qt6::Qml)
else()
    message(STATUS "Qt Multimedia isn't installed: no RocQt.Audio")
endif()
