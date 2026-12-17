#!/bin/bash

ODXBASE="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
cd "$ODXBASE"
export PATH="$ODXBASE/bin:$ODXBASE:$PATH"
export PYTHONPYCACHEPREFIX="$HOME/Library/Caches/ODX/pycache"

printf '\033]0;ODX Console\007'
clear
echo '/============================\'
echo '||    ___    ____   __  __  ||'
echo '||   / _ \  |  _ \  \ \/ /  ||'
echo '||  | | | | | | | |  \  /   ||'
echo '||  | |_| | | |_| |  /  \   ||'
echo '||   \___/  |____/  /_/\_\  ||'
echo '||                          ||'
echo '\============================/'
echo "       version: $(head -1 VERSION)"
echo
./run.sh --help

exec "${SHELL:-/bin/zsh}" -l
