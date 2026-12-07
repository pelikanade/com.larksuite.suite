#!/bin/sh
set -eu

bsdtar -O -xf Lark-linux.deb 'data.*' | bsdtar --no-same-owner -xf -
mv opt/bytedance/lark .
rm -rf opt usr Lark-linux.deb
