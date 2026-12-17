#!/bin/bash


uname=$(uname)
if [[ "$uname" != "Darwin" ]]; then
    echo "This script is meant for MacOS only."
    exit 1
fi

if [[ $2 =~ ^[0-9]+$ ]] ; then
    processes=$2
else
    processes=$(sysctl -n hw.ncpu)
fi

PYTHON_VERSION=3.12.9
PYTHON_BUILD_TAG=20250317
VCPKG_TRIPLET=arm64-osx-odx
M4_VERSION=1.4.19
AUTOCONF_VERSION=2.72
AUTOMAKE_VERSION=1.17
LIBTOOL_VERSION=2.5.4

# Pre-built vcpkg environment (URL or local path of an archive created with
# "configure_macos.sh vcpkg_export"). When empty the environment is built from source.
# Can be overridden from the environment, e.g. VCPKG_ARCHIVE_URL= to force a build.
VCPKG_ARCHIVE_URL="${VCPKG_ARCHIVE_URL-}"
VCPKG_EXPORT_NAME=vcpkg-export-macos-arm64.tar.gz

# Build in a clean environment
export PATH="/usr/bin:/bin:/usr/sbin:/sbin"
unset CPATH LIBRARY_PATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH OBJC_INCLUDE_PATH \
      PKG_CONFIG_PATH DYLD_LIBRARY_PATH DYLD_FALLBACK_LIBRARY_PATH \
      CC CXX CFLAGS CXXFLAGS CPPFLAGS LDFLAGS \
      PYTHONPATH PYTHONHOME VIRTUAL_ENV CONDA_PREFIX
export MACOSX_DEPLOYMENT_TARGET=14.0
export CMAKE_POLICY_VERSION_MINIMUM=3.5
export PIP_DISABLE_PIP_VERSION_CHECK=1
export VCPKG_DISABLE_METRICS=1

ensure_prereqs() {
    if [[ "$(uname -m)" != "arm64" ]]; then
        echo "Only Apple Silicon (arm64) is supported."
        exit 1
    fi

    if ! xcode-select -p &> /dev/null; then
        echo "You need to install the Xcode command line tools first: xcode-select --install"
        exit 1
    fi

    for cmd in git curl tar make perl m4; do
        if ! command -v $cmd &> /dev/null; then
            echo "$cmd is required but was not found"
            exit 1
        fi
    done
}

download() {
    # download <url> <output file>
    if [ ! -e "$2" ]; then
        echo "Downloading $1"
        curl -fsSL --retry 5 -o "$2.part" "$1" && mv "$2.part" "$2"
    fi
}

setup_python() {
    PYTHON="${RUNPATH}/python312/bin/python3.12"
    if [ ! -e "$PYTHON" ]; then
        mkdir -p "${RUNPATH}/SuperBuild/download"
        local archive="${RUNPATH}/SuperBuild/download/cpython-${PYTHON_VERSION}-aarch64-apple-darwin.tar.gz"
        download "https://github.com/astral-sh/python-build-standalone/releases/download/${PYTHON_BUILD_TAG}/cpython-${PYTHON_VERSION}+${PYTHON_BUILD_TAG}-aarch64-apple-darwin-install_only.tar.gz" "$archive"
        echo "Extracting --> python312/"
        rm -rf "${RUNPATH}/python312" "${RUNPATH}/python312.tmp"
        mkdir -p "${RUNPATH}/python312.tmp"
        tar -xzf "$archive" -C "${RUNPATH}/python312.tmp"
        mv "${RUNPATH}/python312.tmp/python" "${RUNPATH}/python312"
        rm -rf "${RUNPATH}/python312.tmp"
    fi
    ln -sf python3.12 "${RUNPATH}/python312/bin/python"
    "$PYTHON" --version
}

setup_autotools() {
    local prefix="${RUNPATH}/macos-tools"
    export PATH="${prefix}/bin:$PATH"
    if [ -e "${prefix}/bin/libtoolize" ]; then
        return
    fi

    local build_dir="${RUNPATH}/SuperBuild/download/autotools"
    mkdir -p "$build_dir"
    for pkg in m4-${M4_VERSION} autoconf-${AUTOCONF_VERSION} automake-${AUTOMAKE_VERSION} libtool-${LIBTOOL_VERSION}; do
        local name="${pkg%-*}"
        download "https://ftp.gnu.org/gnu/${name}/${pkg}.tar.xz" "${build_dir}/${pkg}.tar.xz"
        tar -xJf "${build_dir}/${pkg}.tar.xz" -C "$build_dir"
        echo "Building ${pkg}"
        (cd "${build_dir}/${pkg}" && ./configure --prefix="$prefix" > /dev/null && make -j$processes > /dev/null && make install > /dev/null) || exit 1
        rm -rf "${build_dir}/${pkg}"
    done
}

