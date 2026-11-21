#!/bin/bash
# Compatibility for device trees still referencing vendor/lineage config paths
if [ ! -e vendor/lineage/config ]; then
    mkdir -p vendor/lineage
    ln -s ../arfox/config vendor/lineage/config
fi
