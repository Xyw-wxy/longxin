/*
 * Dual/quad-core software map (confreg)
 *
 * Physical: 0x1f20f600 / 0x1f20f604
 * Virtual:  0xbf20f600 / 0xbf20f604  (same DMW as other confreg regs)
 *
 * CPU_CTRL:
 *   bit0: release CPU1 (1=run)
 *   bit1: release CPU2 (1=run)  — cloud_dual 4-core
 *   bit2: release CPU3 (1=run)  — cloud_dual 4-core
 * MAILBOX (0x1f20f604 / VA 0xbf20f604): optional MMIO word.
 * dual_core_test uses SRAM ipc_mb for inter-core handshake (WT+snoop);
 * CPU0 publishes final MB_DONE_* to confreg MAILBOX for the sim TB.
 * Avoid dual-master poll loops on confreg (CPU0 reads can starve CPU1 stores).
 *
 * Boot: CPU0 runs from reset; CPU1/2/3 held until CPU_CTRL bits set.
 * All cores share reset vector; start.S branches on csr.CPUID (0x20).
 * Cache coherency: write-through + snoop invalidate (hardware).
 */
#ifndef DUAL_CORE_MAP_H
#define DUAL_CORE_MAP_H

#define CONFREG_CPU_CTRL      0x1f20f600u
#define CONFREG_MAILBOX       0x1f20f604u

#define CONFREG_CPU_CTRL_VA   0xbf20f600u
#define CONFREG_MAILBOX_VA    0xbf20f604u

#define CPU1_RELEASE_BIT      0x1u
#define CPU2_RELEASE_BIT      0x2u
#define CPU3_RELEASE_BIT      0x4u
#define CPU_RELEASE_ALL_BITS  0x7u

/* Mailbox protocol for dual_core_test */
#define MB_IDLE               0x00000000u
#define MB_GO                 0xC0DE0001u  /* CPU0 -> CPU1: shared buffer ready */
#define MB_DONE_OK            0xC0DE0002u  /* CPU1 -> CPU0: coherency check OK */
#define MB_DONE_FAIL          0xC0DE0003u  /* CPU1 -> CPU0: coherency check FAIL */
#define MB_CPU1_READY         0xC0DE0010u  /* CPU1 -> CPU0: secondary booted */

#define SHARED_MAGIC          0xA5A50000u
#define SHARED_WORDS          16

#endif
