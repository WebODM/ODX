set(_proj_name openmp)
set(_SB_BINARY_DIR "${SB_BINARY_DIR}/${_proj_name}")
set(OPENMP_LLVM_VERSION 19.1.7)

ExternalProject_Add(llvm-cmake
  PREFIX            ${SB_BINARY_DIR}/llvm-cmake
  DOWNLOAD_DIR      ${SB_DOWNLOAD_DIR}
  URL               https://github.com/llvm/llvm-project/releases/download/llvmorg-${OPENMP_LLVM_VERSION}/cmake-${OPENMP_LLVM_VERSION}.src.tar.xz
  SOURCE_DIR        ${SB_SOURCE_DIR}/llvm-openmp/cmake
  UPDATE_COMMAND    ""
  CONFIGURE_COMMAND ""
  BUILD_COMMAND     ""
  INSTALL_COMMAND   ""
)

ExternalProject_Add(${_proj_name}
  DEPENDS           llvm-cmake
  PREFIX            ${_SB_BINARY_DIR}
  TMP_DIR           ${_SB_BINARY_DIR}/tmp
  STAMP_DIR         ${_SB_BINARY_DIR}/stamp
  #--Download step--------------
  DOWNLOAD_DIR      ${SB_DOWNLOAD_DIR}
  URL               https://github.com/llvm/llvm-project/releases/download/llvmorg-${OPENMP_LLVM_VERSION}/openmp-${OPENMP_LLVM_VERSION}.src.tar.xz
  #--Update/Patch step----------
  UPDATE_COMMAND    ""
  #--Configure step-------------
  SOURCE_DIR        ${SB_SOURCE_DIR}/llvm-openmp/openmp
  CMAKE_ARGS
    -DOPENMP_STANDALONE_BUILD=ON
    -DOPENMP_ENABLE_LIBOMPTARGET=OFF
    -DOPENMP_ENABLE_OMPT_TOOLS=OFF
    -DLIBOMP_OMPD_SUPPORT=OFF
    -DLIBOMP_INSTALL_ALIASES=OFF
    -DLIBOMP_ENABLE_SHARED=ON
    -DCMAKE_BUILD_TYPE=${CMAKE_BUILD_TYPE}
    -DCMAKE_INSTALL_PREFIX=${SB_INSTALL_DIR}
    -DCMAKE_INSTALL_LIBDIR=lib
    -DCMAKE_INSTALL_NAME_DIR=@rpath
    ${APPLE_CMAKE_ARGS}
  #--Build step-----------------
  BINARY_DIR        ${_SB_BINARY_DIR}
  #--Install step---------------
  INSTALL_DIR       ${SB_INSTALL_DIR}
  #--Output logging-------------
  LOG_DOWNLOAD      OFF
  LOG_CONFIGURE     OFF
  LOG_BUILD         OFF
)