setup_vcpkg() {
    if [ ! -e "${RUNPATH}/vcpkg" ]; then
        git clone https://github.com/microsoft/vcpkg.git "${RUNPATH}/vcpkg"
    fi
    if [ ! -e "${RUNPATH}/vcpkg/vcpkg" ]; then
        "${RUNPATH}/vcpkg/bootstrap-vcpkg.sh" -disableMetrics
    fi

    # Use the CMake that vcpkg uses
    local cmake_bin=$("${RUNPATH}/vcpkg/vcpkg" fetch cmake | tail -1)
    export PATH="$(dirname "$cmake_bin"):$PATH"
    cmake --version | head -1

    VCPKG_INSTALLED="${RUNPATH}/vcpkg_installed/${VCPKG_TRIPLET}"
    if [ ! -z "$VCPKG_ARCHIVE_URL" ]; then
        if [ ! -e "$VCPKG_INSTALLED" ]; then
            download_vcpkg_env
        fi
        echo "Using pre-built vcpkg dependencies (${VCPKG_INSTALLED})"
        return
    fi

    setup_autotools

    echo "Building vcpkg dependencies"
    cd "${RUNPATH}"
    ./vcpkg/vcpkg install \
        --triplet ${VCPKG_TRIPLET} \
        --host-triplet ${VCPKG_TRIPLET} \
        --overlay-triplets="${RUNPATH}/macos/vcpkg-triplets" \
        --x-install-root="${RUNPATH}/vcpkg_installed" \
        --clean-after-build || exit 1
}

download_vcpkg_env() {
    local archive="$VCPKG_ARCHIVE_URL"
    local downloaded=
    if [ ! -f "$archive" ]; then
        archive="${RUNPATH}/vcpkg-env.tar.gz"
        downloaded=1
        download "$VCPKG_ARCHIVE_URL" "$archive" || exit 1
    fi

    echo "Extracting $(basename "$archive") --> vcpkg_installed/"
    local tmp="${RUNPATH}/vcpkg_installed.tmp"
    rm -rf "$tmp" "${RUNPATH}/vcpkg_installed"
    mkdir -p "$tmp"
    tar -xzf "$archive" -C "$tmp" || exit 1
    if [ ! -e "${tmp}/vcpkg_installed/${VCPKG_TRIPLET}/lib" ]; then
        echo "${VCPKG_ARCHIVE_URL} is not a valid vcpkg environment (vcpkg_installed/${VCPKG_TRIPLET} not found)"
        exit 1
    fi
    mv "${tmp}/vcpkg_installed" "${RUNPATH}/vcpkg_installed"
    rm -rf "$tmp"
    if [ ! -z "$downloaded" ]; then
        rm -f "$archive"
    fi
}

vcpkg_export() {
    # Always export an environment that was built from source
    VCPKG_ARCHIVE_URL=
    ensure_prereqs
    setup_vcpkg

    local out="${RUNPATH}/${VCPKG_EXPORT_NAME}"
    echo "Creating ${out}"
    rm -f "$out"
    # The installed tree is relocatable (libraries use @rpath/@loader_path)
    COPYFILE_DISABLE=1 tar -czf "$out" -C "${RUNPATH}" \
        --exclude '.DS_Store' --exclude 'issue_body.md' --exclude 'manifest-info.json' \
        vcpkg_installed || exit 1
    echo "Done! ${out}"
}

installreqs() {
    ensure_prereqs
    setup_python
    setup_vcpkg

    echo "Installing Python requirements"

    # The GDAL Python bindings are built from source against vcpkg's GDAL,
    # which does not ship gdal-config
    local gdal_version=$(grep -E '^# *define +GDAL_RELEASE_NAME' "${VCPKG_INSTALLED}/include/gdal_version.h" | cut -d'"' -f2)
    local gdal_config="${RUNPATH}/SuperBuild/download/gdal-config/gdal-config"
    mkdir -p "$(dirname "$gdal_config")"
    cat > "$gdal_config" <<EOF
#!/bin/sh
case "\$1" in
    --version) echo "${gdal_version}" ;;
    --prefix) echo "${VCPKG_INSTALLED}" ;;
    --cflags) echo "-I${VCPKG_INSTALLED}/include" ;;
    --libs) echo "-L${VCPKG_INSTALLED}/lib -lgdal" ;;
    --datadir) echo "${VCPKG_INSTALLED}/share/gdal" ;;
    *) exit 1 ;;
