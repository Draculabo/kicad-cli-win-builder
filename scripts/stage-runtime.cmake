cmake_minimum_required(VERSION 3.27)

set(cli "${BUILD_ROOT}/kicad/kicad-cli.exe")
set(pcbmodule "${BUILD_ROOT}/pcbnew/_pcbnew.dll")
set(CMAKE_GET_RUNTIME_DEPENDENCIES_PLATFORM "windows+pe")
set(CMAKE_GET_RUNTIME_DEPENDENCIES_TOOL "dumpbin")
set(CMAKE_GET_RUNTIME_DEPENDENCIES_COMMAND "${DUMPBIN}")

# Retain redistributable CRT imports even if CMake finds them in System32 first.
file(GLOB redist_dlls "${REDIST_DIR}/*.dll")
set(system_crt)
foreach(redist IN LISTS redist_dlls)
    get_filename_component(name "${redist}" NAME)
    list(APPEND system_crt "$ENV{SystemRoot}/System32/${name}")
endforeach()

set(project_dll_dirs
    kicad pcbnew common common/gal 3d-viewer/3d_cache/sg
    api auth copilot/assistant hq/runtime hq/sdk/cpp
)
list(TRANSFORM project_dll_dirs PREPEND "${BUILD_ROOT}/")

file(GET_RUNTIME_DEPENDENCIES
    EXECUTABLES "${cli}"
    MODULES "${pcbmodule}"
    DIRECTORIES ${project_dll_dirs} "${VCPKG_BIN}" "${REDIST_DIR}"
    RESOLVED_DEPENDENCIES_VAR dependencies
    UNRESOLVED_DEPENDENCIES_VAR missing
    CONFLICTING_DEPENDENCIES_PREFIX conflicts
    PRE_EXCLUDE_REGEXES "^(api|ext)-ms-"
    POST_INCLUDE_FILES ${system_crt}
    # CMake can prepend an OS directory written with Windows separators.
    POST_EXCLUDE_REGEXES
        [=[[/\\][Ss][Yy][Ss][Tt][Ee][Mm]32[/\\]]=]
        [=[[/\\][Ss][Yy][Ss][Ww][Oo][Ww]64[/\\]]=]
        [=[[/\\][Ww][Ii][Nn][Dd][Oo][Ww][Ss][/\\][^/\\]+[.][Dd][Ll][Ll]$]=]
)

if(missing)
    message(FATAL_ERROR "Missing runtime DLLs: ${missing}")
endif()

# Separate targets may each have an app-local copy of the same vcpkg DLL.
foreach(name IN LISTS conflicts_FILENAMES)
    set(candidates "${conflicts_${name}}")
    list(GET candidates 0 first)
    file(SHA256 "${first}" expected)
    foreach(candidate IN LISTS candidates)
        file(SHA256 "${candidate}" actual)
        if(NOT actual STREQUAL expected)
            message(FATAL_ERROR "Different DLLs share the name ${name}: ${candidates}")
        endif()
    endforeach()
    list(APPEND dependencies "${first}")
endforeach()

set(bin "${STAGE_DIR}/bin")
file(MAKE_DIRECTORY "${bin}")
file(COPY "${cli}" "${pcbmodule}" DESTINATION "${bin}")

foreach(dependency IN LISTS dependencies)
    get_filename_component(name "${dependency}" NAME)
    if(EXISTS "${REDIST_DIR}/${name}")
        set(dependency "${REDIST_DIR}/${name}")
    endif()
    string(TOLOWER "${name}" lower_name)
    if(lower_name MATCHES "^python[0-9].*[.]dll$")
        message(FATAL_ERROR "Unexpected runtime Python dependency: ${name}")
    endif()
    file(COPY "${dependency}" DESTINATION "${bin}")
endforeach()
