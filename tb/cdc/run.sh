#!/bin/bash
# The turbo build's clock crossing (tb_cdc.sv): the AP68040's test programs
# through a4k_a3640 + a4k_lb_cdc, the CPU's clock changing and stopping at
# random.  Usage: run.sh [program ...]  (default: the programs that need
# only memory and the mailbox).  JOBS=<n>, WORK=<dir> (object tree),
# VASM=<vasmm68k_mot>.
set -e
cd "$(dirname "$0")"
R=$(cd ../.. && pwd)
A=$R/rtl/AP68040
WORK=${WORK:-$R/tb/cdc/obj}
JOBS=${JOBS:-4}
PROGS=${*:-"smoke t_nx8k t_integer t_exceptions t_mmu t_cache t_atcprobe t_bitfield_cache t_bitfield_mmu t_movem_restart t_fpu t_fpu_frames t_fpu_resume t_fscale_int0 t_btb t_stld t_cbsplit t_cmodes t_loops t_early t_cache2 t_dedis t_ptestu t_fmovecr_ea t_fpiar_cc t_icself audit_cas2_0 audit_cas2_1 audit_cas2_cache_0 audit_cas2_cache_1 audit_bf3_0 audit_bf3_1 audit_bf5_0 audit_bf5_1 audit_negx_0 audit_negx_1 audit_roxl_0 audit_roxl_1 audit_push_0"}
(cd $A/tb && ./build_asm.sh $PROGS)
python3 $A/tools/ucode.py > /dev/null
RTL=$A/rtl
verilator --binary --timing -j 0 --build-jobs 0 -O3 -Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-UNUSEDSIGNAL \
	-Wno-PINCONNECTEMPTY -Wno-CASEINCOMPLETE -Wno-PINMISSING \
	--top-module tb_cdc --Mdir "$WORK" -o tb_cdc -I"$RTL" -I"$RTL/fpu" -I"$RTL/gen" \
	$RTL/ap68040_pkg.sv $RTL/gen/ap68040_upkg.sv $RTL/ap68040_alu.sv $RTL/ap68040_alu_slow.sv $RTL/ap68040_muldiv.sv \
	$RTL/ap68040_biu.sv $RTL/ap68040_ram.sv $RTL/ap68040_atc.sv $RTL/ap68040_dmu.sv $RTL/ap68040_predec.sv $RTL/ap68040_fetch.sv \
	$RTL/ap68040_decode.sv $RTL/ap68040_useq.sv $RTL/fpu/ap040_fpu.v $RTL/ap68040_fpif.sv $RTL/ap68040_backend.sv \
	$RTL/ap68040_snoop.sv $RTL/ap68040.sv \
	$R/rtl/a4000/a4k_a3640.sv $R/rtl/a4000/a4k_lb_cdc.sv tb_cdc.sv > "$WORK.log" 2>&1 || { tail -30 "$WORK.log"; exit 1; }
fail=0
for p in $PROGS; do
	for cfg in "+fixed=17.5 +nowaits" "+seed=1" "+seed=2" "+seed=3"; do
		echo "$p|$cfg"
	done
done | xargs -P "$JOBS" -I{} bash -c '
	p=${1%%|*}; c=${1#*|}
	r=$('"$WORK"'/tb_cdc +prog='"$A"'/tb/build/$p.hex $c +timeout=6000000 2>&1 | grep -E "^(PASS|FAIL)" | tail -1)
	printf "%-20s %-22s %s\n" "$p" "$c" "${r:-FAIL (no result)}"' _ {} | sort > "$WORK.results"
cat "$WORK.results"
if grep -q FAIL "$WORK.results"; then echo "SOME FAILED"; exit 1; else echo "ALL PASSED"; fi
