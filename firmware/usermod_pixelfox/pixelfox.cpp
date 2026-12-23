// WLED 16 entry point: usermods are libraries that register themselves.
// (WLED 0.15 builds include usermod_pixelfox.h from usermods_list.cpp
// instead, see firmware/build.sh history.)
#include "usermod_pixelfox.h"

static PixelFoxUsermod pixelfox_usermod;
REGISTER_USERMOD(pixelfox_usermod);
