cmake_minimum_required(VERSION 3.13)
project(runner LANGUAGES CXX)

set(BINARY_NAME "peercat")
set(APPLICATION_ID "dev.grzyb.peercat")

# Newer CMake versions warn about the older policy.
cmake_policy(SET CMP0063 NEW)

set(CMAKE_INSTALL_RPATH "$ORIGIN/lib")

if(FLUTTER_TARGET_PLATFORM_SYSROOT)
  set(CMAKE_SYSROOT ${FLUTTER_TARGET_PLATFORM_SYSROOT})
  set(CMAKE_FIND_ROOT_PATH ${CMAKE_SYSROOT})
  set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
  set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
  set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
  set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
endif()

if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
  set(CMAKE_BUILD_TYPE "Debug" CACHE
    STRING "Flutter build mode" FORCE)
  set_property(CACHE CMAKE_BUILD_TYPE PROPERTY STRINGS
    "Debug" "Profile" "Release")
endif()

# The plugins apply these settings too, so an option for one target belongs on
# that target.
function(APPLY_STANDARD_SETTINGS TARGET)
  target_compile_features(${TARGET} PUBLIC cxx_std_14)
  target_compile_options(${TARGET} PRIVATE -Wall -Werror)
  target_compile_options(${TARGET} PRIVATE "$<$<NOT:$<CONFIG:Debug>>:-O3>")
  target_compile_definitions(${TARGET} PRIVATE "$<$<NOT:$<CONFIG:Debug>>:NDEBUG>")
endfunction()

set(FLUTTER_MANAGED_DIR "${CMAKE_CURRENT_SOURCE_DIR}/flutter")
add_subdirectory(${FLUTTER_MANAGED_DIR})

find_package(PkgConfig REQUIRED)
pkg_check_modules(GTK REQUIRED IMPORTED_TARGET gtk+-3.0)
pkg_check_modules(GIO_UNIX REQUIRED IMPORTED_TARGET gio-unix-2.0)
pkg_check_modules(X11 REQUIRED IMPORTED_TARGET x11)

add_subdirectory("runner")

# The Flutter tool's part of the build.
add_dependencies(${BINARY_NAME} flutter_assemble)

# Only the bundle's copy runs, as it needs its resources beside it; the built
# one goes to a folder that says not to run it.
set_target_properties(${BINARY_NAME}
  PROPERTIES
  RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/intermediates_do_not_run"
)

include(flutter/generated_plugins.cmake)

# Installing makes a relocatable bundle in the build folder.
set(BUILD_BUNDLE_DIR "${PROJECT_BINARY_DIR}/bundle")
if(CMAKE_INSTALL_PREFIX_INITIALIZED_TO_DEFAULT)
  set(CMAKE_INSTALL_PREFIX "${BUILD_BUNDLE_DIR}" CACHE PATH "..." FORCE)
endif()

# Every build starts from an empty bundle.
install(CODE "
  file(REMOVE_RECURSE \"${BUILD_BUNDLE_DIR}/\")
  " COMPONENT Runtime)

set(INSTALL_BUNDLE_DATA_DIR "${CMAKE_INSTALL_PREFIX}/data")
set(INSTALL_BUNDLE_LIB_DIR "${CMAKE_INSTALL_PREFIX}/lib")

install(TARGETS ${BINARY_NAME} RUNTIME DESTINATION "${CMAKE_INSTALL_PREFIX}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_ICU_DATA_FILE}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime)

# Velopack's C library, pinned and checked against its hash, through which
# Dart updates an AppImage; it loads only while an update is looked for.
set(VELOPACK_VERSION "1.2.161")
set(VELOPACK_SHA256 "31de8f2cf05a47bd5328a9f98b0c41aec1582156f6075f1058b26941f7f17c20")
if(CMAKE_SYSTEM_PROCESSOR MATCHES "aarch64|arm64")
  set(VELOPACK_ARCH "arm64")
else()
  set(VELOPACK_ARCH "x64")
endif()
set(VELOPACK_DIR "${CMAKE_BINARY_DIR}/velopack_${VELOPACK_VERSION}")
set(VELOPACK_LIBRARY "${VELOPACK_DIR}/lib/velopack_libc_linux_${VELOPACK_ARCH}_gnu.so")
if(NOT EXISTS "${VELOPACK_LIBRARY}")
  set(VELOPACK_ZIP "${CMAKE_BINARY_DIR}/velopack_libc_${VELOPACK_VERSION}.zip")
  file(DOWNLOAD
    "https://github.com/velopack/velopack/releases/download/${VELOPACK_VERSION}/velopack_libc_${VELOPACK_VERSION}.zip"
    "${VELOPACK_ZIP}" EXPECTED_HASH SHA256=${VELOPACK_SHA256} TLS_VERIFY ON)
  file(ARCHIVE_EXTRACT INPUT "${VELOPACK_ZIP}" DESTINATION "${VELOPACK_DIR}"
    PATTERNS "lib/velopack_libc_linux_${VELOPACK_ARCH}_gnu.so")
  file(REMOVE "${VELOPACK_ZIP}")
endif()
install(FILES "${VELOPACK_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  RENAME "libvelopack_libc.so" COMPONENT Runtime)

foreach(bundled_library ${PLUGIN_BUNDLED_LIBRARIES})
  install(FILES "${bundled_library}"
    DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
endforeach(bundled_library)

set(NATIVE_ASSETS_DIR "${PROJECT_BUILD_DIR}native_assets/linux/")
install(DIRECTORY "${NATIVE_ASSETS_DIR}"
   DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
   COMPONENT Runtime)

set(FLUTTER_ASSET_DIR_NAME "flutter_assets")
install(CODE "
  file(REMOVE_RECURSE \"${INSTALL_BUNDLE_DATA_DIR}/${FLUTTER_ASSET_DIR_NAME}\")
  " COMPONENT Runtime)
install(DIRECTORY "${PROJECT_BUILD_DIR}/${FLUTTER_ASSET_DIR_NAME}"
  DESTINATION "${INSTALL_BUNDLE_DATA_DIR}" COMPONENT Runtime)

# The desktop entry, MIME types, metadata and icons, which Peercat registers
# for the user at start.
set(INSTALL_BUNDLE_SHARE_DIR "${CMAKE_INSTALL_PREFIX}/share")
install(FILES "packaging/${APPLICATION_ID}.desktop"
  DESTINATION "${INSTALL_BUNDLE_SHARE_DIR}/applications" COMPONENT Runtime)
install(FILES "packaging/${APPLICATION_ID}.xml"
  DESTINATION "${INSTALL_BUNDLE_SHARE_DIR}/mime/packages" COMPONENT Runtime)
install(FILES "packaging/${APPLICATION_ID}.metainfo.xml"
  DESTINATION "${INSTALL_BUNDLE_SHARE_DIR}/metainfo" COMPONENT Runtime)
install(FILES "../branding/logo.svg"
  DESTINATION "${INSTALL_BUNDLE_SHARE_DIR}/icons/hicolor/scalable/apps"
  RENAME "${APPLICATION_ID}.svg" COMPONENT Runtime)
install(FILES "../branding/logo-256.png"
  DESTINATION "${INSTALL_BUNDLE_SHARE_DIR}/icons/hicolor/256x256/apps"
  RENAME "${APPLICATION_ID}.png" COMPONENT Runtime)

if(NOT CMAKE_BUILD_TYPE MATCHES "Debug")
  install(FILES "${AOT_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
endif()
