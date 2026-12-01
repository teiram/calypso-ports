"""Python model of the Advantage as implemented in rtl/*.sv, for co-simulating the
genuine boot PROM and the genuine 8035 firmware against the disk controller.

  * Z80 (z80.py) running the 4 KB boot PROM, mapping registers, display RAM, RAM
  * the 8035 running the real 2 KB firmware (emu48.py); STRT T clears the
    prescaler as in T48 / the real MCS-48; T0 is the sector pulse latch of
    rtl/aux_8035.sv (set by the hole edge, cleared by the P2.2 strobe)
  * rtl/floppy_ctrl.sv + rtl/track_buf.sv: 2 ms holes, FBh at STREAM_START + 33
    bytes, IN 81/IN 80 WAITs with 32 us/byte pacing, rd_sec latched at IN 81,
    armed reads surviving the slot boundary, sticky drive select, whole-track
    fill latency, OUT 83/OUT 80 writes (written into the in-memory image)
  * the I/O decode and WAIT/watchdog of rtl/advantage_sys.sv

Time base: 1 tick = one Z80 T state = 250 ns (4 MHz). The 8035 machine cycle is
15 ticks (3.75 us). The disk image passed in is copied; files are never written.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from z80 import Z80
from emu48 import M48

T_PER_MS = 4000
SLOT = 20 * T_PER_MS
HOLE = 2 * T_PER_MS
IDX_START = 10 * T_PER_MS
BYTE = 128                      # 32 us
CELL = 16                       # 4 us bit cell
PULSE = 4                       # 1 us data pulse
SYNC_POS = 33
AUX_MCYCLE = 15
FRAME = 66_560                  # 16.64 ms video frame

BOOT = open(os.path.join(HERE, '..', '..', 'roms', 'boot_eprom.bin'), 'rb').read()
AROM = open(os.path.join(HERE, '..', '..', 'roms', 'kbd_eprom.bin'), 'rb').read()

# "Enter pressed at LOAD SYSTEM" (doc/disk_protocol_findings.md §4)
_DISPATCH = (0x95A, bytes([0xC3, 0xB6, 0x8B]), bytes([0xC3, 0x09, 0x8C]))   # jp 8bb6 -> jp 8c09
_KEYREAD = (0xA78, bytes([0xCD, 0x8B, 0x8A]), bytes([0x3E, 0x0D, 0xC9]))    # call 8a8b -> ld a,0dh; ret


def patch_enter(prom):
    p = bytearray(prom)
    for addr, orig, new in (_DISPATCH, _KEYREAD):
        if bytes(p[addr:addr + 3]) != orig:
            raise ValueError('unexpected bytes at 0x%X: %s' % (addr, bytes(p[addr:addr + 3]).hex()))
        p[addr:addr + 3] = new
    return bytes(p)


def rol(v):
    return ((v << 1) | (v >> 7)) & 0xFF


class Sys:
    def __init__(self, disk=None, disk2=None, boot=None, stream_start_us=1149.0, fill_ms=15.0,
                 t0_latch=True, parity=True, log=None):
        self.boot = boot if boot is not None else BOOT
        self.ram = bytearray(0x10000)
        self.vram = bytearray(0x5000)
        self.map = [0, 0, 0, 0]
        self.ctrl = 0x10
        self.start_scan = 0
        self.nmi_active = True
        self.disp_flag = False
        # drive 1 / drive 2 images (copies) and sidedness
        self.disks = [bytearray(d) if d is not None else None for d in (disk, disk2)]
        self.two_sided = [d is not None and len(d) >= 358400 for d in (disk, disk2)]

        # main RAM parity (port 6x): a byte never written since power-up has bad
        # parity; reading it with checking enabled latches the error (bit 0 low)
        self.parity = parity
        self.pvalid = bytearray(0x10000)
        self.par_en = False
        self.perr = False

        # floppy_ctrl
        self.SS = int(round(stream_start_us * T_PER_MS / 1000.0))
        self.FB0 = self.SS + SYNC_POS * BYTE
        self.FB1 = self.FB0 + BYTE
        self.trk = [0, 0]
        self.side = 0
        self.drv_sel = 0
        self.step_q = 0
        self.motor_t0 = None
        self.rd_flag = False
        self.rd_ptr = 34
        self.crc = 0
        self.rd_sec = 0
        self.sync_slot = None           # absolute slot whose FBh was latched
        self.wr_flag = False
        self.wr_st = 'PRE'
        self.wr_sec = 0
        self.wr_drv = 0
        self.wr_cnt = 0
        self.wr_crc = 0
        self.wr_any = False
        self.wr_next_t = 0
        self.wr_addr = None

        # track_buf
        self.FILL = int(fill_ms * T_PER_MS)
        self.buf_ltrk = [None, None]     # one track buffer per drive
        self.buf_ready_t = [0, 0]

        # 8035
        self.t0_latch = t0_latch
        self.t0_q = 0
        self.raw_prev = 0
        self.aux_running = True
        self.aux_t0 = 0
        self.aux_cycles = 0
        self.alive = False
        self.status2 = 0x0E
        self.mark = 1
        self.last_p2 = 0xFF
        self.prev_motors = False
        self.keys = set()               # pressed matrix positions (col, row)
        self.kbd_col = 0
        self.aux = M48(AROM)
        self._hook_aux()

        self.t = 0
        self._vframe = 0
        self.cpu = Z80(self.rd, self.wr, self.inp, self.out)
        self.cpu.PC = 0

        # observations
        self.log = [] if log is None else log
        self.seq = []                   # read sequences, OUT 82 .. IN 82
        self.cur = None
        self.commits = []               # (ms, ltrk, sec, complete, crc_ok, addr byte, drive)
        self.wd_hits = 0

    # ------------------------------------------------------------------ utils
    def ms(self):
        return self.t / T_PER_MS

    def ev(self, msg):
        self.log.append((self.ms(), msg))

    def page_of(self, a):
        m = self.map[a >> 14]
        return ((m >> 7) & 1) << 3 | (m & 7)

    # ------------------------------------------------------------------ 8035
    def _hook_aux(self):
        a = self.aux
        a.p2_pins = lambda l: (l & 0xEF) | ((self.ctrl & 1) << 4)
        a.p1_in = self._rows_n
        step = a.step

        def step_strt():
            op = a.rom[a.pc & 0x7FF]
            step()
            if op == 0x55 and a.cyc == 1:          # STRT T clears the prescaler
                a.prescale = 0

        def on_p2(v):
            prev = self.last_p2
            if (prev & 0x80) and not (v & 0x80):
                self.kbd_col = a.p1 & 0xF          # keyboard strobe latches the column
            if (prev & 4) and not (v & 4):
                self.mark = 1
                self.t0_q = 0
            if (prev & 8) and not (v & 8):
                self.mark = 0
            self.last_p2 = v

        def on_movx(addr, v, p2):
            self.status2 = v
            self.alive = True

        a.step = step_strt
        a.on_p2 = on_p2
        a.on_movx = on_movx

    def _rows_n(self):
        rows = 0xFF
        for c, r in self.keys:
            if c == self.kbd_col:
                rows &= ~(1 << r)
        return rows

    # PS/2 set 2 code -> matrix position (rtl/kbd_matrix.sv)
    KEYPOS = {0x16: (11, 5), 0x1E: (6, 0), 0x26: (7, 5), 0x25: (5, 0), 0x2E: (4, 0),
              0x36: (9, 6), 0x3D: (8, 6), 0x3E: (10, 6), 0x46: (9, 0), 0x45: (4, 5),
              0x5A: (2, 2), 0x29: (10, 7), 0x76: (3, 5)}

    def press(self, code, ms=80):
        """Hold a key (PS/2 set 2 code) for ms of simulated time."""
        pos = self.KEYPOS[code]
        self.keys.add(pos)
        end = self.t + int(ms * T_PER_MS)
        while self.t < end:
            self.step_cpu()
        self.keys.discard(pos)

    def _aux_reset(self):
        self.aux = M48(AROM)
        self._hook_aux()
        self.last_p2 = self.aux.p2
        self.aux_cycles = 0
        self.aux_t0 = self.t
        self.alive = False
        self.ev('aux core reset')

    def motors_on(self):
        return self.alive and not (self.aux.p2 & 2)

    def _t0_at(self, at):
        raw = self.hole_at(at)
        if not self.t0_latch:
            return raw
        if raw and not self.raw_prev:
            self.t0_q = 1
        self.raw_prev = raw
        return self.t0_q

    def _step_aux(self):
        at = self.aux_t0 + self.aux_cycles * AUX_MCYCLE
        self.aux.pin_t0 = self._t0_at(at)
        self.aux.pin_int = (self.ctrl >> 2) & 1
        self.aux.pin_t1 = (self.ctrl >> 1) & 1
        self.aux.step()
        self.aux_cycles += self.aux.cyc
        m = self.motors_on()
        if m != self.prev_motors:
            self.prev_motors = m
            if m:
                self.motor_t0 = at
                self.ev('motors on')
                self._buf_check()
            else:
                self.motor_t0 = None
                self.rd_flag = False
                self.rd_ptr = 34
                self.crc = 0
                self.sync_slot = None
                self.step_q = 0
                self._wr_end()
                self.ev('motors off')

    # ------------------------------------------------------------------ drive
    def drv(self):
        return 1 if self.drv_sel & 2 else 0

    @property
    def disk(self):
        return self.disks[self.drv()]

    def sel_mounted(self):
        return any(self.drv_sel & (1 << d) and self.disks[d] is not None for d in (0, 1))

    def side_eff(self, d=None):
        d = self.drv() if d is None else d
        return self.side if self.two_sided[d] else 0

    def ltrk(self, d=None):
        d = self.drv() if d is None else d
        # logical track: side 1 runs backwards, cylinder c = logical 69 - c (ED72h)
        return (69 - self.trk[d]) if self.side_eff(d) else self.trk[d]

    def hole_at(self, t):
        if self.motor_t0 is None or not self.sel_mounted() or not self.motors_on():
            return 0
        el = t - self.motor_t0
        sl = el % SLOT
        if sl < HOLE:
            return 1
        return 1 if (el // SLOT) % 10 == 9 and IDX_START <= sl < IDX_START + HOLE else 0

    def slot_abs(self):
        el = self.t - self.motor_t0
        return el // SLOT, el % SLOT

    def stream_state(self):
        """(streaming, pos, sec_idx)"""
        if self.motor_t0 is None:
            return False, 0, 0
        k, sl = self.slot_abs()
        if sl < self.SS:
            return False, 0, k % 10
        return True, min((sl - self.SS) // BYTE, 0x3FF), k % 10

    def serial_data(self):
        if self.motor_t0 is None:
            return False
        return bool(self.rd_flag and self.sel_mounted() and (self.t - self.motor_t0) % CELL < PULSE)

    def _drive_ctrl(self, v):
        self.ev('DRVCTL=%02X' % v)
        sel = (v & 3) if (v & 3) else self.drv_sel
        if v & 3:
            self.drv_sel = v & 3
        self.side = (v >> 6) & 1
        if (v & 0x10) and not self.step_q:
            i = 0 if sel & 1 else (1 if sel & 2 else None)
            if i is not None:
                if (v >> 5) & 1:
                    self.trk[i] = min(self.trk[i] + 1, 34)
                else:
                    self.trk[i] = max(self.trk[i] - 1, 0)
        self.step_q = (v >> 4) & 1
        self._buf_check()

    # ----------------------------------------------------------- track buffer
    def buf_ok_at(self, t):
        d = self.drv()
        return (self.motors_on() and self.sel_mounted() and self.buf_ltrk[d] == self.ltrk()
                and t >= self.buf_ready_t[d])

    def _buf_check(self):
        d = self.drv()
        if self.motors_on() and self.sel_mounted() and self.buf_ltrk[d] != self.ltrk():
            self.buf_ltrk[d] = self.ltrk()
            self.buf_ready_t[d] = self.t + self.FILL
            self.ev('fill drive %d ltrk=%d' % (d + 1, self.ltrk()))

    # ----------------------------------------------------------- slot events
    def read_in_flight(self):
        return self.rd_flag and 34 <= self.rd_ptr <= 547

    def _next_event(self):
        if self.motor_t0 is None:
            return None
        sl = self.slot_abs()[1]
        return min(((off - sl) % SLOT) or SLOT for off in (SLOT, self.SS, self.FB0))

    def _gap(self, t0, t1):
        """Slot boundary, stream start and FBh effects in (t0, t1]."""
        if self.motor_t0 is None or t1 <= t0:
            return
        el0 = t0 - self.motor_t0
        el1 = t1 - self.motor_t0
        if el1 <= 0:
            return
        for k in range(el0 // SLOT, el1 // SLOT + 1):
            wrap = k * SLOT
            if el0 < wrap <= el1:
                if self.cur is not None and self.read_in_flight():
                    self.cur['wraps'] += 1
                if not self.read_in_flight():
                    self.rd_flag = False
            if el0 < wrap + self.SS <= el1 and not self.read_in_flight():
                self.rd_ptr = 34
                self.crc = 0
            fb = wrap + self.FB0
            if el0 < fb <= el1 and self.rd_flag:
                if self.buf_ok_at(self.motor_t0 + fb):
                    self.sync_slot = k
                elif self.cur is not None:
                    self.cur['fb_miss'] += 1

    def advance(self, dt):
        end = self.t + dt
        while True:
            nt = end
            if self.aux_running:
                at = self.aux_t0 + self.aux_cycles * AUX_MCYCLE
                nt = min(nt, at)
            ev = self._next_event()
            if ev is not None:
                nt = min(nt, self.t + ev)
            nt = max(nt, self.t)
            self._gap(self.t, nt)
            self.t = nt
            if self.aux_running and self.aux_t0 + self.aux_cycles * AUX_MCYCLE <= self.t:
                self._step_aux()
                continue
            if self.t >= end:
                break
        f = self.t // FRAME
        if f != self._vframe:
            self._vframe = f
            self.disp_flag = True

    # ------------------------------------------------------------------- CPU
    def step_cpu(self):
        t0 = self.cpu.T
        self.cpu.step()
        self.advance(max(self.cpu.T - t0, 4))

    def run_until(self, pred, limit_ms=2000):
        end = self.t + int(limit_ms * T_PER_MS)
        while self.t < end:
            if pred(self):
                return True
            self.step_cpu()
        return pred(self)

    # ------------------------------------------------------------ memory bus
    def rd(self, a):
        a &= 0xFFFF
        if self.nmi_active:
            return self.boot[a & 0xFFF]
        pg = self.page_of(a)
        if pg < 4:
            ra = ((pg & 3) << 14) | (a & 0x3FFF)
            if self.par_en and not self.pvalid[ra]:
                self.perr = True
            return self.ram[ra]
        if pg == 8:
            return self.vram[a & 0x3FFF]
        if pg == 9:
            return self.vram[0x4000 | (a & 0xFFF)]
        if pg >= 12:
            return self.boot[a & 0xFFF]
        return 0xFF

    def wr(self, a, v):
        a &= 0xFFFF
        v &= 0xFF
        pg = self.page_of(a)
        if pg < 4:
            ra = ((pg & 3) << 14) | (a & 0x3FFF)
            self.ram[ra] = v
            self.pvalid[ra] = 1
        elif pg == 8:
            self.vram[a & 0x3FFF] = v
        elif pg == 9:
            self.vram[0x4000 | (a & 0xFFF)] = v

    # ------------------------------------------------------------- handshake
    def _wait(self, cond, limit_ms=300):
        """WAIT until cond(), released by the 300 ms watchdog: (ok, ticks waited)."""
        t0 = self.t
        deadline = t0 + limit_ms * T_PER_MS
        while not cond():
            if self.t >= deadline:
                self.wd_hits += 1
                self.ev('WATCHDOG port wait')
                return False, self.t - t0
            self.advance(min(16, deadline - self.t))
        return True, self.t - t0

    def sync_ready(self):
        if self.motor_t0 is None or self.sync_slot is None or not self.rd_flag:
            return False
        k, sl = self.slot_abs()
        return self.sel_mounted() and k == self.sync_slot and sl >= self.SS

    def data_ready(self):
        st, pos, _ = self.stream_state()
        return bool(self.sync_ready() and st and self.buf_ok_at(self.t) and pos >= self.rd_ptr)

    def wr_ready(self):
        return (self.wr_flag and self.sel_mounted() and self.buf_ok_at(self.t)
                and self.t >= self.wr_next_t)

    def addr_byte(self):
        cyl = self.trk[self.drv()]
        return (((cyl & 3) << 6) + (self.side_eff() << 4) + self.rd_sec) & 0xFF

    def data_val(self):
        p = self.rd_ptr
        if 35 <= p <= 546:
            off = (self.ltrk() * 10 + self.rd_sec) * 512 + (p - 35)
            return self.disk[off] if off < len(self.disk) else 0
        if p == 34:
            return self.addr_byte()
        if p == 547:
            return self.crc
        return 0

    # ----------------------------------------------------------------- writes
    def _wr_commit(self, complete, crc_ok=None):
        self.commits.append((self.ms(), self.ltrk(self.wr_drv), self.wr_sec, complete, crc_ok,
                             self.wr_addr, self.wr_drv))
        self.wr_any = False

    def _wr_end(self):
        if self.wr_any:
            self._wr_commit(False)
        self.wr_flag = False

    def _out83(self):
        if self.wr_any:
            self._wr_commit(False)
        if not self.motors_on():
            return
        self.wr_flag = True
        self.wr_sec = self.stream_state()[2]
        self.wr_drv = self.drv()
        self.wr_st = 'PRE'
        self.wr_cnt = 0
        self.wr_crc = 0
        self.wr_addr = None
        self.wr_next_t = self.t

    def _out80(self, v):
        self._wait(self.wr_ready)
        if not self.wr_flag:
            return
        self.wr_next_t = self.t + BYTE
        if self.wr_st == 'PRE':
            if v == 0xFB:
                self.wr_st = 'ADDR'
        elif self.wr_st == 'ADDR':
            self.wr_addr = v
            self.wr_st = 'DATA'
        elif self.wr_st == 'DATA':
            dsk = self.disks[self.wr_drv]
            off = (self.ltrk(self.wr_drv) * 10 + self.wr_sec) * 512 + self.wr_cnt
            if off < len(dsk):
                dsk[off] = v
            self.wr_crc = rol(self.wr_crc ^ v)
            self.wr_any = True
            self.wr_cnt += 1
            if self.wr_cnt == 512:
                self.wr_st = 'CRC'
        elif self.wr_st == 'CRC':
            self._wr_commit(True, v == self.wr_crc)
            self.wr_st = 'DONE'

    # ---------------------------------------------------------------- status
    def kb_int(self):
        return self.alive and bool(self.aux.p2 & 1)

    def status1(self):
        track0 = 1 if self.trk[self.drv()] == 0 else 0
        return ((1 if self.serial_data() else 0) << 7) | (self.mark << 6) | (track0 << 5) | \
               (self.hole_at(self.t) << 3) | ((1 if self.disp_flag else 0) << 2) | 0x02 | \
               (1 if self.kb_int() else 0)

    # -------------------------------------------------------------- I/O read
    def inp(self, port):
        a = port & 0xFF
        hi = a >> 4
        if hi == 8:
            return self._inp_disk(a & 3)
        if hi == 0xB:
            self.disp_flag = False
        if hi == 0xC:
            self.nmi_active = False
        if hi == 0xD:
            return self.status2
        if hi == 0xE:
            return self.status1()
        if hi == 6:
            return 0xFE if (self.parity and self.perr) else 0xFF
        return 0xFF

    def _inp_disk(self, lo):
        rel = (lambda: self.slot_abs()[1] / T_PER_MS) if self.motor_t0 is not None else (lambda: -1)
        if lo == 0:
            ok, w = self._wait(self.data_ready)
            p = self.rd_ptr
            v = self.data_val()
            if self.cur is not None:
                if p == 34:
                    self.cur['addr'] = v
                self.cur['last_t'] = rel()
                self.cur['wd'] += 0 if ok else 1
            if 35 <= p <= 546:
                self.crc = rol(self.crc ^ v)
            if p < 1023:
                self.rd_ptr = p + 1
            return v
        if lo == 1:
            ok, w = self._wait(self.sync_ready)
            self.rd_ptr = 34
            self.crc = 0
            st, pos, sec = self.stream_state()
            self.rd_sec = sec
            if self.cur is not None:
                self.cur.update(sync_wait_ms=w / T_PER_MS, sync_sec=sec, sync_pos=pos)
                self.cur['wd'] += 0 if ok else 1
            return 0xFB
        if lo == 2:
            self._wr_end()
            if self.cur is not None:
                self.cur.update(end_ptr=self.rd_ptr, end_ms=self.ms())
                self.seq.append(self.cur)
                self.cur = None
            self.rd_flag = False
            self.sync_slot = None
        return 0xFF

    # ------------------------------------------------------------- I/O write
    def out(self, port, v):
        a = port & 0xFF
        v &= 0xFF
        hi = a >> 4
        if hi == 0xF:
            old = self.ctrl
            self.ctrl = v
            if (old & 0x10) and not (v & 0x10):
                self.aux_running = False
                self._aux_reset()
            elif not (old & 0x10) and (v & 0x10):
                self._aux_reset()
                self.aux_running = True
        elif hi == 6:
            self.par_en = bool(v & 2)
            self.perr = False
        elif hi == 0xA:
            self.map[a & 3] = v
        elif hi == 0x9:
            self.start_scan = v
        elif hi == 0xB:
            self.disp_flag = False
        elif hi == 0xC:
            self.nmi_active = False
        elif hi == 8:
            lo = a & 3
            if lo == 0:
                self._out80(v)
            elif lo == 1:
                self._drive_ctrl(v)
            elif lo == 2:
                self._out82()
            else:
                self._out83()

    def _out82(self):
        self.rd_flag = True
        self.rd_ptr = 34
        self.crc = 0
        self.sync_slot = None
        if self.cur is not None:                    # re-armed without IN 82
            self.cur['end_ptr'] = -1
            self.seq.append(self.cur)
        k, sl = self.slot_abs() if self.motor_t0 is not None else (0, 0)
        self.cur = dict(arm_ms=self.ms(), arm_slot_ms=sl / T_PER_MS, arm_sec=k % 10,
                        pc=self.cpu.PC, wraps=0, fb_miss=0, wd=0, addr=None,
                        st2=self.status2, trk=self.trk[0], side=self.side)
        # armed during pos 33: the separator still sees this slot's FBh
        if self.motor_t0 is not None and self.FB0 <= sl < self.FB1 and self.buf_ok_at(self.t):
            self.sync_slot = k

    def show(self):
        st, pos, sec = self.stream_state()
        print('t=%8.3fms PC=%04X ctrl=%02X st2=%02X mark=%d motors=%d drv=%d trk=%d side=%d '
              'sec=%d pos=%d rdflag=%d rdptr=%d' %
              (self.ms(), self.cpu.PC, self.ctrl, self.status2, self.mark, self.motors_on(),
               self.drv_sel, self.trk[0], self.side, sec, pos, self.rd_flag, self.rd_ptr))
