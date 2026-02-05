cmake_minimum_required(VERSION 3.16)

project(rVisualautomation VERSION 0.1 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_RUNTIME_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/bin)

find_package(Qt6 6.4 REQUIRED COMPONENTS Quick Widgets Sql QuickControls2)

# --- spdlog (Header-Only via FetchContent) ---
include(FetchContent)
FetchContent_Declare(
  spdlog
  GIT_REPOSITORY https://github.com/gabime/spdlog.git
  GIT_TAG        v1.12.0
)
FetchContent_MakeAvailable(spdlog)

# --- FFmpeg Configuration ---
set(FFMPEG_ROOT "C:/ffmpeg" CACHE PATH "Path to FFmpeg installation")
set(FFMPEG_INCLUDE_DIR "${FFMPEG_ROOT}/include")
set(FFMPEG_LIB_DIR "${FFMPEG_ROOT}/lib")

include_directories(${FFMPEG_INCLUDE_DIR})
link_directories(${FFMPEG_LIB_DIR})

# Find FFmpeg Libraries
find_library(AVCODEC_LIB avcodec PATHS ${FFMPEG_LIB_DIR} NO_DEFAULT_PATH)
find_library(AVFORMAT_LIB avformat PATHS ${FFMPEG_LIB_DIR} NO_DEFAULT_PATH)
find_library(AVUTIL_LIB avutil PATHS ${FFMPEG_LIB_DIR} NO_DEFAULT_PATH)
find_library(SWRESAMPLE_LIB swresample PATHS ${FFMPEG_LIB_DIR} NO_DEFAULT_PATH)
find_library(SWSCALE_LIB swscale PATHS ${FFMPEG_LIB_DIR} NO_DEFAULT_PATH)
find_library(AVFILTER_LIB avfilter PATHS ${FFMPEG_LIB_DIR} NO_DEFAULT_PATH)

if (NOT AVCODEC_LIB)
    message(WARNING "FFmpeg libraries not found in ${FFMPEG_ROOT}. Please set FFMPEG_ROOT correctly.")
endif()

set(CMAKE_AUTOUIC ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)

# Source Files
set(ENGINE_SOURCES
    src/main.cpp
    
    # Core
    src/engine/core/EngineController.cpp
    src/engine/core/EngineController.h
    src/engine/core/Logger.cpp
    src/engine/core/Logger.h
    src/engine/core/LogModel.cpp
    src/engine/core/LogModel.h
    src/engine/core/Timeline.cpp
    src/engine/core/Timeline.h
    src/engine/core/MediaItem.h
    
    # Controllers (SOP PART 16)
    src/engine/playlist/PlaylistController.cpp
    src/engine/playlist/PlaylistController.h
    src/engine/transport/TransportController.cpp
    src/engine/transport/TransportController.h

    # Audio
    src/engine/audio/AudioEngine.cpp
    src/engine/audio/AudioEngine.h
    src/engine/audio/AudioClock.h
    src/engine/audio/AudioMixer.cpp
    src/engine/audio/AudioMixer.h
    src/engine/audio/AudioBus.h
    src/engine/audio/AudioDevice.h
    src/engine/audio/AudioDeviceWASAPI.cpp
    src/engine/audio/AudioDeviceWASAPI.h
    src/engine/audio/AudioScanner.cpp
    src/engine/audio/AudioScanner.h
    src/engine/audio/FFmpegAudioDecoder.cpp
    src/engine/audio/FFmpegAudioDecoder.h
    
    # Video
    src/engine/video/VideoEngine.cpp
    src/engine/video/VideoEngine.h
    src/engine/video/FFmpegVideoDecoder.cpp
    src/engine/video/FFmpegVideoDecoder.h
    src/engine/video/VideoProbeWorker.cpp
    src/engine/video/VideoProbeWorker.h
    src/engine/video/VideoFrame.h
    src/engine/video/VideoOutputItem.cpp
    src/engine/video/VideoOutputItem.h
    src/engine/video/VideoRendererGL.cpp
    src/engine/video/VideoRendererGL.h
    src/engine/video/GLUploader.cpp
    src/engine/video/GLUploader.h
    
    # Util
    src/engine/util/LockFreeQueue.h
    src/engine/util/TimeUtils.h
)

set(LEGACY_SERVICES
    src/services/databaseservice.cpp
    src/services/databaseservice.h
    src/models/playlistmodel.cpp
    src/models/playlistmodel.h
    src/medialibrarymodel.cpp
    src/medialibrarymodel.h
)

set(CHAT_MODULE
    src/chat/ChatController.cpp
    src/chat/ChatController.h
    src/chat/WhatsAppService.cpp
    src/chat/WhatsAppService.h
    src/chat/ChatModel.cpp
    src/chat/ChatModel.h
    src/chat/ChatMessage.h
)

qt_add_executable(apprVisualautomation
    ${ENGINE_SOURCES}
    ${LEGACY_SERVICES}
    ${CHAT_MODULE}
    resources.qrc
)

