cmake_minimum_required(VERSION 3.14)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME} WIN32
  "etat_reseau.cpp"
  "flutter_window.cpp"
  "main.cpp"
  "utils.cpp"
  "win32_window.cpp"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
  "Runner.rc"
  "runner.exe.manifest"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})

# Add preprocessor definitions for the build version.
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION=\"${FLUTTER_VERSION}\"")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}")

# Disable Windows macros that collide with C++ standard library functions.
target_compile_definitions(${BINARY_NAME} PRIVATE "NOMINMAX")

# Add dependency libraries and include directories. Add any application-specific
# dependencies here.
target_link_libraries(${BINARY_NAME} PRIVATE flutter flutter_wrapper_app)
target_link_libraries(${BINARY_NAME} PRIVATE "dwmapi.lib")
# etat_reseau.cpp : en-tetes C++/WinRT du Windows SDK
# (Windows.Networking.Connectivity) ; windowsapp.lib fournit les fonctions
# d'activation WinRT (RoGetActivationFactory...).
target_link_libraries(${BINARY_NAME} PRIVATE "windowsapp.lib")
# Meme raison que pour flutter_inappwebview_windows_plugin (windows/CMakeLists.txt) :
# en C++17, winrt/base.h inclut <experimental/coroutine>, refuse (STL1011) par
# MSVC 14.51+ sans cette macro ; sans effet avec MSVC 14.44.
target_compile_definitions(${BINARY_NAME} PRIVATE
  _SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS)
# Les en-tetes C++/WinRT ne sont pas garantis sans avertissement en /W4 selon la
# version du SDK (flutter_inappwebview_windows retire /WX pour la meme raison) :
# avertissements gardes, mais non bloquants pour ce seul fichier.
set_source_files_properties("etat_reseau.cpp" PROPERTIES COMPILE_OPTIONS "/WX-")
target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")

# Run the Flutter tool portions of the build. This must not be removed.
add_dependencies(${BINARY_NAME} flutter_assemble)
