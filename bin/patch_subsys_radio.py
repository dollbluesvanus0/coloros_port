#!/usr/bin/env python3
"""Disable mismatched ISubsysRadio AIDL proxy transactions in oplus-subsystem-service.jar.

When porting a newer ColorOS system_ext onto an older vendor/odm (for example,
ColorOS 17 on Realme GT 2 Pro / RMX3300/RMX3301 with ODM subsys_radio V4),
transaction IDs in ISubsysRadio shift starting at TXN 20.  That causes harmless
Java calls such as getRadioLinkInfo (TXN 134, hardcoded reportType=0) to execute
setUimPowerStatus(0) -> setUimPowerDown on subsys_daemon, dropping the SIM card
on screen lock/unlock.

This script extracts the actual BpSubsysRadio transaction table from the base
ODM vendor.oplus.hardware.subsys_radio-V*-ndk*.so and neuters only the
mismatched void proxy methods (plus RadioProxy restart-loop timers and
getRadioLinkInfo), leaving matching TXNs intact.  It is a safe no-op when the
jar/library is absent, symbols are unavailable, or all TXNs match.
"""
from __future__ import annotations

import argparse
import hashlib
import os
from pathlib import Path
import re
import struct
import sys
import zipfile
import zlib

OP_LEN = [1] * 256
for _op in (
    0x02, 0x05, 0x08, 0x13, 0x15, 0x16, 0x19, 0x1A, 0x1C, 0x1F, 0x20, 0x22, 0x23, 0x29,
    0x2D, 0x2E, 0x2F, 0x30, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x3A,
    0x3B, 0x3C, 0x3D,
    0x44, 0x45, 0x46, 0x47, 0x48, 0x49, 0x4A, 0x4B, 0x4C, 0x4D, 0x4E, 0x4F, 0x50, 0x51,
    0x52, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59, 0x5A, 0x5B, 0x5C, 0x5D, 0x5E, 0x5F,
    0x60, 0x61, 0x62, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68, 0x69, 0x6A, 0x6B, 0x6C, 0x6D,
    0x90, 0x91, 0x92, 0x93, 0x94, 0x95, 0x96, 0x97, 0x98, 0x99, 0x9A, 0x9B, 0x9C, 0x9D,
    0x9E, 0x9F, 0xA0, 0xA1, 0xA2, 0xA3, 0xA4, 0xA5, 0xA6, 0xA7, 0xA8, 0xA9, 0xAA, 0xAB,
    0xAC, 0xAD, 0xAE, 0xAF,
    0xD0, 0xD1, 0xD2, 0xD3, 0xD4, 0xD5, 0xD6, 0xD7, 0xD8, 0xD9, 0xDA, 0xDB, 0xDC, 0xDD,
    0xDE, 0xDF, 0xE0, 0xE1, 0xE2,
):
    OP_LEN[_op] = 2
for _op in (
    0x03, 0x06, 0x09, 0x14, 0x17, 0x1B, 0x24, 0x25, 0x26, 0x2A, 0x2B, 0x2C,
    0x6E, 0x6F, 0x70, 0x71, 0x72, 0x74, 0x75, 0x76, 0x77, 0x78,
):
    OP_LEN[_op] = 3
for _op in (0xFA, 0xFB):
    OP_LEN[_op] = 4
OP_LEN[0x18] = 5

PROXY_CLASS = 'Lvendor/oplus/hardware/subsys_interface/subsys_radio/ISubsysRadio$Stub$Proxy;'
RADIO_PROXY_CLASS = 'Lcom/oplus/radio/RadioProxy;'
SKIP_PROXY_METHODS = {'asBinder', 'getInterfaceDescriptor', 'getInterfaceHash', 'getInterfaceVersion'}
RADIO_PROXY_TARGETS = {
    'startAPIDetection()V',
    'startChannelMonitoring()V',
    'getRadioLinkInfo(I,Landroid/os/Message;)V',
}
RETURN_VOID = 0x000E


