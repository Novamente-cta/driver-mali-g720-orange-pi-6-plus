// SPDX-License-Identifier: GPL-2.0 or MIT
/*
 * CIX Sky1 (CD8180 / P1) integration of the Mali-G720.
 *
 * Everything the SoC needs on top of the generic driver lives here: the
 * latency of the power domain controllers, the system cache policy, the
 * performance levels the firmware exposes and the reset line used to recover
 * a GPU that no longer answers.
 */

#include <linux/acpi.h>
#include <linux/debugfs.h>
#include <linux/delay.h>
#include <linux/fs.h>
#include <linux/io.h>
#include <linux/mm.h>
#include <linux/module.h>
#include <linux/of.h>
#include <linux/reset.h>
#include <linux/string.h>
#include <linux/uaccess.h>
#include <linux/units.h>

#include <drm/drm_debugfs.h>
#include <drm/drm_drv.h>
#include <drm/drm_file.h>
#include <drm/drm_print.h>

#include "panthor_device.h"
#include "panthor_gpu.h"
#include "panthor_hw.h"
#include "panthor_mmu.h"
#include "panthor_regs.h"
#include "panthor_sched.h"
#include "panthor_sky1.h"

/* GPU RCSU (reset and clock control) block */
#define SKY1_RCSU_PGCTRL			0x218
#define   SKY1_RCSU_QCHANNEL_CLOCK_GATE		BIT(0)

/*
 * Value the vendor driver programs before every soft reset: all the PDC power
 * argument fields at their maximum, the safest latency for a power transition.
 */
#define SKY1_PDC_LATENCY_MAX			0xffffff

/* SYSC_ALLOC policy 2 (never allocate), for reads and writes of 4 sources. */
#define SKY1_SYSC_NEVER_ALLOC			0x22222222
#define SKY1_SYSC_ALLOC_COUNT			8

MODULE_VERSION(PANTHOR_SKY1_VERSION);

static uint pdc_latency = SKY1_PDC_LATENCY_MAX;
module_param_named(sky1_pdc_latency, pdc_latency, uint, 0644);
MODULE_PARM_DESC(sky1_pdc_latency,
		 "Sky1: PWR_OVERRIDE1 value, applied on the next GPU reset (default: 0xffffff)");

static bool l2_cache = true;
module_param_named(sky1_l2_cache, l2_cache, bool, 0644);
MODULE_PARM_DESC(sky1_l2_cache,
		 "Sky1: let the GPU cache memory in its L2; read when an address space is created (default: on)");

static bool hard_reset = true;
module_param_named(sky1_hard_reset, hard_reset, bool, 0644);
MODULE_PARM_DESC(sky1_hard_reset,
		 "Sky1: recover through the reset line when a soft reset is not enough (default: on)");

bool panthor_is_sky1(struct panthor_device *ptdev)
{
	struct device *dev = ptdev->base.dev;

	if (of_device_is_compatible(dev->of_node, "arm,mali-valhall"))
		return true;

	return acpi_dev_hid_uid_match(ACPI_COMPANION(dev), "CIXH5000", NULL);
}

/**
 * panthor_sky1_power_latency_set() - Program the power transition latency
 * @ptdev: Device.
 *
 * PWR_OVERRIDE1 holds the arguments the GPU hands to its power domain
 * controllers on every power transition. The reset value is zero, and shader
 * cores are powered on and off thousands of times per minute. The vendor
 * driver raises it before each soft reset, so do the same. The register is
 * locked again after each write, hence the key.
 */
void panthor_sky1_power_latency_set(struct panthor_device *ptdev)
{
	u32 val = READ_ONCE(pdc_latency);

	if (!panthor_is_sky1(ptdev))
		return;

	gpu_write(ptdev, GPU_PWR_KEY, GPU_PWR_KEY_UNLOCK);
	gpu_write(ptdev, GPU_PWR_OVERRIDE1, val);

	drm_info_once(&ptdev->base, "Sky1: PWR_OVERRIDE1 set to 0x%06x, reads back 0x%06x\n",
		      val, gpu_read(ptdev, GPU_PWR_OVERRIDE1));
}

