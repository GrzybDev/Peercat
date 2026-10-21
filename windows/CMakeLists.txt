cmake_minimum_required(VERSION 3.14)
project(peercat LANGUAGES CXX)

set(BINARY_NAME "peercat")

# Newer CMake versions warn about the older policies.
cmake_policy(VERSION 3.14...3.25)

get_property(IS_MULTICONFIG GLOBAL PROPERTY GENERATOR_IS_MULTI_CONFIG)
if(IS_MULTICONFIG)
  set(CMAKE_CONFIGURATION_TYPES "Debug;Profile;Release"
    CACHE STRING "" FORCE)
else()
  if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
    set(CMAKE_BUILD_TYPE "Debug" CACHE
      STRING "Flutter build mode" FORCE)
    set_property(CACHE CMAKE_BUILD_TYPE PROPERTY STRINGS
      "Debug" "Profile" "Release")
  endif()
endif()
set(CMAKE_EXE_LINKER_FLAGS_PROFILE "${CMAKE_EXE_LINKER_FLAGS_RELEASE}")
set(CMAKE_SHARED_LINKER_FLAGS_PROFILE "${CMAKE_SHARED_LINKER_FLAGS_RELEASE}")
set(CMAKE_C_FLAGS_PROFILE "${CMAKE_C_FLAGS_RELEASE}")
set(CMAKE_CXX_FLAGS_PROFILE "${CMAKE_CXX_FLAGS_RELEASE}")

add_definitions(-DUNICODE -D_UNICODE)

# The plugins apply these settings too, so an option for one target belongs on
# that target.
function(APPLY_STANDARD_SETTINGS TARGET)
  target_compile_features(${TARGET} PUBLIC cxx_std_17)
  target_compile_options(${TARGET} PRIVATE /W4 /WX /wd"4100")
  target_compile_options(${TARGET} PRIVATE /EHsc)
  target_compile_definitions(${TARGET} PRIVATE "_HAS_EXCEPTIONS=0")
  target_compile_definitions(${TARGET} PRIVATE "$<$<CONFIG:Debug>:_DEBUG>")
endfunction()

set(FLUTTER_MANAGED_DIR "${CMAKE_CURRENT_SOURCE_DIR}/flutter")
add_subdirectory(${FLUTTER_MANAGED_DIR})

# Velopack's C library, pinned and checked against its hash: the runner
# answers Velopack's install, update and uninstall hooks with it, and Dart
# checks for updates through it.
set(VELOPACK_VERSION "1.2.161")
set(VELOPACK_SHA256 "31de8f2cf05a47bd5328a9f98b0c41aec1582156f6075f1058b26941f7f17c20")
set(VELOPACK_ZIP "${CMAKE_BINARY_DIR}/velopack_libc_${VELOPACK_VERSION}.zip")
set(VELOPACK_DIR "${CMAKE_BINARY_DIR}/velopack_${VELOPACK_VERSION}")
set(VELOPACK_LIBRARY "${VELOPACK_DIR}/lib/velopack_libc_win_x64_msvc.dll")
if(NOT EXISTS "${VELOPACK_LIBRARY}")
  file(DOWNLOAD
    "https://github.com/velopack/velopack/releases/download/${VELOPACK_VERSION}/velopack_libc_${VELOPACK_VERSION}.zip"
    "${VELOPACK_ZIP}" EXPECTED_HASH SHA256=${VELOPACK_SHA256} TLS_VERIFY ON)
  file(ARCHIVE_EXTRACT INPUT "${VELOPACK_ZIP}" DESTINATION "${VELOPACK_DIR}"
    PATTERNS "include/Velopack.h" "lib/velopack_libc_win_x64_msvc.dll*")
  file(REMOVE "${VELOPACK_ZIP}")
endif()

add_subdirectory("runner")

include(flutter/generated_plugins.cmake)

# A later launch hands its arguments to the running instance and exits: the
# engine and the plugins, with the graphics libraries they pull in, load only
# when this process becomes the instance. The loop below covers every plugin,
# so the runner calls neither the engine nor a plugin before SingleInstance
# decides; a plugin that exports data cannot be delay-loaded and fails the link.
target_link_options(${BINARY_NAME} PRIVATE "/DELAYLOAD:flutter_windows.dll")
# Velopack loads only to answer its hooks; its import library names it
# velopack_libc.dll, the name it ships under.
target_link_options(${BINARY_NAME} PRIVATE "/DELAYLOAD:velopack_libc.dll")
foreach(plugin ${FLUTTER_PLUGIN_LIST})
  target_link_options(${BINARY_NAME} PRIVATE
    "/DELAYLOAD:$<TARGET_FILE_NAME:${plugin}_plugin>")
endforeach(plugin)
target_link_libraries(${BINARY_NAME} PRIVATE "delayimp.lib")


# The support files go next to the executable, so that it runs in place, also
# from Visual Studio.
set(BUILD_BUNDLE_DIR "$<TARGET_FILE_DIR:${BINARY_NAME}>")
# The install step is what puts them there.
set(CMAKE_VS_INCLUDE_INSTALL_TO_DEFAULT_BUILD 1)
if(CMAKE_INSTALL_PREFIX_INITIALIZED_TO_DEFAULT)
  set(CMAKE_INSTALL_PREFIX "${BUILD_BUNDLE_DIR}" CACHE PATH "..." FORCE)
endif()

set(INSTALL_BUNDLE_DATA_DIR "${CMAKE_INSTALL_PREFIX}/data")
set(INSTALL_BUNDLE_LIB_DIR "${CMAKE_INSTALL_PREFIX}")

install(TARGETS ${BINARY_NAME} RUNTIME DESTINATION "${CMAKE_INSTALL_PREFIX}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_ICU_DATA_FILE}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime)

install(FILES "${VELOPACK_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  RENAME "velopack_libc.dll" COMPONENT Runtime)

# The C++ runtime goes along, as a fresh Windows may not have it and its
# installer needs administrator rights that a per-user install does not.
set(CMAKE_INSTALL_SYSTEM_RUNTIME_LIBS_SKIP TRUE)
set(CMAKE_INSTALL_UCRT_LIBRARIES FALSE)
include(InstallRequiredSystemLibraries)
foreach(library ${CMAKE_INSTALL_SYSTEM_RUNTIME_LIBS})
  get_filename_component(name "${library}" NAME)
  if(name MATCHES "^(msvcp140|vcruntime140|vcruntime140_1)\\.dll$")
    install(FILES "${library}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
      COMPONENT Runtime)
  endif()
endforeach()

if(PLUGIN_BUNDLED_LIBRARIES)
  install(FILES "${PLUGIN_BUNDLED_LIBRARIES}"
    DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
endif()

set(NATIVE_ASSETS_DIR "${PROJECT_BUILD_DIR}native_assets/windows/")
install(DIRECTORY "${NATIVE_ASSETS_DIR}"
   DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
   COMPONENT Runtime)

# The assets are copied afresh, so that none of an earlier build stays.
set(FLUTTER_ASSET_DIR_NAME "flutter_assets")
install(CODE "
  file(REMOVE_RECURSE \"${INSTALL_BUNDLE_DATA_DIR}/${FLUTTER_ASSET_DIR_NAME}\")
  " COMPONENT Runtime)
install(DIRECTORY "${PROJECT_BUILD_DIR}/${FLUTTER_ASSET_DIR_NAME}"
  DESTINATION "${INSTALL_BUNDLE_DATA_DIR}" COMPONENT Runtime)

install(FILES "${AOT_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  CONFIGURATIONS Profile;Release
  COMPONENT Runtime)