esac
EOF
    chmod +x "$gdal_config"

    set -e
    "$PYTHON" -m pip install -U pip setuptools wheel
    # edt and gdal require numpy to build
    "$PYTHON" -m pip install numpy==2.3.2
    PATH="$(dirname "$gdal_config"):$PATH" LDFLAGS="-Wl,-rpath,${VCPKG_INSTALLED}/lib -Wl,-headerpad_max_install_names" \
        "$PYTHON" -m pip install --no-build-isolation --no-binary gdal "$(grep -E '^gdal\[numpy\]==.*darwin' requirements.txt | cut -d';' -f1 | xargs)"
    "$PYTHON" -m pip install -r requirements.txt
    set +e
}

fixup() {
    echo "Making binaries relocatable"
    local sb_install="${RUNPATH}/SuperBuild/install"

    # GDAL/PROJ tools and data
    mkdir -p "${sb_install}/bin" "${sb_install}/share"
    for tool in "${VCPKG_INSTALLED}/tools/gdal/"*; do
        if [ -f "$tool" ]; then
            cp -f "$tool" "${sb_install}/bin/"
        fi
    done
    rm -rf "${sb_install}/share/gdal" "${sb_install}/share/proj"
    cp -R "${VCPKG_INSTALLED}/share/gdal" "${sb_install}/share/gdal"
    mkdir -p "${sb_install}/share/proj"
    cp "${VCPKG_INSTALLED}/share/proj/"*.{db,ini,json} "${sb_install}/share/proj/" 2> /dev/null

    "$PYTHON" "${RUNPATH}/macos/macho.py" fixup \
        --lib-dir "${sb_install}/lib" \
        --search-dir "${VCPKG_INSTALLED}/lib" \
        "${sb_install}" "${RUNPATH}/python312"
}

install() {
    installreqs

    set -eo pipefail

    echo "Compiling SuperBuild"
    cd "${RUNPATH}/SuperBuild"
    mkdir -p build && cd build
    cmake .. -DCMAKE_BUILD_TYPE=Release && make -j$processes

    fixup

    echo "Running smoke test"
    "${RUNPATH}/run.sh" --help > /dev/null

    echo "Configuration Finished"
}

notarize() {
    # notarize <file to submit> <file to staple>
    echo "Notarizing $(basename "$1") (this can take a while)"
    local result=$(xcrun notarytool submit "$1" "${NOTARY_ARGS[@]}" --wait --timeout 2h --output-format json)
    echo "$result"
    local submission_id=$(echo "$result" | "$PYTHON" -c "import json,sys; print(json.load(sys.stdin)['id'])")
    if ! echo "$result" | grep -q '"status":"Accepted"'; then
        xcrun notarytool log "$submission_id" "${NOTARY_ARGS[@]}"
        echo "Notarization failed"
        exit 1
    fi
    xcrun stapler staple "$2"
    xcrun stapler validate "$2"
}

