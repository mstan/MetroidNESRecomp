cmake_minimum_required(VERSION 3.20)
project(MetroidNESRecomp C CXX)

set(CMAKE_C_STANDARD 11)
set(CMAKE_CXX_STANDARD 17)

set(NESRECOMP_ROOT ${CMAKE_SOURCE_DIR}/nesrecomp CACHE PATH "NESRecomp engine checkout")
option(NESRECOMP_STARTUP_DIAGNOSTICS "Record startup logs and Windows crash dumps" ON)
set(NESRECOMP_GAME_VERSION "0.2.6" CACHE STRING "Game release version")

# nesrecomp/ and recomp-ui/ are git submodules (see .gitmodules); the pinned
# commit is the gitlink recorded in this repo. After cloning run setup.sh/.bat
# (git submodule update --init) to fetch them at the recorded commits.

set(NESRECOMP_ENABLE_MODS ON CACHE BOOL
    "Enable package mods for Metroid" FORCE)
# The cycle backend generates its C into the build directory at configure
# time. The legacy backend built from committed generated C, which is no
# longer kept in this repository.
set(NESRECOMP_BACKEND "cycle" CACHE STRING "CPU backend: cycle")
set_property(CACHE NESRECOMP_BACKEND PROPERTY STRINGS cycle)
if(NESRECOMP_BACKEND STREQUAL "cycle")
    set(METROID_VARIANT "usa" CACHE STRING "usa (NTSC) or europe (PAL)")
    set_property(CACHE METROID_VARIANT PROPERTY STRINGS usa europe)
    if(METROID_VARIANT STREQUAL "usa")
        set(met_region NTSC)
    elseif(METROID_VARIANT STREQUAL "europe")
        set(met_region PAL)
    else()
        message(FATAL_ERROR "METROID_VARIANT must be usa or europe")
    endif()
    set(NESRECOMP_ROM "" CACHE FILEPATH "Original ROM, not distributed")
    if(NOT NESRECOMP_ROM AND METROID_VARIANT STREQUAL "usa" AND
       EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/metroid.nes")
        set(NESRECOMP_ROM "${CMAKE_CURRENT_SOURCE_DIR}/metroid.nes" CACHE FILEPATH "Original USA Metroid ROM" FORCE)
    endif()
    find_package(Python3 3.11 REQUIRED COMPONENTS Interpreter)
    execute_process(COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/tools/rom_profile.py"
        "${NESRECOMP_ROM}" "${METROID_VARIANT}" RESULT_VARIABLE profile_result)
    if(NOT profile_result EQUAL 0)
        message(FATAL_ERROR "Metroid ROM must match METROID_VARIANT (USA/NTSC by default; explicit Europe/PAL supported)")
    endif()
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS
        "${CMAKE_CURRENT_SOURCE_DIR}/tools/rom_profile.py" "${NESRECOMP_ROM}")
    set(NESRECOMP_HOST_COMPILER "" CACHE FILEPATH "Optional prebuilt compiler")
    include("${NESRECOMP_ROOT}/runner/cyc/project.cmake")
    nesrecomp_add_cycle_game(MetroidNESRecomp
        ROM "${NESRECOMP_ROM}" GAME_CONFIG "${CMAKE_CURRENT_SOURCE_DIR}/game-cycle-${METROID_VARIANT}.toml"
        RECOMPILER "${NESRECOMP_HOST_COMPILER}" SEED_FILE "${CMAKE_CURRENT_SOURCE_DIR}/cyc_seeds_${METROID_VARIANT}.txt"
        GAME_ID "metroid-nes" PLAYERS 1 REGION ${met_region}
        WIDESCREEN WIDESCREEN_OPTIONS "${CMAKE_CURRENT_SOURCE_DIR}/mods/widescreen_options.toml"
        PASSWORD_SAVE "metroid.srm" PASSWORD_SAVE_LABEL "Password"
        BOXART "${CMAKE_CURRENT_SOURCE_DIR}/boxart.tga"
        HOST_EXTRAS cyc_extras.c cycle_bridge.c password_writer.c metroid_ws.c metroid_ws_render.c metroid_ws_actors.c
            mods/widescreen_plugin.c game_voxel.c mods/voxel_plugin.c
            "${NESRECOMP_ROOT}/runner/cyc/cyc_presentation.c"
            "${NESRECOMP_ROOT}/runner/src/voxel_renderer.c"
            "${NESRECOMP_ROOT}/runner/src/voxel_screen_profile.c"
            "${NESRECOMP_ROOT}/runner/src/keybinds.c")
    target_include_directories(MetroidNESRecomp PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}")
    target_compile_definitions(MetroidNESRecomp PRIVATE METROID_CYCLE NESRECOMP_CYCLE_PRESENTATION)
    if(METROID_VARIANT STREQUAL "europe")
        target_compile_definitions(MetroidNESRecomp PRIVATE METROID_CYCLE_PAL)
    endif()
    add_custom_command(TARGET MetroidNESRecomp POST_BUILD
        COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/tools/stage_cycle_mods.py"
            "${CMAKE_CURRENT_SOURCE_DIR}/mods/preloaded" "$<TARGET_FILE_DIR:MetroidNESRecomp>/mods" "${METROID_VARIANT}")
else()
    message(FATAL_ERROR "NESRECOMP_BACKEND must be cycle; the legacy backend was removed with its committed generated code")
endif()
