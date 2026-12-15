// SPDX-License-Identifier: GPL-2.0-only
/*
 * Persistent Samsung sec_log ring buffer console for SM7325 targets.
 * Preserves kernel boot and panic logs across XBL/ABL warm/hard resets
 * via the bootloader-reserved sec_log=SIZE@PHYS buffer read by recovery.
 */

#define pr_fmt(fmt) KBUILD_MODNAME ": " fmt

#include <linux/console.h>
#include <linux/delay.h>
#include <linux/init.h>
#include <linux/io.h>
#include <linux/kernel.h>
#include <linux/kmsg_dump.h>
#include <linux/log2.h>
#include <linux/math.h>
#include <linux/spinlock.h>
#include <linux/string.h>
#include <linux/types.h>

#define SEC_LOG_MAGIC 0x4d474f4c /* "LOGM" */

struct sec_log_buf {
	u32 boot_cnt;
	u32 magic;
	u32 idx;
	u32 prev_idx;
	u8 buf[];
};

static struct sec_log_buf __iomem *s_log_buf;
static phys_addr_t sec_log_paddr;
static size_t sec_log_size;
static size_t sec_log_buf_size;
static DEFINE_RAW_SPINLOCK(sec_log_lock);

static int __init sec_log_setup(char *str)
{
	unsigned long long base;
	size_t size;

	if (!str || !*str)
		return 0;

	size = (size_t)memparse(str, &str);
	if (!size || !is_power_of_2(size) || *str != '@')
		return 0;

	if (kstrtoull(str + 1, 16, &base))
		return 0;

	if (size <= offsetof(struct sec_log_buf, buf))
		return 0;

	sec_log_paddr = (phys_addr_t)base;
	sec_log_size = size;
	sec_log_buf_size = size - offsetof(struct sec_log_buf, buf);

	return 0;
}
early_param("sec_log", sec_log_setup);

static void sec_log_buf_write_locked(const char *s, unsigned int count)
{
	unsigned int cur_idx, pos, first, rest;

	if (!s_log_buf || !count || !sec_log_buf_size)
		return;

	if (count > sec_log_buf_size) {
		s += count - sec_log_buf_size;
		count = sec_log_buf_size;
	}

	cur_idx = readl(&s_log_buf->idx);
	pos = cur_idx % sec_log_buf_size;
	first = min_t(unsigned int, count, sec_log_buf_size - pos);

	memcpy_toio(&s_log_buf->buf[pos], s, first);
	rest = count - first;
	if (rest)
		memcpy_toio(s_log_buf->buf, s + first, rest);

	wmb();
	writel(cur_idx + count, &s_log_buf->idx);
	wmb();
}

static bool sec_log_lock_acquire(unsigned long *flags)
{
	int tries;

	if (!oops_in_progress) {
		raw_spin_lock_irqsave(&sec_log_lock, *flags);
		return true;
	}

	for (tries = 0; tries < 1000; tries++) {
		if (raw_spin_trylock_irqsave(&sec_log_lock, *flags))
			return true;
		udelay(1);
	}

	return false;
}

static void sec_log_buf_write_console(struct console *con, const char *s,
				      unsigned int count)
{
	unsigned long flags;

	if (!sec_log_lock_acquire(&flags))
		return;

	sec_log_buf_write_locked(s, count);
	raw_spin_unlock_irqrestore(&sec_log_lock, flags);
}

static struct console sec_log_console = {
	.name = "sec_log_buf",
	.write = sec_log_buf_write_console,
	.flags = CON_PRINTBUFFER | CON_ENABLED | CON_ANYTIME,
	.index = -1,
};

static char sec_log_dump_line[512];

static void sec_log_kmsg_dump(struct kmsg_dumper *dumper,
			      struct kmsg_dump_detail *detail)
{
	static const char hdr[] = "\n---[ sec_log kmsg_dump ]---\n";
	struct kmsg_dump_iter iter;
	unsigned long flags;
	size_t len;

	if (!s_log_buf)
		return;

	if (!sec_log_lock_acquire(&flags))
		return;

	kmsg_dump_rewind(&iter);
	sec_log_buf_write_locked(hdr, sizeof(hdr) - 1);
	while (kmsg_dump_get_line(&iter, true, sec_log_dump_line,
				  sizeof(sec_log_dump_line), &len)) {
		if (len)
			sec_log_buf_write_locked(sec_log_dump_line, len);
	}

	raw_spin_unlock_irqrestore(&sec_log_lock, flags);
}

static struct kmsg_dumper sec_log_dumper = {
	.dump = sec_log_kmsg_dump,
	.max_reason = KMSG_DUMP_OOPS,
};

static int __init sec_log_buf_init(void)
{
	unsigned long flags;
	u32 prev;

	if (!sec_log_paddr || !sec_log_size)
		return 0;

	s_log_buf = ioremap_wc(sec_log_paddr, sec_log_size);
	if (!s_log_buf) {
		pr_err("failed to ioremap sec_log %pa (size %zu)\n",
		       &sec_log_paddr, sec_log_size);
		return -ENOMEM;
	}

	raw_spin_lock_irqsave(&sec_log_lock, flags);
	if (readl(&s_log_buf->magic) != SEC_LOG_MAGIC) {
		writel(SEC_LOG_MAGIC, &s_log_buf->magic);
		writel(0, &s_log_buf->idx);
		writel(0, &s_log_buf->prev_idx);
	} else {
		prev = readl(&s_log_buf->idx);
		writel(prev, &s_log_buf->prev_idx);
	}
	wmb();
	raw_spin_unlock_irqrestore(&sec_log_lock, flags);

	pr_info("mapped %pa size %zu (idx=%u)\n",
		&sec_log_paddr, sec_log_size, readl(&s_log_buf->idx));

	kmsg_dump_register(&sec_log_dumper);
	register_console(&sec_log_console);

	return 0;
}
core_initcall(sec_log_buf_init);