/**
 * panthor_sky1_sysc_alloc_set() - Keep GPU accesses out of the system cache
 * @ptdev: Device.
 *
 * The display controllers can't see the system-level cache, so nothing the GPU
 * writes may be allocated there. This is what makes it safe to use the L2
 * cache of the GPU. Must be called before the L2 is powered on.
 */
void panthor_sky1_sysc_alloc_set(struct panthor_device *ptdev)
{
	if (!panthor_is_sky1(ptdev))
		return;

	for (u32 i = 0; i < SKY1_SYSC_ALLOC_COUNT; i++)
		gpu_write(ptdev, GPU_SYSC_ALLOC(i), SKY1_SYSC_NEVER_ALLOC);
}

/**
 * panthor_sky1_l2_cache_enabled() - Can GPU mappings be cached in the L2?
 * @ptdev: Device.
 */
bool panthor_sky1_l2_cache_enabled(struct panthor_device *ptdev)
{
	return panthor_is_sky1(ptdev) && READ_ONCE(l2_cache);
}

/**
 * panthor_sky1_opp_is_usable() - Is this performance level a plain frequency?
 * @freq: Frequency advertised by the firmware, in Hz.
 *
 * When the units digit of the level in MHz is not zero, it is a number of
 * shader cores and the driver is expected to power only that many: 72 means
 * 2 cores and 216 means 6. Panthor always uses all the cores, so those levels
 * don't describe a valid configuration.
 */
bool panthor_sky1_opp_is_usable(unsigned long freq)
{
	return (freq / HZ_PER_MHZ) % 10 == 0;
}

/**
 * panthor_sky1_reset_pulse() - Pulse the reset line of the GPU
 * @ptdev: Device.
 *
 * Accessing a GPU register while the line is asserted is a fatal bus error.
 * The caller must guarantee that nobody does.
 *
 * Return: 0 on success, a negative error code otherwise.
 */
int panthor_sky1_reset_pulse(struct panthor_device *ptdev)
{
	int ret;

	ret = reset_control_assert(ptdev->gpu_reset);
	if (ret)
		return ret;

	usleep_range(10, 20);

	ret = reset_control_deassert(ptdev->gpu_reset);
	if (ret)
		return ret;

	if (ptdev->sky1_rcsu_reg) {
		u32 pgctrl = readl(ptdev->sky1_rcsu_reg + SKY1_RCSU_PGCTRL);

		writel(pgctrl | SKY1_RCSU_QCHANNEL_CLOCK_GATE,
		       ptdev->sky1_rcsu_reg + SKY1_RCSU_PGCTRL);
	}

	return 0;
}

/**
 * panthor_sky1_can_hard_reset() - Is the reset line available for recovery?
 * @ptdev: Device.
 */
bool panthor_sky1_can_hard_reset(struct panthor_device *ptdev)
{
	return panthor_is_sky1(ptdev) && ptdev->gpu_reset && READ_ONCE(hard_reset);
}

/**
 * panthor_sky1_hard_reset() - Recover the GPU through its reset line
 * @ptdev: Device.
 *
 * Last resort when the GPU ignores a soft reset, or when the MCU doesn't boot
 * after one. To be called from the reset work only, after the scheduler, the
 * firmware and the MMU went through their pre-reset step. The caller finds out
 * if it worked by restarting the GPU.
 *
 * Every path that can touch a register is kept out for the duration:
 *  - the scheduler lock covers the doorbells;
 *  - the mmio_lock covers the timestamp query and, with the mappings torn
 *    down, the flush ID register that applications read directly;
 *  - the AS slots lock covers the MMU commands;
 *  - the JOB and MMU interrupts are already suspended, and the GPU one is
 *    suspended here.
 *
 * Return: true if the line was used.
 */
