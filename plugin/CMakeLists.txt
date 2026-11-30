cmake_minimum_required(VERSION 3.21)
project(kdenlive_live_control LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
find_package(Qt6 REQUIRED COMPONENTS Core Network)

add_library(kdenlive_live_control STATIC
    live_control_server.cpp
    live_control_server.h
)
target_link_libraries(kdenlive_live_control PRIVATE Qt6::Core Qt6::Network)
target_include_directories(kdenlive_live_control PUBLIC ${CMAKE_CURRENT_SOURCE_DIR})
