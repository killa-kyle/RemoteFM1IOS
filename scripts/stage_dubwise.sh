#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-only
# Copyright (C) 2026 RemoteFM1 contributors
# Local experiment only. Run before building a fresh, disposable copy of the iOS project, never for distribution.
# Pass the staged source directory (without .git) and a separate clean checkout of https://github.com/aviron3/fm-1.
# RFM_STORE_BUILD=YES in this copy selects the usual subset plus the two native cores. Do not submit the copy.
# Keep the checkout until the build finishes. Its generators write to its own build/ directory.
set -eu
src=$(cd "${1:?expected a disposable source copy}" && pwd -P)
dub=$(cd "${2:?expected a DUBWISE checkout}" && pwd -P)
test -f "$src/RemoteFM1.xcodeproj/project.pbxproj"
test ! -e "$src/build/cores/ios/CMakeCache.txt"
test -z "$(git -C "$dub" status --porcelain)"
test "$(git -C "$dub" rev-parse HEAD)" = 48df096e1050a32fb277b46779050b73cc57b03e
if git -C "$src" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    echo "Use a disposable copy outside a Git working tree." >&2
    exit 1
fi
cd "$src"
mkdir -p cores/dubwise build/cores/src/cores
test ! -e cores/dubwise/core.cmake
ln -s "$dub" build/cores/src/cores/dubwise
cat > cores/dubwise/core.cmake <<'CMAKE'
# SPDX-License-Identifier: GPL-3.0-only
set(dub ${CMAKE_SOURCE_DIR}/cores/dubwise)
set(fw ${CMAKE_SOURCE_DIR}/core-glue/felucca_web)
file(READ "${fw}/felucca_web_181.c" unit)
string(REPLACE "../../cores/Felucca/" "${dub}/" unit "${unit}")
file(GENERATE OUTPUT "${CMAKE_CURRENT_BINARY_DIR}/dubwise_web.c" CONTENT "${unit}")
fm1_add_core(dubwise ${CMAKE_CURRENT_LIST_DIR} SOURCE ${dub} UNIT core.c DESC desc.c
    FAMILY felucca_web LICENSE GPL-3.0-only VERSION "dub-0.1"
    GEN ui_fonts.h ui_icons.h ui_keycaps.h ui_palettes.h felucca_tables.h felucca_fm6.h felucca_samples.h felucca_adpcm.h
    DEFINES FELUCCA_VERSION="dub-0.1"
    INCLUDES ${fw} ${CMAKE_CURRENT_BINARY_DIR} ${dub}/firmware/hal ${dub}/firmware/bsp/chip ${dub}/firmware/bsp/boards/fm1)
CMAKE
cat > cores/dubwise/core.c <<'C'
// SPDX-License-Identifier: GPL-3.0-only
#define FM1CORE_FW_P dw
#define FM1CORE_FW_WEB_C "dubwise_web.c"
#define FM1CORE_FW_ANIM_IDLE 1
#define FM1CORE_FW_EDITOR_C "../../cores/dubwise/firmware/src/editor.c"
#define FM1CORE_FW_OTA_C "../../cores/dubwise/firmware/bsp/chip/ota.c"
#define FELUCCA_ID "FM-1_900"
#include "fw_core.h"
C
cat > cores/dubwise/desc.c <<'C'
// SPDX-License-Identifier: GPL-3.0-only
#define FM1CORE_FW_P dw
#define FM1CORE_FW_NAME "DUBWISE"
#define FM1CORE_FW_REPO "https://github.com/aviron3/fm-1"
#define FM1CORE_FW_SCL "SEL"
#include "fw_desc.h"
C
grep -q 'dubwise/core.cmake' cores/CMakeLists.txt || sed -i '' '/include(.*felucca_web\/core_felucca.cmake)/a\
    include(${RFM_OWN}/dubwise/core.cmake)
' cores/CMakeLists.txt
for id in felucca dubwise; do grep -qx "$id" cores/store-cores.txt || echo "$id" >> cores/store-cores.txt; done
