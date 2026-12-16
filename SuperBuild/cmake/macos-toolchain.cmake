get_filename_component(ODX_ROOT_DIR "${CMAKE_CURRENT_LIST_DIR}/../.." ABSOLUTE)
set(ODX_VCPKG_INSTALLED_DIR "${ODX_ROOT_DIR}/vcpkg_installed/arm64-osx-odx")
set(ODX_SB_INSTALL_DIR "${ODX_ROOT_DIR}/SuperBuild/install")

set(CMAKE_OSX_ARCHITECTURES arm64 CACHE STRING "")
set(CMAKE_OSX_DEPLOYMENT_TARGET 14.0 CACHE STRING "")

list(APPEND CMAKE_PREFIX_PATH "${ODX_VCPKG_INSTALLED_DIR}" "${ODX_SB_INSTALL_DIR}")
list(APPEND CMAKE_PROGRAM_PATH "${ODX_VCPKG_INSTALLED_DIR}/tools/pkgconf")
set(CMAKE_IGNORE_PREFIX_PATH /opt/homebrew /usr/local /opt/local)
set(CMAKE_FIND_FRAMEWORK LAST)
set(CMAKE_FIND_APPBUNDLE NEVER)

set(CMAKE_INSTALL_RPATH "${ODX_SB_INSTALL_DIR}/lib;${ODX_VCPKG_INSTALLED_DIR}/lib" CACHE STRING "")
set(CMAKE_CXX_FLAGS_INIT "-Wno-error=missing-template-arg-list-after-template-kw")
foreach(type EXE SHARED MODULE)
    set(CMAKE_${type}_LINKER_FLAGS_INIT "-Wl,-headerpad_max_install_names")
endforeach()

# Apple clang supports OpenMP, but does not ship libomp (we build it)
set(CMAKE_C_COMPILER "${ODX_ROOT_DIR}/macos/clang-omp")
set(CMAKE_CXX_COMPILER "${ODX_ROOT_DIR}/macos/clang-omp++")
foreach(lang C CXX)
    set(OpenMP_${lang}_FLAGS "-fopenmp" CACHE STRING "")
    set(OpenMP_${lang}_LIB_NAMES omp CACHE STRING "")
endforeach()
set(GFLAGS_USE_TARGET_NAMESPACE ON)

set(OpenMP_omp_LIBRARY "${ODX_SB_INSTALL_DIR}/lib/libomp.dylib" CACHE FILEPATH "")
