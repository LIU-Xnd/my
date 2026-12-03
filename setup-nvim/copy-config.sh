#!/bin/bash

if [ -d nvim-config ]; then
    if [ -d nvim-config.bak ]; then
        echo "Deleting old backup"
        rm -rf nvim-config.bak
    fi
    echo "Backing up current configs"
    mv nvim-config nvim-config.bak
    fi
echo "Copying current configs"
cp ~/.config/nvim nvim-config -r
echo "Done"

