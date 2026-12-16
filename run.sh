#!/bin/bash

RUNPATH="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"

if [[ "$(uname)" == "Darwin" ]]; then
    if [ ! -e "$RUNPATH/python312/bin/python3" ]; then
        echo "ODX is not installed. Run: bash configure_macos.sh install"
        exit 1
    fi

    SBINSTALL="$RUNPATH/SuperBuild/install"
    unset PYTHONHOME PYTHONPATH VIRTUAL_ENV CONDA_PREFIX
    export PYTHONNOUSERSITE=1
    export PYTHONPYCACHEPREFIX="$HOME/Library/Caches/ODX/pycache"
    export GDAL_DATA="$SBINSTALL/share/gdal"
    export PDAL_DRIVER_PATH="$SBINSTALL/lib"
    export PATH="$SBINSTALL/bin:$RUNPATH/python312/bin:$PATH"
    exec "$RUNPATH/python312/bin/python3" "$RUNPATH/run.py" "$@"
fi

if [ -e $RUNPATH/venv ]; then
    source $RUNPATH/venv/bin/activate
fi
export LD_LIBRARY_PATH=$LD_LIBRARY_PATH:$RUNPATH/SuperBuild/install/lib
python3 $RUNPATH/run.py "$@"

