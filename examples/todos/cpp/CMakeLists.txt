cmake_minimum_required(VERSION 3.16)
project(TodoApp LANGUAGES CXX)

find_package(Qt6 6.5 REQUIRED COMPONENTS Quick)
qt_standard_project_setup(REQUIRES 6.5)

qt_add_executable(todoapp
    main.cpp
)

qt_add_qml_module(todoapp
    URI TodoApp
    VERSION 1.0
    QML_FILES
        Main.qml
        TodoItem.qml
        TodoDetails.qml
    SOURCES
        todo.h
        todomodel.h todomodel.cpp
        mainviewmodel.h mainviewmodel.cpp
)

target_link_libraries(todoapp PRIVATE Qt6::Quick)
