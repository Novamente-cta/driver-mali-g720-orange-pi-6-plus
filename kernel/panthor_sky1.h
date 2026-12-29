/* SPDX-License-Identifier: GPL-2.0 or MIT */
/* CIX Sky1 (CD8180 / P1) integration of the Mali-G720 */

#ifndef __PANTHOR_SKY1_H__
#define __PANTHOR_SKY1_H__

#include <linux/types.h>

/* Keep in sync with PACKAGE_VERSION in dkms.conf */
#define PANTHOR_SKY1_VERSION		"1.0.0"

struct drm_minor;
struct panthor_device;

bool panthor_is_sky1(struct panthor_device *ptdev);

/* Power and memory setup */
void panthor_sky1_power_latency_set(struct panthor_device *ptdev);
void panthor_sky1_sysc_alloc_set(struct panthor_device *ptdev);
bool panthor_sky1_l2_cache_enabled(struct panthor_device *ptdev);
bool panthor_sky1_opp_is_usable(unsigned long freq);

/* Recovery */
int panthor_sky1_reset_pulse(struct panthor_device *ptdev);
bool panthor_sky1_can_hard_reset(struct panthor_device *ptdev);
bool panthor_sky1_hard_reset(struct panthor_device *ptdev);
bool panthor_sky1_take_test_hard_reset(struct panthor_device *ptdev);
void panthor_sky1_dump_state(struct panthor_device *ptdev);

#ifdef CONFIG_DEBUG_FS
void panthor_sky1_debugfs_init(struct drm_minor *minor);
#endif

#endif /* __PANTHOR_SKY1_H__ */
