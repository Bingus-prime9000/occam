R=/var/repos
KISS_PATH=
for r in ${OCCAM_GPU:+$R/occam/overrides/extra} $R/occam/occam $R/occam/core $R/occam/extra $R/occam/wayland $R/community/community $R/kiss-xorg/xorg; do
  [ -d "$r" ] && KISS_PATH=$KISS_PATH${KISS_PATH:+:}$r
done
export KISS_PATH CC=gcc CXX=g++
export CFLAGS="-O2 -pipe -march=x86-64 -mtune=generic"
export CXXFLAGS="$CFLAGS" MAKEFLAGS="-j$(nproc)"
# kiss leaves out man pages, docs and translations. To keep some: OCCAM_KEEP="man doc locale"
export OCCAM_KEEP="" KISS_HOOK=/usr/lib/occam/shave
unset R r