bool panthor_sky1_hard_reset(struct panthor_device *ptdev)
{
	int ret;

	if (!panthor_sky1_can_hard_reset(ptdev))
		return false;

	drm_warn(&ptdev->base, "Sky1: resetting the GPU through its reset line\n");

	panthor_sched_block_hw_access(ptdev);
	mutex_lock(&ptdev->pm.mmio_lock);
	unmap_mapping_range(ptdev->base.anon_inode->i_mapping,
			    DRM_PANTHOR_USER_MMIO_OFFSET, 0, 1);
	panthor_mmu_block_hw_access(ptdev);
	panthor_gpu_suspend_irq(ptdev);

	ret = panthor_sky1_reset_pulse(ptdev);
	if (ret)
		drm_err(&ptdev->base, "Sky1: the reset line failed: %d\n", ret);

	panthor_gpu_resume_irq(ptdev);
	panthor_hw_soft_reset(ptdev);

	panthor_mmu_unblock_hw_access(ptdev);
	mutex_unlock(&ptdev->pm.mmio_lock);
	panthor_sched_unblock_hw_access(ptdev);

	return true;
}

/**
 * panthor_sky1_dump_state() - Log the state of a GPU that is about to be reset
 * @ptdev: Device.
 */
void panthor_sky1_dump_state(struct panthor_device *ptdev)
{
	if (!panthor_is_sky1(ptdev))
		return;

	drm_err(&ptdev->base,
		"Sky1: GPU_STATUS=0x%08x GPU_FAULT=0x%08x MCU_STATUS=0x%x AS0_STATUS=0x%x PWR_OVERRIDE1=0x%06x\n",
		gpu_read(ptdev, GPU_STATUS), gpu_read(ptdev, GPU_FAULT_STATUS),
		gpu_read(ptdev, MCU_STATUS), gpu_read(ptdev, AS_STATUS(0)),
		gpu_read(ptdev, GPU_PWR_OVERRIDE1));
	drm_err(&ptdev->base,
		"Sky1: ready/transition L2=0x%llx/0x%llx tiler=0x%llx/0x%llx shader=0x%llx/0x%llx\n",
		gpu_read64(ptdev, L2_READY), gpu_read64(ptdev, L2_PWRTRANS),
		gpu_read64(ptdev, TILER_READY), gpu_read64(ptdev, TILER_PWRTRANS),
		gpu_read64(ptdev, SHADER_READY), gpu_read64(ptdev, SHADER_PWRTRANS));
}

/**
 * panthor_sky1_take_test_hard_reset() - Consume a pending reset line test
 * @ptdev: Device.
 *
 * Return: true if the reset in progress has to use the reset line even if the
 * soft reset succeeds.
 */
bool panthor_sky1_take_test_hard_reset(struct panthor_device *ptdev)
{
	return xchg(&ptdev->sky1_test_hard_reset, false);
}

#ifdef CONFIG_DEBUG_FS
static ssize_t reset_write(struct file *file, const char __user *ubuf,
			   size_t len, loff_t *ppos)
{
	struct panthor_device *ptdev = file->private_data;
	char buf[8] = {};
	int cookie;

	if (len >= sizeof(buf))
		return -EINVAL;
	if (copy_from_user(buf, ubuf, len))
		return -EFAULT;

	if (sysfs_streq(buf, "hard"))
		WRITE_ONCE(ptdev->sky1_test_hard_reset, true);
	else if (!sysfs_streq(buf, "soft"))
		return -EINVAL;

	if (!drm_dev_enter(&ptdev->base, &cookie))
		return -ENODEV;

	panthor_device_schedule_reset(ptdev);
	drm_dev_exit(cookie);

	return len;
}

static const struct file_operations reset_fops = {
	.owner = THIS_MODULE,
	.open = simple_open,
	.write = reset_write,
};

/**
 * panthor_sky1_debugfs_init() - Expose the reset test file
 * @minor: Minor.
 *
 * Writing "soft" or "hard" to sky1_reset schedules a GPU reset, which kills the
 * jobs in progress exactly as a real hang would.
 */
void panthor_sky1_debugfs_init(struct drm_minor *minor)
{
	struct panthor_device *ptdev = container_of(minor->dev, struct panthor_device, base);

	if (panthor_is_sky1(ptdev))
		debugfs_create_file("sky1_reset", 0200, minor->debugfs_root, ptdev, &reset_fops);
}
#endif
