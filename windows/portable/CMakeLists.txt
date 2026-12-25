cmake_minimum_required(VERSION 3.18)
project(wallet_portable LANGUAGES CXX RC)

# Both signed launchers embed the same verified payload. The choice of
# storage is compiled in, never inferred from a user-writable marker file.
function(wallet_launcher target)
  add_executable(${target} WIN32 launcher.cpp ../runner/Runner.rc
    "${CMAKE_BINARY_DIR}/payload.rc" "${CMAKE_BINARY_DIR}/payload.h")
  target_include_directories(${target} PRIVATE ../runner "${CMAKE_BINARY_DIR}")
  target_compile_features(${target} PRIVATE cxx_std_17)
  target_compile_definitions(${target} PRIVATE UNICODE _UNICODE NOMINMAX WIN32_LEAN_AND_MEAN
    FLUTTER_VERSION="${WALLET_VERSION}"
    FLUTTER_VERSION_MAJOR=${WALLET_MAJOR} FLUTTER_VERSION_MINOR=${WALLET_MINOR}
    FLUTTER_VERSION_PATCH=${WALLET_PATCH} FLUTTER_VERSION_BUILD=${WALLET_BUILD})
  set_property(TARGET ${target} PROPERTY MSVC_RUNTIME_LIBRARY MultiThreaded)
  target_compile_options(${target} PRIVATE "$<$<COMPILE_LANGUAGE:CXX>:/W4;/WX;/guard:cf;/utf-8>")
  # Even imports resolved before wWinMain must come from System32.
  target_link_options(${target} PRIVATE /DEPENDENTLOADFLAG:0x800 /guard:cf)
  target_link_libraries(${target} PRIVATE wintrust bcrypt crypt32 advapi32 shell32 ole32)
endfunction()

wallet_launcher(WalletWally)
if(WALLET_INSTALLER)
  wallet_launcher(WalletWallyInstalled)
  target_compile_definitions(WalletWallyInstalled PRIVATE WALLET_INSTALLED)
endif()