def read_uleb128(data: bytes | bytearray, off: int) -> tuple[int, int]:
    res = 0
    shift = 0
    while True:
        b = data[off]
        off += 1
        res |= (b & 0x7F) << shift
        if (b & 0x80) == 0:
            return res, off
        shift += 7


class Elf64:
    """Minimal ELF64 reader for extracting AArch64 BpSubsysRadio txn IDs."""

    def __init__(self, path: Path) -> None:
        self.data = path.read_bytes()
        if len(self.data) < 64 or self.data[:4] != b'\x7fELF' or self.data[4] != 2 or self.data[5] != 1:
            raise ValueError(f'Not a little-endian ELF64 file: {path}')
        (
            _e_type, self.e_machine, _e_version, _e_entry, _e_phoff, e_shoff,
            _e_flags, _e_ehsize, _e_phentsize, _e_phnum, e_shentsize, e_shnum, e_shstrndx,
        ) = struct.unpack_from('<HHIQQQIHHHHHH', self.data, 16)
        self.sections = []
        sh_str_off = struct.unpack_from('<Q', self.data, e_shoff + e_shstrndx * e_shentsize + 24)[0]
        for i in range(e_shnum):
            o = e_shoff + i * e_shentsize
            sh_name, sh_type, _sh_flags, sh_addr, sh_offset, sh_size, sh_link, _sh_info, _align, sh_entsize = (
                struct.unpack_from('<IIQQQQIIQQ', self.data, o)
            )
            self.sections.append((self._cstr(sh_str_off + sh_name), sh_type, sh_addr, sh_offset, sh_size, sh_link, sh_entsize))

    def _cstr(self, off: int) -> str:
        end = self.data.index(b'\x00', off)
        return self.data[off:end].decode('utf-8', 'replace')

    def vaddr_to_off(self, vaddr: int) -> int | None:
        for _name, sh_type, sh_addr, sh_offset, sh_size, _sh_link, _sh_entsize in self.sections:
            if sh_addr and sh_addr <= vaddr < sh_addr + sh_size and sh_type != 8:
                return sh_offset + (vaddr - sh_addr)
        return None

    def get_symbols(self) -> list[tuple[str, int, int, int]]:
        syms = []
        for _name, sh_type, _sh_addr, sh_offset, sh_size, sh_link, sh_entsize in self.sections:
            if sh_type in (2, 11) and sh_entsize:
                str_off = self.sections[sh_link][3]
                for i in range(sh_size // sh_entsize):
                    so = sh_offset + i * sh_entsize
                    st_name, st_info, _st_other, _st_shndx, st_value, st_size = struct.unpack_from('<IBBHQQ', self.data, so)
                    if st_name == 0 or st_value == 0:
                        continue
                    syms.append((self._cstr(str_off + st_name), st_value, st_size, st_info & 0xF))
        return syms

    def get_transact_plt_addrs(self) -> set[int]:
        dyn_syms: list[str] = []
        for _name, sh_type, _sh_addr, sh_offset, sh_size, sh_link, sh_entsize in self.sections:
            if sh_type == 11 and sh_entsize:
                dyn_str_off = self.sections[sh_link][3]
                for i in range(sh_size // sh_entsize):
                    st_name = struct.unpack_from('<I', self.data, sh_offset + i * sh_entsize)[0]
                    dyn_syms.append(self._cstr(dyn_str_off + st_name) if st_name else '')
        got_targets: set[int] = set()
        for name, sh_type, _sh_addr, sh_offset, sh_size, _sh_link, sh_entsize in self.sections:
            if name in ('.rela.plt', '.rela.dyn') and sh_type == 4 and sh_entsize:
                for i in range(sh_size // sh_entsize):
                    r_offset, r_info, _r_addend = struct.unpack_from('<QQq', self.data, sh_offset + i * sh_entsize)
                    sym_idx = r_info >> 32
                    if sym_idx < len(dyn_syms) and 'AIBinder_transact' in dyn_syms[sym_idx]:
                        got_targets.add(r_offset)
        plt_addrs: set[int] = set()
        for name, _sh_type, sh_addr, sh_offset, sh_size, _sh_link, _sh_entsize in self.sections:
            if name == '.plt':
                for off in range(0, sh_size - 12, 4):
                    pc = sh_addr + off
                    i0, i1, _i2 = struct.unpack_from('<III', self.data, sh_offset + off)
                    if (i0 & 0x9F000000) == 0x90000000 and (i0 & 0x1F) == 16:
                        immlo = (i0 >> 29) & 3
                        immhi = (i0 >> 5) & 0x7FFFF
                        imm = (immhi << 2) | immlo
                        if imm & (1 << 20):
                            imm -= 1 << 21
                        page = (pc & ~0xFFF) + (imm << 12)
                        if (i1 & 0xFFC003FF) == 0xF9400211:
                            imm12 = ((i1 >> 10) & 0xFFF) << 3
                            if (page + imm12) in got_targets:
                                plt_addrs.add(pc)
        return plt_addrs


def demangle_method(sym: str) -> str:
    m = re.search(r'(\d+)(Bp[A-Za-z0-9_]+)(\d+)([A-Za-z0-9_]+)', sym)
    if not m:
        return sym
    l1 = int(m.group(1))
    rest = sym[m.start(1) + len(m.group(1)):]
    cls = rest[:l1]
    rest = rest[l1:]
    m2 = re.match(r'(\d+)', rest)
    if not m2:
        return sym
    l2 = int(m2.group(1))
    meth = rest[len(m2.group(1)):len(m2.group(1)) + l2]
    return f'{cls}::{meth}'


def decode_mov_imm(insn: int):
    if (insn & 0x7F800000) == 0x52800000 and (insn & 0x80000000) == 0:
        hw = (insn >> 21) & 3
        return ('movz', insn & 0x1F, ((insn >> 5) & 0xFFFF) << (hw * 16))
    if (insn & 0x7F800000) == 0x72800000 and (insn & 0x80000000) == 0:
        hw = (insn >> 21) & 3
        return ('movk', insn & 0x1F, ((insn >> 5) & 0xFFFF) << (hw * 16), hw * 16)
    if (insn & 0xFF800000) == 0xD2800000:
        hw = (insn >> 21) & 3
        return ('movz', insn & 0x1F, ((insn >> 5) & 0xFFFF) << (hw * 16))
    if (insn & 0xFFC003E0) == 0x320003E0:
        n_bit = (insn >> 22) & 1
        immr = (insn >> 16) & 0x3F
        imms = (insn >> 10) & 0x3F
        len_s = ((n_bit << 6) | (~imms & 0x3F)).bit_length() - 1
        if len_s >= 1:
            esize = 1 << len_s
            levels = esize - 1
            s = imms & levels
            r = immr & levels
            welem = (1 << (s + 1)) - 1
            welem = ((welem >> r) | (welem << (esize - r))) & ((1 << esize) - 1)
            val = 0
            for sh in range(0, 32, esize):
                val |= welem << sh
            return ('movz', insn & 0x1F, val & 0xFFFFFFFF)
    if (insn & 0xFFE0FFE0) == 0x2A0003E0:
        return ('movr', insn & 0x1F, (insn >> 16) & 0x1F)
    return None


def extract_odm_subsys_radio_txns(so_path: Path) -> dict[int, str]:
    elf = Elf64(so_path)
    if elf.e_machine != 183:  # EM_AARCH64
        return {}
    plt_addrs = elf.get_transact_plt_addrs()
    if not plt_addrs:
        return {}
    txn_map: dict[int, str] = {}
    for sname, vaddr, size, stype in elf.get_symbols():
        if 'BpSubsysRadio' not in sname or size == 0 or stype != 2:
            continue
        pretty = demangle_method(sname)
        if not pretty.startswith('BpSubsysRadio::'):
            continue
        method = pretty.split('::', 1)[1]
        off = elf.vaddr_to_off(vaddr)
        if off is None:
            continue
        regs: dict[int, int] = {}
        for k in range(0, size, 4):
            pc = vaddr + k
            insn = struct.unpack_from('<I', elf.data, off + k)[0]
            decoded = decode_mov_imm(insn)
            if decoded:
                if decoded[0] == 'movz':
                    regs[decoded[1]] = decoded[2]
                elif decoded[0] == 'movk':
                    sh = decoded[3]
                    regs[decoded[1]] = (regs.get(decoded[1], 0) & ~(0xFFFF << sh)) | decoded[2]
                elif decoded[0] == 'movr':
                    if decoded[2] == 31:
                        regs[decoded[1]] = 0
                    elif decoded[2] in regs:
                        regs[decoded[1]] = regs[decoded[2]]
                    else:
                        regs.pop(decoded[1], None)
            if (insn & 0xFC000000) == 0x94000000:
                imm26 = insn & 0x3FFFFFF
                if imm26 & (1 << 25):
                    imm26 -= 1 << 26
                if pc + (imm26 << 2) in plt_addrs:
                    tid = regs.get(1)
                    if tid is not None:
                        txn_map[tid] = method
                    break
    return txn_map


class Dex:
    def __init__(self, data: bytes) -> None:
        self.d = data
        self.string_ids_size, self.string_ids_off = struct.unpack_from('<II', data, 0x38)
        self.type_ids_size, self.type_ids_off = struct.unpack_from('<II', data, 0x40)
        self.proto_ids_size, self.proto_ids_off = struct.unpack_from('<II', data, 0x48)
        self.method_ids_size, self.method_ids_off = struct.unpack_from('<II', data, 0x58)
        self.class_defs_size, self.class_defs_off = struct.unpack_from('<II', data, 0x60)
        self._strs: dict[int, str | None] = {}

    def get_str(self, idx: int) -> str | None:
        if idx == 0xFFFFFFFF:
            return None
        if idx not in self._strs:
            off = struct.unpack_from('<I', self.d, self.string_ids_off + idx * 4)[0]
            _, off = read_uleb128(self.d, off)
            end = self.d.index(b'\x00', off)
            self._strs[idx] = self.d[off:end].decode('utf-8', errors='replace')
        return self._strs[idx]

    def get_type(self, idx: int) -> str | None:
        if idx == 0xFFFFFFFF:
            return None
        return self.get_str(struct.unpack_from('<I', self.d, self.type_ids_off + idx * 4)[0])

    def get_proto(self, idx: int) -> str:
        _shorty, ret_idx, params_off = struct.unpack_from('<III', self.d, self.proto_ids_off + idx * 12)
        params = []
        if params_off:
            sz = struct.unpack_from('<I', self.d, params_off)[0]
            for i in range(sz):
                tidx = struct.unpack_from('<H', self.d, params_off + 4 + i * 2)[0]
                params.append(self.get_type(tidx) or '')
        return f"({','.join(params)}){self.get_type(ret_idx)}"

    def get_method(self, idx: int) -> str:
        cidx, pidx, nidx = struct.unpack_from('<HHI', self.d, self.method_ids_off + idx * 8)
        return f'{self.get_type(cidx)}->{self.get_str(nidx)}{self.get_proto(pidx)}'

    def iter_class_methods(self, target_cls: str):
        for i in range(self.class_defs_size):
            off = self.class_defs_off + i * 32
            cidx, _acc, _sup, _intf, _src, _ann, data_off, _sval = struct.unpack_from('<IIIIIIII', self.d, off)
            if self.get_type(cidx) != target_cls or data_off == 0:
                continue
            p = data_off
            sf_sz, p = read_uleb128(self.d, p)
            if_sz, p = read_uleb128(self.d, p)
            dm_sz, p = read_uleb128(self.d, p)
            vm_sz, p = read_uleb128(self.d, p)
            for sz in (sf_sz, if_sz):
                for _ in range(sz):
                    _, p = read_uleb128(self.d, p)
                    _, p = read_uleb128(self.d, p)
            for kind, sz in (('D', dm_sz), ('V', vm_sz)):
                midx = 0
                for _ in range(sz):
                    diff, p = read_uleb128(self.d, p)
                    _macc, p = read_uleb128(self.d, p)
                    code_off, p = read_uleb128(self.d, p)
                    midx += diff
                    yield kind, self.get_method(midx).split('->', 1)[1], code_off
            return


def walk_insns_and_tries(dex_buf: bytes | bytearray, code_off: int) -> None:
    _regs, _ins, _outs, tries, _dbg, insns_sz = struct.unpack_from('<HHHHII', dex_buf, code_off)
    u16 = struct.unpack_from(f'<{insns_sz}H', dex_buf, code_off + 16)
    boundaries: set[int] = set()
    i = 0
    while i < insns_sz:
        boundaries.add(i)
        w = u16[i]
        op = w & 0xFF
        if op == 0x00 and w in (0x0100, 0x0200, 0x0300):
            if w == 0x0100:
                ln = u16[i + 1] * 2 + 4
            elif w == 0x0200:
                ln = u16[i + 1] * 4 + 2
            else:
                ew = u16[i + 1]
                sz = u16[i + 2] | (u16[i + 3] << 16)
                ln = (sz * ew + 1) // 2 + 4
        else:
            ln = OP_LEN[op]
        if i + ln > insns_sz:
            raise ValueError(f'Instruction overrun at 0x{code_off:x} pc={i} ln={ln} sz={insns_sz}')
        i += ln
    boundaries.add(insns_sz)
    if tries > 0:
        tries_off = code_off + 16 + insns_sz * 2 + (2 if insns_sz % 2 == 1 else 0)
        for t in range(tries):
            start_addr, insn_count, _handler_off = struct.unpack_from('<IHH', dex_buf, tries_off + t * 8)
            if start_addr not in boundaries or (start_addr + insn_count) not in boundaries:
                raise ValueError(f'Invalid try_item bounds at 0x{code_off:x}: {start_addr}+{insn_count}')


def get_transact_txn(dex: Dex, code_off: int) -> int | None:
    _regs, _ins, _outs, _tries, _dbg, insns_sz = struct.unpack_from('<HHHHII', dex.d, code_off)
    u16 = struct.unpack_from(f'<{insns_sz}H', dex.d, code_off + 16)
    i = 0
    last_const: dict[int, int] = {}
    txn = None
    while i < insns_sz:
        w = u16[i]
        op = w & 0xFF
        if op == 0x00 and w in (0x0100, 0x0200, 0x0300):
            if w == 0x0100:
                i += u16[i + 1] * 2 + 4
            elif w == 0x0200:
                i += u16[i + 1] * 4 + 2
            else:
                i += ((u16[i + 2] | (u16[i + 3] << 16)) * u16[i + 1] + 1) // 2 + 4
            continue
        if op == 0x12:
            val = (w >> 12) & 0xF
            if val >= 8:
                val -= 16
            last_const[(w >> 8) & 0xF] = val
        elif op == 0x13:
            last_const[(w >> 8) & 0xFF] = struct.unpack('<h', struct.pack('<H', u16[i + 1]))[0]
        elif op == 0x14:
            last_const[(w >> 8) & 0xFF] = struct.unpack('<i', struct.pack('<HH', u16[i + 1], u16[i + 2]))[0]
        elif op == 0x72 and 'IBinder;->transact(' in dex.get_method(u16[i + 1]):
            r_code = (u16[i + 2] >> 4) & 0xF
            txn = last_const.get(r_code)
        i += OP_LEN[op]
    return txn


def patch_method_return_void(dex_buf: bytearray, code_off: int) -> bool:
    """Replace the first Dalvik instruction with return-void + nop padding."""
    _regs, _ins, _outs, _tries, _dbg, insns_sz = struct.unpack_from('<HHHHII', dex_buf, code_off)
    if insns_sz < 1:
        raise ValueError(f'Empty method body at 0x{code_off:x}')
    first_word = struct.unpack_from('<H', dex_buf, code_off + 16)[0]
    if first_word == RETURN_VOID:
        return False
    op0 = first_word & 0xFF
    ln = OP_LEN[op0]
    if op0 == 0x00 and first_word in (0x0100, 0x0200, 0x0300):
        raise ValueError(f'Unexpected payload opcode at pc=0 in 0x{code_off:x}')
    if ln > insns_sz:
        raise ValueError(f'First instruction exceeds method length at 0x{code_off:x}')
    struct.pack_into(f'<{ln}H', dex_buf, code_off + 16, RETURN_VOID, *([0x0000] * (ln - 1)))
    walk_insns_and_tries(dex_buf, code_off)
    return True


def update_dex_checksums(dex_buf: bytearray) -> None:
    dex_buf[12:32] = hashlib.sha1(dex_buf[32:]).digest()
    checksum = zlib.adler32(dex_buf[12:]) & 0xFFFFFFFF
    struct.pack_into('<I', dex_buf, 8, checksum)


def patch_dex_bytes(orig_dex: bytes, odm_txns: dict[int, str]) -> tuple[bytes, int, int]:
    """Return (patched_dex, matched_count, newly_patched_count)."""
    if not orig_dex.startswith(b'dex\n') or len(orig_dex) < 0x70:
        raise ValueError('Invalid DEX header')
    dex = Dex(orig_dex)
    patched = bytearray(orig_dex)
    matched = 0
    mismatched_offs: list[int] = []
    already_stubbed = 0

    for kind, sig, code_off in dex.iter_class_methods(PROXY_CLASS):
        name = sig.split('(', 1)[0]
        if kind == 'D' or name in SKIP_PROXY_METHODS or code_off == 0:
            continue
        if not sig.endswith(')V'):
            continue
        first_word = struct.unpack_from('<H', orig_dex, code_off + 16)[0]
        if first_word == RETURN_VOID:
            already_stubbed += 1
            continue
        txn = get_transact_txn(dex, code_off)
        if txn is None:
            continue
        if odm_txns.get(txn) == name:
            matched += 1
        else:
            mismatched_offs.append(code_off)

    if not mismatched_offs:
        return orig_dex, matched, 0

    changed = 0
    for code_off in mismatched_offs:
        if patch_method_return_void(patched, code_off):
            changed += 1

    # Also stop RadioProxy restart-loop timers and avoid dangling getRadioLinkInfo requests.
    for _kind, sig, code_off in dex.iter_class_methods(RADIO_PROXY_CLASS):
        if sig in RADIO_PROXY_TARGETS and code_off:
            if patch_method_return_void(patched, code_off):
                changed += 1

    if changed > 0:
        update_dex_checksums(patched)
    return bytes(patched), matched, changed


def write_aligned_jar(jar_path: Path, entries: list[tuple[zipfile.ZipInfo, bytes]], new_dex: bytes) -> None:
    tmp_path = jar_path.with_suffix(jar_path.suffix + '.tmp')
    try:
        with zipfile.ZipFile(tmp_path, 'w') as zout:
            for zi, data in entries:
                new_zi = zipfile.ZipInfo(zi.filename, date_time=zi.date_time)
                new_zi.compress_type = zi.compress_type
                new_zi.create_system = zi.create_system
                new_zi.external_attr = zi.external_attr
                new_zi.flag_bits = zi.flag_bits & ~0x08
                if zi.filename == 'classes.dex':
                    new_zi.compress_type = zipfile.ZIP_STORED
                    cur_pos = zout.fp.tell()
                    hdr_len = 30 + len(new_zi.filename.encode('utf-8'))
                    pad = (4 - ((cur_pos + hdr_len) % 4)) % 4
                    new_zi.extra = b'\x00' * pad
                    zout.writestr(new_zi, new_dex)
                else:
                    zout.writestr(new_zi, data)
        os.chmod(tmp_path, 0o644)
        tmp_path.replace(jar_path)
    finally:
        if tmp_path.exists():
            tmp_path.unlink(missing_ok=True)


def remove_stale_oat(images_dir: Path) -> list[Path]:
    removed: list[Path] = []
    for abi in ('arm64', 'arm'):
        oat_dir = images_dir / 'system_ext' / 'framework' / 'oat' / abi
        for ext in ('odex', 'vdex', 'art'):
            candidate = oat_dir / f'oplus-subsystem-service.{ext}'
            if candidate.exists() or candidate.is_symlink():
                candidate.unlink()
                removed.append(candidate)
    return removed


def find_subsys_radio_so(images_dir: Path) -> Path | None:
    lib_dir = images_dir / 'odm' / 'lib64'
    if not lib_dir.is_dir():
        return None
    candidates = []
    for path in lib_dir.glob('vendor.oplus.hardware.subsys_radio-V*-ndk*.so'):
        m = re.search(r'-V(\d+)-ndk', path.name)
        if m:
            candidates.append((int(m.group(1)), path.name, path))
    if not candidates:
        return None
    candidates.sort(key=lambda item: (item[0], item[1]), reverse=True)
    return candidates[0][2]


def patch_images(images_dir: Path, jar_path: Path | None = None, so_path: Path | None = None) -> int:
    jar = jar_path or (images_dir / 'system_ext' / 'framework' / 'oplus-subsystem-service.jar')
    so = so_path or find_subsys_radio_so(images_dir)
    if not jar.is_file():
        print(f'SubsysRadio check skipped: {jar} not found')
        return 0
    if so is None or not so.is_file():
        print('SubsysRadio check skipped: ODM vendor.oplus.hardware.subsys_radio-V*-ndk*.so not found')
        return 0

    odm_txns = extract_odm_subsys_radio_txns(so)
    if not odm_txns:
        print(f'SubsysRadio check skipped: could not extract BpSubsysRadio txns from {so.name}')
        return 0

    with zipfile.ZipFile(jar, 'r') as zf:
        entries = [(zi, zf.read(zi.filename)) for zi in zf.infolist()]
        if 'classes.dex' not in zf.namelist():
            print(f'SubsysRadio check skipped: classes.dex missing in {jar}')
            return 0
        orig_dex = zf.read('classes.dex')

    new_dex, matched, changed = patch_dex_bytes(orig_dex, odm_txns)
    if changed == 0:
        print(f'SubsysRadio ABI OK or already patched ({so.name}, matched={matched}, odm_txns={len(odm_txns)})')
        return 0

    write_aligned_jar(jar, entries, new_dex)
    removed = remove_stale_oat(images_dir)
    print(
        f'Patched {jar}: disabled {changed} methods against {so.name} '
        f'(matched={matched}, odm_txns={len(odm_txns)}, removed_oat={len(removed)})'
    )
    return changed


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('images', type=Path, help='Path to build/portrom/images directory')
    parser.add_argument('--jar', type=Path, default=None, help='Override path to oplus-subsystem-service.jar')
    parser.add_argument('--so', type=Path, default=None, help='Override path to ODM subsys_radio .so')
    args = parser.parse_args()
    try:
        patch_images(args.images, jar_path=args.jar, so_path=args.so)
    except (OSError, ValueError, struct.error, zipfile.BadZipFile) as exc:
        parser.exit(1, f'SubsysRadio patch failed: {exc}\n')


if __name__ == '__main__':
    main()
