/*
 * Quad-core software map (cloud_dual Type-6 bring-up)
 *
 * Extends dual_core_map.h with release mask and stack documentation.
 * Hardware: CPU_CTRL bits 0..2 release CPU1..CPU3; CPU0 always runs from POR.
 */
#ifndef QUAD_CORE_MAP_H
#define QUAD_CORE_MAP_H

#include "dual_core_map.h"

/* Write to CONFREG_CPU_CTRL_VA to release secondaries */
#define QUAD_RELEASE_CPU1     CPU1_RELEASE_BIT
#define QUAD_RELEASE_CPU2     CPU2_RELEASE_BIT
#define QUAD_RELEASE_CPU3     CPU3_RELEASE_BIT
#define QUAD_RELEASE_ALL      CPU_RELEASE_ALL_BITS  /* 0x7 */

/*
 * Physical stack tops (start.S); keep index[11:4] non-aliasing under WT+snoop:
 *   CPU0: 0x1c0ff000
 *   CPU1: 0x1c0f7800
 *   CPU2: 0x1c0ef000
 *   CPU3: 0x1c0e7800
 */
#define STACK_TOP_CPU0        0x1c0ff000u
#define STACK_TOP_CPU1        0x1c0f7800u
#define STACK_TOP_CPU2        0x1c0ef000u
#define STACK_TOP_CPU3        0x1c0e7800u

#endif