dist() {
    # Optional environment variables:
    #   CODESIGN_IDENTITY  "Developer ID Application: ..." (default: ad-hoc signing)
    #   NOTARY_PROFILE     notarytool keychain profile (see: xcrun notarytool store-credentials)
    #   or NOTARY_KEY, NOTARY_KEY_ID, NOTARY_ISSUER for an App Store Connect API key
    ensure_prereqs
    PYTHON="${RUNPATH}/python312/bin/python3.12"
    if [ ! -e "${RUNPATH}/SuperBuild/install/bin/opensfm" ] || [ ! -e "$PYTHON" ]; then
        echo "You need to run configure_macos.sh install before you can run dist"
        exit 1
    fi

    set -eo pipefail

    local version=$(head -1 "${RUNPATH}/VERSION" | xargs)
    local stage="${RUNPATH}/dist/stage"
    local bundle="${stage}/ODX.app"
    local app="${bundle}/Contents/Resources/ODX"
    local dmg="${RUNPATH}/dist/ODX_${version}.dmg"
    local identity="${CODESIGN_IDENTITY:--}"

    NOTARY_ARGS=()
    if [ "$identity" != "-" ]; then
        if [ ! -z "$NOTARY_PROFILE" ]; then
            NOTARY_ARGS=(--keychain-profile "$NOTARY_PROFILE")
        elif [ ! -z "$NOTARY_KEY" ]; then
            NOTARY_ARGS=(--key "$NOTARY_KEY" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER")
        fi
    fi

    echo "Staging --> ${app}"
    rm -rf "$stage"
    mkdir -p "$app/SuperBuild/install"

    local excludes=(--exclude '__pycache__' --exclude '.DS_Store' --exclude '*.a' --exclude '*.o')
    for d in contrib licenses modules stages; do
        rsync -a "${excludes[@]}" "${RUNPATH}/$d" "$app/"
    done
    rsync -a "${excludes[@]}" \
        --exclude 'test/' --exclude 'tests/' --exclude 'idlelib/' --exclude 'tkinter/' --exclude 'turtledemo/' \
        --exclude 'lib/python3.12/config-3.12-darwin/' \
        "${RUNPATH}/python312" "$app/"
    rsync -a "${excludes[@]}" \
        --exclude '/bin/opensfm/.git' --exclude '/bin/opensfm/.github' --exclude '/bin/opensfm/annotation_gui_gcp' \
        --exclude '/bin/opensfm/doc' --exclude '/bin/opensfm/viewer' --exclude '/bin/opensfm/data' \
        --exclude '/bin/opensfm/opensfm/src/' \
        --exclude '/bin/setup_vars_opencv4.sh' --exclude '/bin/pdal-config' --exclude 'perllocal.pod' --exclude '.packlist' \
        "${RUNPATH}/SuperBuild/install/bin" "$app/SuperBuild/install/"
    rsync -a "${excludes[@]}" --exclude 'cmake/' --exclude 'pkgconfig/' \
        "${RUNPATH}/SuperBuild/install/lib" "$app/SuperBuild/install/"
    rsync -a "${excludes[@]}" --exclude 'doc/' --exclude 'man/' \
        "${RUNPATH}/SuperBuild/install/share" "$app/SuperBuild/install/"
    for f in run.sh run.py settings.yaml VERSION LICENSE README.md macos/console.sh; do
        cp "${RUNPATH}/$f" "$app/"
    done
    mkdir -p "$app/bin"
    cp "${RUNPATH}/macos/odx" "$app/bin/"

    echo "Creating ODX.app"
    mkdir -p "${bundle}/Contents/MacOS"
    sed "s|@VERSION@|${version}|g" "${RUNPATH}/macos/Info.plist" > "${bundle}/Contents/Info.plist"
    clang -O2 -arch arm64 -mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET} \
        -o "${bundle}/Contents/MacOS/ODX" "${RUNPATH}/macos/launcher.c"
    local iconset="${RUNPATH}/dist/ODX.iconset"
    rm -rf "$iconset" && mkdir -p "$iconset"
    for size in 16 32 128 256 512; do
        sips -z $size $size "${RUNPATH}/macos/ODX.png" --out "${iconset}/icon_${size}x${size}.png" > /dev/null
        sips -z $((size * 2)) $((size * 2)) "${RUNPATH}/macos/ODX.png" --out "${iconset}/icon_${size}x${size}@2x.png" > /dev/null
    done
    iconutil -c icns "$iconset" -o "${bundle}/Contents/Resources/ODX.icns"
    rm -rf "$iconset"

    # Nothing in the bundle may reference the build directory, and no compiled
    # Python files may be shipped (they are written to PYTHONPYCACHEPREFIX at runtime)
    echo "Removing references to ${RUNPATH}"
    "$PYTHON" "${RUNPATH}/macos/macho.py" scrub --prefix "$RUNPATH" "$bundle"

    echo "Signing with identity: ${identity}"
    "$PYTHON" "${RUNPATH}/macos/macho.py" sign --identity "$identity" \
        --entitlements "${RUNPATH}/macos/entitlements.plist" "$app"
    local timestamp=--timestamp
    if [ "$identity" == "-" ]; then
        timestamp=
    fi
    codesign --force $timestamp --options runtime --sign "$identity" "$bundle"
    codesign --verify --deep --strict "$bundle"

    # Staple the app too, so that it can be verified offline once copied out of the DMG
    if [ ${#NOTARY_ARGS[@]} -gt 0 ]; then
        local zip="${RUNPATH}/dist/ODX.zip"
        ditto -c -k --keepParent "$bundle" "$zip"
        notarize "$zip" "$bundle"
        rm -f "$zip"
    fi

    echo "Creating ${dmg}"
    rm -f "$dmg"
    # dmgbuild lays out the DMG window (background, icon positions) without scripting Finder;
    # it's installed outside of python312 so that it doesn't get shipped
    local tools="${RUNPATH}/dist/tools"
    if [ ! -e "${tools}/dmgbuild" ]; then
        "$PYTHON" -m pip install --target "$tools" dmgbuild==1.6.5
    fi
    tiffutil -cathidpicheck "${RUNPATH}/macos/dmg-background.png" "${RUNPATH}/macos/dmg-background@2x.png" \
        -out "${RUNPATH}/dist/dmg-background.tiff"
    PYTHONPATH="$tools" "$PYTHON" -m dmgbuild -s "${RUNPATH}/macos/dmg_settings.py" \
        -D app="$bundle" -D background="${RUNPATH}/dist/dmg-background.tiff" "ODX ${version}" "$dmg"
    rm -rf "$stage" "${RUNPATH}/dist/dmg-background.tiff"

    # dmgbuild does not fail if copying the app fails, so check the result
    local mnt="${RUNPATH}/dist/mnt"
    mkdir -p "$mnt"
    hdiutil attach -nobrowse -readonly -mountpoint "$mnt" "$dmg" > /dev/null
    local dmg_ok=1
    codesign --verify --deep --strict "${mnt}/ODX.app" || dmg_ok=0
    hdiutil detach "$mnt" > /dev/null
    if [ $dmg_ok -eq 0 ]; then
        echo "${dmg} does not contain a valid ODX.app"
        exit 1
    fi

    if [ "$identity" != "-" ]; then
        codesign --force --timestamp --sign "$identity" "$dmg"

        if [ ${#NOTARY_ARGS[@]} -gt 0 ]; then
            notarize "$dmg" "$dmg"
        else
            echo "Skipping notarization (set NOTARY_PROFILE or NOTARY_KEY)"
        fi
    fi

    echo "Done! ${dmg}"
}

uninstall() {
    echo "Removing SuperBuild and build directories"
    cd "${RUNPATH}/SuperBuild"
    rm -rfv build src download install
    cd "${RUNPATH}"
    rm -rfv build python312 vcpkg_installed vcpkg_installed.tmp vcpkg-env.tar.gz macos-tools dist
}

reinstall() {
    echo "Reinstalling ODX modules"
    uninstall
    install
}

clean() {
    rm -rf \
        "${RUNPATH}/SuperBuild/build" \
        "${RUNPATH}/SuperBuild/download" \
        "${RUNPATH}/SuperBuild/src" \
        "${RUNPATH}/vcpkg/buildtrees" \
        "${RUNPATH}/vcpkg/packages" \
        "${RUNPATH}/vcpkg/downloads"

    # find and delete static libraries and intermediate object files
    find "${RUNPATH}/SuperBuild/install" -type f -name "*.a" -delete -or -type f -name "*.o" -delete
}

usage() {
    echo "Usage:"
    echo "bash configure_macos.sh <install|reinstall|uninstall|installreqs|dist|vcpkg_export|clean|help> [nproc]"
    echo "Subcommands:"
    echo "  install"
    echo "    Installs all dependencies and modules for running ODX"
    echo "    Set VCPKG_ARCHIVE_URL to the URL (or path) of a pre-built vcpkg environment to skip building vcpkg dependencies"
    echo "  reinstall"
    echo "    Removes SuperBuild and build modules, then re-installs them."
    echo "  uninstall"
    echo "    Removes SuperBuild, Python and vcpkg dependencies"
    echo "  installreqs"
    echo "    Only installs the requirements (does not build SuperBuild)"
    echo "  dist"
    echo "    Creates a signed DMG in dist/"
    echo "    Set CODESIGN_IDENTITY and NOTARY_PROFILE (or NOTARY_KEY, NOTARY_KEY_ID, NOTARY_ISSUER)"
    echo "  vcpkg_export"
    echo "    Builds the vcpkg dependencies and exports them to ${VCPKG_EXPORT_NAME}"
    echo "  clean"
    echo "    Cleans the SuperBuild directory by removing temporary files. "
    echo "  help"
    echo "    Displays this message"
    echo "[nproc] is an optional argument that can set the number of processes for the make -j tag. By default it uses $(sysctl -n hw.ncpu)"
}

if [[ $1 =~ ^(install|reinstall|uninstall|installreqs|dist|vcpkg_export|clean)$ ]]; then
    RUNPATH="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
    "$1"
else
    echo "Invalid instructions." >&2
    usage
    exit 1
fi
