# pf_engine on Android: the same C++ effects and show player as the ESP32,
# so the phone's effect gallery shows the real effects on the scanned sign.
cmake_minimum_required(VERSION 3.18)
project(pf_engine CXX)

set(PF_FIRMWARE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../../../../../firmware")
add_library(pf_engine SHARED "${PF_FIRMWARE_DIR}/preview/pf_engine.cpp")
target_include_directories(pf_engine PRIVATE "${PF_FIRMWARE_DIR}/usermod_pixelfox")
target_compile_features(pf_engine PRIVATE cxx_std_17)
target_compile_options(pf_engine PRIVATE -O2)