target_link_libraries(apprVisualautomation
    PRIVATE
    Qt6::Quick
    Qt6::Widgets
    Qt6::Sql
    Qt6::QuickControls2
    spdlog::spdlog
    ${AVCODEC_LIB}
    ${AVFORMAT_LIB}
    ${AVUTIL_LIB}
    ${SWRESAMPLE_LIB}
    ${SWSCALE_LIB}
    ${AVFILTER_LIB}
    ole32
    mmdevapi
    uuid
    opengl32
    avrt
)

set(FORBIDDEN_QTMULTIMEDIA_PATTERNS
    "QtMultimedia"
    "QMediaPlayer"
    "QAudioOutput"
    "QVideoSink"
    "QCamera"
)

file(GLOB_RECURSE PROJECT_QTMULTIMEDIA_SOURCES
    "${CMAKE_SOURCE_DIR}/src/*.*"
    "${CMAKE_SOURCE_DIR}/ui/*.*"
    "${CMAKE_SOURCE_DIR}/qml/*.*"
)

foreach(src ${PROJECT_QTMULTIMEDIA_SOURCES})
    if (src MATCHES "src[/\\\\]main.cpp$")
        continue()
    endif()
    file(READ "${src}" _qtmm_contents)
    foreach(pattern ${FORBIDDEN_QTMULTIMEDIA_PATTERNS})
        string(FIND "${_qtmm_contents}" "${pattern}" _match_pos)
        if (NOT _match_pos EQUAL -1)
            message(FATAL_ERROR "Forbidden Qt Multimedia usage ('${pattern}') found in ${src}")
        endif()
    endforeach()
endforeach()

# --- Optional: Copy DirectX shader compiler DLLs for Qt RHI (dxcompiler/dxil) ---
# These are needed when Qt uses the Direct3D 12 backend for shader compilation.
# Adjust QT_BIN_DIR if your Qt installation lives in a different location.
set(QT_BIN_DIR "C:/Qt/6.8.3/mingw_64/bin" CACHE PATH "Path to Qt bin (for dxcompiler/dxil)")
set(QT_BIN_DIR "C:/Qt/6.8.3/mingw_64/bin" CACHE PATH "Path to Qt bin (for dxcompiler/dxil)")

if (EXISTS "${QT_BIN_DIR}/dxcompiler.dll" AND EXISTS "${QT_BIN_DIR}/dxil.dll")
    add_custom_command(TARGET apprVisualautomation POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "${QT_BIN_DIR}/dxcompiler.dll"
            "$<TARGET_FILE_DIR:apprVisualautomation>/dxcompiler.dll"
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "${QT_BIN_DIR}/dxil.dll"
            "$<TARGET_FILE_DIR:apprVisualautomation>/dxil.dll"
        COMMENT "Copying DirectX shader compiler DLLs (dxcompiler.dll, dxil.dll) to output directory"
    )
else()
    message(STATUS "dxcompiler.dll/dxil.dll not found under QT_BIN_DIR='${QT_BIN_DIR}'. "
                   "Qt will fall back to non-D3D12 shader paths.")
endif()

set(FFMPEG_BIN_DIR "${FFMPEG_ROOT}/bin")
set(FFMPEG_DLLS
    "avcodec-62.dll"
    "avformat-62.dll"
    "avutil-60.dll"
    "avfilter-11.dll"
    "swresample-6.dll"
    "swscale-9.dll"
)

foreach(DLL ${FFMPEG_DLLS})
    if (EXISTS "${FFMPEG_BIN_DIR}/${DLL}")
        add_custom_command(TARGET apprVisualautomation POST_BUILD
            COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "${FFMPEG_BIN_DIR}/${DLL}"
                "$<TARGET_FILE_DIR:apprVisualautomation>/${DLL}"
        )
    else()
        message(STATUS "FFmpeg DLL missing: ${FFMPEG_BIN_DIR}/${DLL}")
    endif()
endforeach()

# --- windeployqt packaging ---
if(WIN32)
    add_custom_command(TARGET apprVisualautomation POST_BUILD
        COMMAND "${QT_BIN_DIR}/windeployqt.exe"
            --qmldir "${CMAKE_SOURCE_DIR}"
            --no-translations
            "$<TARGET_FILE:apprVisualautomation>"
        COMMENT "Running windeployqt to deploy Qt runtime (QtMultimedia excluded by design)"
        VERBATIM
    )
    add_custom_command(TARGET apprVisualautomation POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E remove -f
            "$<TARGET_FILE_DIR:apprVisualautomation>/quickmultimediaplugin.dll"
            "$<TARGET_FILE_DIR:apprVisualautomation>/Qt6Multimedia.dll"
            "$<TARGET_FILE_DIR:apprVisualautomation>/Qt6MultimediaQuick.dll"
        COMMAND ${CMAKE_COMMAND} -E remove_directory
            "$<TARGET_FILE_DIR:apprVisualautomation>/qml/QtMultimedia"
        COMMAND ${CMAKE_COMMAND} -E remove_directory
            "$<TARGET_FILE_DIR:apprVisualautomation>/multimedia"
        COMMENT "Removing any deployed QtMultimedia plugins and QML modules"
    )
endif()
