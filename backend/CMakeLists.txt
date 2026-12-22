cmake_minimum_required(VERSION 3.31)
project(jappeos_desktop_settingsd)

set(CMAKE_CXX_STANDARD 20)

include(GNUInstallDirs)
find_package(PkgConfig REQUIRED)

include(FetchContent)
FetchContent_Declare(
        jappeos_daemon_core
        GIT_REPOSITORY https://github.com/JappeOS/jappeos_daemon_core.git
        GIT_TAG main-v1.10.1-1
)
FetchContent_MakeAvailable(jappeos_daemon_core)

set(JAPPEOS_DESKTOP_SETTINGSD_SOURCES
        src/main.cpp
        src/desktop_settings_service.cpp
        src/desktop_settings_service.h
        src/string_utils.h
)

function(jappeos_configure_target target_name)
    #target_include_directories(${target_name} PRIVATE
    #)

    target_compile_options(${target_name} PRIVATE
            -march=x86-64
            -mtune=generic
            -fno-lto
            -mno-avx
            -mno-avx2
            -mno-fma
            -mno-bmi
            -mno-bmi2
            -mno-sse4.1
            -mno-sse4.2
            $<$<CONFIG:Debug>:-O0 -g>
            $<$<CONFIG:Release>:-O2 -g -fno-omit-frame-pointer>
    )

    target_link_options(${target_name} PRIVATE
            $<$<CONFIG:Debug>:-rdynamic>
    )

    target_link_libraries(${target_name} PRIVATE
            jappeos_daemon_core::jappeos_daemon_core
    )

    set_target_properties(${target_name} PROPERTIES
            INSTALL_RPATH "$ORIGIN"
            BUILD_WITH_INSTALL_RPATH TRUE
    )
endfunction()

add_executable(jappeos_desktop_settingsd
        ${JAPPEOS_DESKTOP_SETTINGSD_SOURCES}
)
jappeos_configure_target(jappeos_desktop_settingsd)

install(TARGETS jappeos_desktop_settingsd
        RUNTIME DESTINATION "${CMAKE_INSTALL_LIBDIR}/jappeos_desktop_settingsd"
)

install(DIRECTORY ../data/dbus-1/interfaces/
        DESTINATION "${CMAKE_INSTALL_DATADIR}/dbus-1/interfaces"
        FILES_MATCHING PATTERN "*.xml"
)

install(DIRECTORY ../data/dbus-1/services/
        DESTINATION "${CMAKE_INSTALL_DATADIR}/dbus-1/services"
        FILES_MATCHING PATTERN "*.service"
)

install(DIRECTORY ../data/systemd/user/
        DESTINATION "${CMAKE_INSTALL_LIBDIR}/systemd/user"
        FILES_MATCHING PATTERN "*.service"
)