cmake_minimum_required(VERSION 3.5.0)
project(v2rayng)

set(NATIVERENDER_ROOT_PATH ${CMAKE_CURRENT_SOURCE_DIR})

if(DEFINED PACKAGE_FIND_FILE)
    include(${PACKAGE_FIND_FILE})
endif()

# OHOS_ARCH is provided by the OpenHarmony CMake toolchain (arm64-v8a for
# devices, x86_64 for the Windows emulator); each ABI has its own prebuilt Go
# libraries under prebuilt/<ABI>.
set(V2RAYNG_PREBUILT_DIR ${CMAKE_CURRENT_SOURCE_DIR}/prebuilt/${OHOS_ARCH})

add_library(entry SHARED napi_bridge.cpp)
target_include_directories(entry PRIVATE "${V2RAYNG_PREBUILT_DIR}")
target_link_libraries(entry PUBLIC
    libace_napi.z.so
    libhilog_ndk.z.so
    libdl.so)

# Bundle the prebuilt Go shared libraries (libxray.so, libtun2socks.so) next to
# the NAPI module so the dynamic linker can load them at runtime.
add_custom_target(copy_prebuilt_libs ALL)
add_dependencies(copy_prebuilt_libs entry)
foreach(PREBUILT_LIB libxray.so libtun2socks.so)
    if(EXISTS "${V2RAYNG_PREBUILT_DIR}/${PREBUILT_LIB}")
        add_custom_command(TARGET copy_prebuilt_libs POST_BUILD
            COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "${V2RAYNG_PREBUILT_DIR}/${PREBUILT_LIB}"
            "$<TARGET_FILE_DIR:entry>/${PREBUILT_LIB}")
    endif()
endforeach()
