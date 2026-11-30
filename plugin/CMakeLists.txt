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

# Optional host adapter. Kdenlive itself supplies the remaining targets and
# libraries; standalone builds intentionally keep using the stock fallback.
if(KDENLIVE_SOURCE_DIR)
    add_library(kdenlive_live_control_host OBJECT
        kdenlive_host_backend.cpp
        kdenlive_host_backend.h
        kdenlive_host_bridge.cpp
        kdenlive_host_bridge.h
    )
    target_include_directories(kdenlive_live_control_host PRIVATE
        ${CMAKE_CURRENT_SOURCE_DIR}
        ${KDENLIVE_SOURCE_DIR}/src
        ${KDENLIVE_SOURCE_DIR}/src/timeline2/model
        ${KDENLIVE_EXTRA_INCLUDE_DIRS}
    )
    target_compile_definitions(kdenlive_live_control_host PRIVATE ${KDENLIVE_EXTRA_DEFINITIONS})
    target_link_libraries(kdenlive_live_control_host PRIVATE Qt6::Core Qt6::Network)
endif()
