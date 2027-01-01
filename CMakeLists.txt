cmake_minimum_required(VERSION 3.20)
project(MetroidNESRecomp C CXX)

set(CMAKE_C_STANDARD 11)
set(CMAKE_CXX_STANDARD 17)

set(NESRECOMP_ROOT ${CMAKE_SOURCE_DIR}/nesrecomp CACHE PATH "NESRecomp engine checkout")
set(NESRECOMP_GAME_VERSION "0.3.1" CACHE STRING "Game release version")

# nesrecomp/ and recomp-ui/ are git submodules (see .gitmodules); the pinned
# commits are the gitlinks recorded in this repo. Clone with --recursive, or run
# `git submodule update --init --recursive` after cloning.

# The engine generates the game's C into the build directory at configure time.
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

# The HD pack mod (mods/preloaded, metroid.hd) turns the player's USA ROM into a
# larger cartridge in memory. Given the pack, this build also carries the program
# compiled from that cartridge; without it an HD game runs on the interpreter.
set(METROID_HD_PACK "" CACHE PATH "Metroid HD 2.1.3 or 2.1.2 download (ZIP or folder), only read to compile its cartridge")
if(METROID_HD_PACK)
    if(NOT METROID_VARIANT STREQUAL "usa")
        message(FATAL_ERROR "METROID_HD_PACK needs METROID_VARIANT usa: the pack is made for that ROM")
    endif()
    set(met_hd_rom "${CMAKE_CURRENT_BINARY_DIR}/metroid-hd-usa.nes")
    execute_process(COMMAND "${Python3_EXECUTABLE}" -I "${CMAKE_CURRENT_SOURCE_DIR}/tools/hd_profile.py"
        --rom "${NESRECOMP_ROM}" --pack "${METROID_HD_PACK}" --sdk "${NESRECOMP_ROOT}" --out "${met_hd_rom}"
        RESULT_VARIABLE met_hd_result)
    if(NOT met_hd_result EQUAL 0)
        message(FATAL_ERROR "METROID_HD_PACK is not the supported pack")
    endif()
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/tools/hd_profile.py")
    nesrecomp_add_cycle_image(NAME hd OVERLAY ROM "${met_hd_rom}" REGION NTSC
        GAME_CONFIG "${CMAKE_CURRENT_SOURCE_DIR}/game-cycle-hd-usa.toml"
        SEED_FILE "${CMAKE_CURRENT_SOURCE_DIR}/cyc_seeds_hd_usa.txt")
endif()

nesrecomp_add_cycle_game(MetroidNESRecomp
    ROM "${NESRECOMP_ROM}" GAME_CONFIG "${CMAKE_CURRENT_SOURCE_DIR}/game-cycle-${METROID_VARIANT}.toml"
    RECOMPILER "${NESRECOMP_HOST_COMPILER}" SEED_FILE "${CMAKE_CURRENT_SOURCE_DIR}/cyc_seeds_${METROID_VARIANT}.txt"
    HD_PACKS GAME_ID "metroid-nes" PLAYERS 1 REGION ${met_region}
    WIDESCREEN WIDESCREEN_OPTIONS "${CMAKE_CURRENT_SOURCE_DIR}/mods/widescreen_options.toml"
    PASSWORD_SAVE "metroid.srm" PASSWORD_SAVE_LABEL "Password"
    BOXART "${CMAKE_CURRENT_SOURCE_DIR}/boxart.tga"
    HOST_EXTRAS cyc_extras.c cycle_bridge.c password_writer.c metroid_ws.c metroid_ws_render.c metroid_ws_actors.c
        mods/widescreen_plugin.c game_voxel.c mods/voxel_plugin.c)
nesrecomp_add_cycle_components(MetroidNESRecomp voxel)
target_include_directories(MetroidNESRecomp PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}")
target_compile_definitions(MetroidNESRecomp PRIVATE METROID_CYCLE
    # The pack layers whole rooms under the sprites; plan each layer by rows.
    NESRECOMP_HDPACK_LAYER_PLANS=1)
if(METROID_VARIANT STREQUAL "europe")
    target_compile_definitions(MetroidNESRecomp PRIVATE METROID_CYCLE_PAL)
endif()
add_custom_command(TARGET MetroidNESRecomp POST_BUILD
    COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/tools/stage_cycle_mods.py"
        "${CMAKE_CURRENT_SOURCE_DIR}/mods/preloaded" "$<TARGET_FILE_DIR:MetroidNESRecomp>/mods" "${METROID_VARIANT}")
