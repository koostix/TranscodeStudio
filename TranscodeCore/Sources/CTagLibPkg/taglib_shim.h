#ifndef TAGLIB_SHIM_H
#define TAGLIB_SHIM_H

/* Pure-C placeholder header so SwiftPM exposes pkg-config flags for TagLib to C++ targets. */
static inline int ts_taglib_pkg_present(void) { return 1; }

#endif
