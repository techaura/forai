cmake_minimum_required(VERSION 3.18)
project(wallet_portable LANGUAGES CXX RC)

# build_signed_portable.ps1 generates both files from the same allowlist.
add_executable(WalletWally WIN32
  launcher.cpp
  ../runner/Runner.rc
  "${CMAKE_BINARY_DIR}/payload.rc"
  "${CMAKE_BINARY_DIR}/payload.h"
)
target_include_directories(WalletWally PRIVATE ../runner "${CMAKE_BINARY_DIR}")
target_compile_features(WalletWally PRIVATE cxx_std_17)
target_compile_definitions(WalletWally PRIVATE UNICODE _UNICODE NOMINMAX WIN32_LEAN_AND_MEAN)
set_property(TARGET WalletWally PROPERTY MSVC_RUNTIME_LIBRARY MultiThreaded)
target_compile_options(WalletWally PRIVATE "$<$<COMPILE_LANGUAGE:CXX>:/W4;/WX;/guard:cf;/utf-8>")
# Even imports resolved before wWinMain must come from System32.
target_link_options(WalletWally PRIVATE /DEPENDENTLOADFLAG:0x800 /guard:cf)
target_link_libraries(WalletWally PRIVATE wintrust bcrypt crypt32 advapi32 shell32 ole32)
