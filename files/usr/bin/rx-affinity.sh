#!/bin/sh
# BE800 routing performance: spread EDMA RX + TX-completion IRQs across all CPUs,
# enable XPS (per-core TX queues), turn on GSO, bump NAPI budget.
# The single-core NET_RX/TX softirq on CPU0 was the routing throughput wall.

# 1. Spread RX descriptor IRQs round-robin across the 4 cores
i=0
for irq in $(awk -F: '/edma_rxdesc/{gsub(/ /,"",$1);print $1}' /proc/interrupts); do
	printf '%x' $((1 << (i % 4))) > "/proc/irq/$irq/smp_affinity" 2>/dev/null
	i=$((i+1))
done

# 2. Spread TX completion IRQs round-robin across the 4 cores
i=0
for irq in $(awk -F: '/edma_txcmpl/{gsub(/ /,"",$1);print $1}' /proc/interrupts); do
	printf '%x' $((1 << (i % 4))) > "/proc/irq/$irq/smp_affinity" 2>/dev/null
	i=$((i+1))
done

# 3. XPS: map each TX queue to a CPU so transmit spreads across cores
for dev in wan lan1 lan2 lan3 lan4 lan5; do
	c=0
	for q in /sys/class/net/$dev/queues/tx-*; do
		[ -e "$q/xps_cpus" ] || continue
		printf '%x' $((1 << (c % 4))) > "$q/xps_cpus" 2>/dev/null
		c=$((c+1))
	done
done

# 4. Enable GSO on all ports (wan ships with it off)
for dev in wan lan1 lan2 lan3 lan4 lan5; do
	ethtool -K $dev gso on 2>/dev/null
done

# 5. NAPI budget
sysctl -qw net.core.netdev_budget=900 2>/dev/null

logger -t rx-affinity "applied EDMA RX/TX queue spread + XPS + GSO + NAPI tuning"
