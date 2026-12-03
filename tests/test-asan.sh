#!/usr/bin/env bash
# build --asan and create --asan | --normal: the AddressSanitizer build lives
# in its own folders, never touching the normal build; create swaps only the
# world server's container between the two, and status says which runs.
# podman is stubbed (tests/stubs/podman): nothing compiles or runs - the
# commands' podman lines are read from its log.
# shellcheck disable=SC2034  # out/rc are read by the assertions chk evaluates
set -uo pipefail
TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENG="${TELDRASSIL:-${TEST_DIR}/../teldrassil.sh}"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export PATH="${TEST_DIR}/stubs:$PATH" XDG_CONFIG_HOME="$T/config" STUB_LOG="$T/podman.log" STUB_IMAGE=1
unset TELDRASSIL_PROFILE STUB_RUNNING STUB_STOPPED STUB_ENV
pass=0; fail=0
ok(){ printf '  \033[32mPASS\033[0m %s\n' "$1"; pass=$((pass+1)); }
bad(){ printf '  \033[31mFAIL\033[0m %s\n' "$1"; fail=$((fail+1)); }
chk(){ if eval "$2"; then ok "$1"; else bad "$1"; fi; }
hdr(){ printf '\n\033[36m== %s\033[0m\n' "$1"; }
run(){ out="$("$ENG" "$@" 2>&1)"; rc=$?; }
logged(){ grep -E -- "$1" "$T/podman.log"; }

# A kalimdor-style tree (PROVENANCE.md: no patches applied), a normal build,
# the client data and the config files.
W="$T/work"
mkdir -p "$W/src/mangos-classic" "$W/src/playerbots" "$W/install/bin" "$W/etc" \
         "$W/data/dbc" "$W/data/maps" "$W/data/vmaps" "$W/data/mmaps"
: > "$W/src/PROVENANCE.md"
for b in mangosd realmd; do printf '#!/bin/sh\n' > "$W/install/bin/$b"; chmod +x "$W/install/bin/$b"; done
: > "$W/etc/mangosd.conf"; : > "$W/etc/realmd.conf"
run set WORK_DIR "$W"
run set ETC_DIR "$W/etc"
# scenario — a clean stub: no container, nothing logged.
scenario() {
    unset STUB_RUNNING STUB_STOPPED STUB_ENV
    rm -rf "$T/state"; mkdir -p "$T/state"; export STUB_STATE="$T/state"
    : > "$T/podman.log"
}

hdr "build --asan: its own folders, RelWithDebInfo, the sanitizer on"
scenario; run build --asan
line="$(<"$T/podman.log")"   # the build's script spans lines
chk "the build container mounts build-asan and install-asan"   '[[ "$line" == *"$W/build-asan:/build:z"* && "$line" == *"$W/install-asan:/install:z"* ]]'
chk "  RelWithDebInfo, -fsanitize=address, frame pointers kept" '[[ "$line" == *"CMAKE_BUILD_TYPE=RelWithDebInfo"* && "$line" == *"CMAKE_CXX_FLAGS='"'"'-fsanitize=address -fno-omit-frame-pointer'"'"'"* && "$line" == *"CMAKE_EXE_LINKER_FLAGS=-fsanitize=address"* ]]'
chk "  no extractors"                                          '[[ "$line" == *"BUILD_EXTRACTORS=OFF"* ]]'
chk "  its log is build-asan.log"                              '[[ "$out" == *"build-asan.log"* ]]'
chk "  the normal build folder is not touched"                 '[[ "$line" != *"$W/build:/build"* && "$line" != *"$W/install:/install"* ]]'

hdr "build (no flag): as before"
scenario; run build
line="$(<"$T/podman.log")"   # the build's script spans lines
chk "the normal folders, Release, extractors, no sanitizer"    '[[ "$line" == *"$W/build:/build:z"* && "$line" == *"$W/install:/install:z"* && "$line" == *"CMAKE_BUILD_TYPE=Release"* && "$line" == *"BUILD_EXTRACTORS=ON"* && "$line" != *sanitize* ]]'

