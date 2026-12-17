set(_proj_name opensfm)
set(_SB_BINARY_DIR "${SB_BINARY_DIR}/${_proj_name}")
include(ProcessorCount)
ProcessorCount(nproc)

set(EXTRA_INCLUDE_DIRS "")
if(WIN32)
  set(OpenCV_DIR "${SB_INSTALL_DIR}/x64/vc17/lib")
  set(BUILD_CMD ${CMAKE_COMMAND} --build "${SB_BUILD_DIR}/opensfm" --config "${CMAKE_BUILD_TYPE}")
  set(LASZIP_LIB "${SB_INSTALL_DIR}/lib/laszip.lib")

else()
  set(BUILD_CMD make "-j${nproc}")
  if (APPLE)
    set(OpenCV_DIR "${SB_INSTALL_DIR}/lib/cmake/opencv4")
    set(EXTRA_INCLUDE_DIRS "${VCPKG_INSTALLED_DIR}/include")
    set(OSFM_EXTRA_ARGS -DSUITESPARSE_INCLUDE_DIR_HINTS=${VCPKG_INSTALLED_DIR}/include/suitesparse
                        -DSUITESPARSE_LIBRARY_DIR_HINTS=${VCPKG_INSTALLED_DIR}/lib)
    set(LASZIP_LIB "${SB_INSTALL_DIR}/lib/liblaszip.dylib")

  else()
    set(OpenCV_DIR "${SB_INSTALL_DIR}/lib/cmake/opencv4")
    set(LASZIP_LIB "${SB_INSTALL_DIR}/lib/liblaszip.so")
  endif()
endif()

ExternalProject_Add(${_proj_name}
  DEPENDS           abseil ceres opencv gflags laszip
  PREFIX            ${_SB_BINARY_DIR}
  TMP_DIR           ${_SB_BINARY_DIR}/tmp
  STAMP_DIR         ${_SB_BINARY_DIR}/stamp
  #--Download step--------------
  DOWNLOAD_DIR      ${SB_DOWNLOAD_DIR}
  GIT_REPOSITORY    https://github.com/WebODM/OpenSfM/
  GIT_TAG           0b01dda3f680833ff1f085d94ce1e94fb28da7cb
  #--Update/Patch step----------
  UPDATE_COMMAND    git submodule update --init --recursive
  #--Configure step-------------
  SOURCE_DIR        ${SB_INSTALL_DIR}/bin/${_proj_name}
  CONFIGURE_COMMAND ${CMAKE_COMMAND} <SOURCE_DIR>/${_proj_name}/src
    -DCERES_ROOT_DIR=${SB_INSTALL_DIR}
    -DOpenCV_DIR=${OpenCV_DIR}
    -DADDITIONAL_INCLUDE_DIRS=${SB_INSTALL_DIR}/include
    -DYET_ADDITIONAL_INCLUDE_DIRS=${EXTRA_INCLUDE_DIRS}
    -DOPENSFM_BUILD_TESTS=off
    -DPYTHON_EXECUTABLE=${PYTHON_EXE_PATH}
    -DLASZIP_LIBRARY=${LASZIP_LIB}
    -DLASZIP_INCLUDE_DIR=${SB_INSTALL_DIR}/include/laszip
    -Dabsl_DIR=${SB_INSTALL_DIR}/lib/cmake/absl
    -DCMAKE_INSTALL_PREFIX=${SB_INSTALL_DIR}/bin/${_proj_name}/opensfm
    ${WIN32_CMAKE_ARGS}
    ${APPLE_CMAKE_ARGS}
    ${OSFM_EXTRA_ARGS}
  BUILD_COMMAND ${BUILD_CMD}
  #--Build step-----------------
  BINARY_DIR        ${_SB_BINARY_DIR}
  #--Output logging-------------
  LOG_DOWNLOAD      OFF
  LOG_CONFIGURE     OFF
  LOG_BUILD         OFF
)
