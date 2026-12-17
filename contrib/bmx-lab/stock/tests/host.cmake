# Include only in a test build via CMAKE_PROJECT_DingoSDK_INCLUDE.
function(register_bmx_host)
    add_executable(bmx_host_test "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/host.cpp")
    target_include_directories(bmx_host_test PRIVATE "${PROJECT_SOURCE_DIR}")
    target_link_libraries(bmx_host_test PRIVATE dingosdk_plugins dingosdk_miniz)
endfunction()
cmake_language(DEFER CALL register_bmx_host)