hdr "build --asan --clean clears build-asan only"
mkdir -p "$W/build/keep" "$W/build-asan/old"
scenario; run build --asan --clean
chk "build-asan cleared, build kept"                           '[[ ! -e "$W/build-asan/old" && -d "$W/build/keep" ]]'

hdr "create --asan needs the ASan build"
scenario; export STUB_STOPPED=teldrassil-mangosd
run create --asan
chk "refused, naming 'build --asan'"                           '[[ $rc -ne 0 && "$out" == *"build --asan"* ]] && ! logged "^podman (rm|create) " >/dev/null'

mkdir -p "$W/install-asan/bin"
for b in mangosd realmd; do printf '#!/bin/sh\n' > "$W/install-asan/bin/$b"; chmod +x "$W/install-asan/bin/$b"; done

hdr "create --asan: the world server running"
scenario; export STUB_RUNNING="teldrassil-mangosd teldrassil-realmd"
run create --asan
chk "refused: 'stop' first; nothing removed"                   '[[ $rc -ne 0 && "$out" == *"stop"* ]] && ! logged "^podman rm " >/dev/null'

hdr "create --asan: the world server stopped, the realm server running"
scenario; export STUB_RUNNING=teldrassil-realmd STUB_STOPPED=teldrassil-mangosd
run create --asan
world="$(logged '^podman create --name teldrassil-mangosd ')"
chk "the world container is replaced"                          '[[ $rc -eq 0 ]] && logged "^podman rm teldrassil-mangosd$" >/dev/null && [[ -n "$world" ]]'
chk "  on install-asan's binaries"                             '[[ "$world" == *"$W/install-asan/bin:/install/bin:ro,z"* ]]'
chk "  with ASAN_OPTIONS (ASAN_OPTS default), reports in /logs" '[[ "$world" == *"-e ASAN_OPTIONS=log_path=/logs/asan:detect_leaks=0:quarantine_size_mb=1024:malloc_context_size=30 "* ]]'
chk "  and no restart policy"                                  '[[ "$world" != *--restart* ]]'
chk "the realm server is left alone"                           '! logged "^podman (rm|create).*teldrassil-realmd" >/dev/null'

hdr "ASAN_OPTS changes what the container gets"
run set ASAN_OPTS "log_path=/logs/asan:detect_leaks=0:alloc_dealloc_mismatch=0"
scenario; export STUB_STOPPED="teldrassil-mangosd teldrassil-realmd"
run create --asan
chk "its value is passed"                                      'logged "^podman create --name teldrassil-mangosd .*-e ASAN_OPTIONS=log_path=/logs/asan:detect_leaks=0:alloc_dealloc_mismatch=0 " >/dev/null'
run unset ASAN_OPTS

hdr "create --normal: back to the normal build"
scenario; export STUB_RUNNING=teldrassil-realmd STUB_STOPPED=teldrassil-mangosd
run create --normal
world="$(logged '^podman create --name teldrassil-mangosd ')"
chk "the world container is replaced on install/bin"           '[[ $rc -eq 0 && "$world" == *"$W/install/bin:/install/bin:ro,z"* ]]'
chk "  restart on-failure, no ASAN_OPTIONS"                    '[[ "$world" == *"--restart on-failure"* && "$world" != *ASAN_OPTIONS* ]]'
chk "the realm server is left alone"                           '! logged "^podman (rm|create).*teldrassil-realmd" >/dev/null'

hdr "create --asan --normal"
scenario; run create --asan --normal
chk "refused"                                                  '[[ $rc -ne 0 && "$out" == *"not both"* ]]'

hdr "status: the ASan build is named"
scenario; export STUB_STOPPED="teldrassil-mangosd" STUB_ENV=$'PATH=/usr/bin\nASAN_OPTIONS=log_path=/logs/asan'
run status
chk "a warning, and the way back"                              '[[ "$out" == *"AddressSanitizer build"* && "$out" == *"create --normal"* ]]'
export STUB_ENV="PATH=/usr/bin"
run status
chk "  none on the normal build"                               '[[ "$out" != *"AddressSanitizer"* ]]'

printf '\npass=%d fail=%d\n' "$pass" "$fail"
(( fail == 0 ))
