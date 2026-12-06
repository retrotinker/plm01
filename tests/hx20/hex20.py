#!/usr/bin/env python3
"""Run a plmhx20 recording on hex20 (https://github.com/kobolt/hex20, an
Epson HX-20 emulator) as BASIC's LOADM would on the real machine, and
print the screen when the program has returned to BASIC.

    hex20.py [options] HEX20 ROMDIR PROG.wav PROG.s19 MEMSET

HEX20 is the emulator, ROMDIR the directory with its ROM files (basic1.rom,
basic2.rom, utility.rom, monitor.rom, slave.rom), PROG.wav the recording
(file T.BIN unless -n), PROG.s19 the program's S-records (for its entry
point) and MEMSET the hexadecimal MEMSET address plmhx20 printed.

    -n NAME      the file's name on the tape (default T.BIN)
    -b LINE      a BASIC line typed before MEMSET (repeatable)
    -k FILE      keys typed once the program runs: the file's characters,
                 a newline being RETURN and {F1}..{F5} the PF keys
    -s lcd       print the LCD, 4 lines of 20 characters (the default)
    -s program   print the virtual screen from the line after LOADM's
                 "Found: ..." on (the program's output and BASIC's prompt)
    -t SECONDS   give up after that long (default 120)

How: hex20 runs with its 20 x 4 ASCII console (-m 2) on a pseudo
terminal, at full speed (-w), with its audio off (-a).  Its automatic key
input types the BASIC lines given, "MEMSET &Hxxxx" and
'LOADM"CAS1:T.BIN",,R:REM ' (hex20 types "RUN" and RETURN after the file:
they end up in the REM).  When "Searching" is on the screen, the debugger
(Ctrl+C: SIGINT) plays the recording into the external cassette input (g)
and switches warp mode back on (hex20 turns it off when its key input
ends).  Then the debugger's RAM dump (m) is read every half second: the
program has started when the word crt0 stores S in (RT_ENTRYS, from the
program's first instruction, STS) is no longer 0, and it has ended when
the virtual screen's line with the cursor ends with BASIC's prompt ">"
after that (BASIC prints none while hex20 types).  The keys are typed on
the console once the program has started, a tenth of a second apart.  The
screen is read from RAM: the LCD from $0220 (4 x 20 bytes), the virtual
screen from the words at $0270 (its address) and $0274 (the window's top
line), its columns and lines less 1 at $0276 and $0277, and the cursor's
line in the window at $0279.

Exit status 0 with the screen on stdout; 1 with a message on stderr if
hex20 stops (a panic: an unimplemented instruction such as DAA, SWI or
WAI), never gets to "Searching" or the program's end in time.
"""
import ctypes
import fcntl
import os
import pty
import re
import select
import signal
import struct
import subprocess
import sys
import tempfile
import termios
import time
import tty

PROMPT = re.compile(rb'(?:^|\n)([0-9a-f]{4}):([0-9a-f]{4})> $')
DUMP = re.compile(r'^([0-9a-f]{4})   ((?:[0-9a-f]{2} +){16})')


class Fail(Exception):
    pass


def die_with_parent():
    """in the child: SIGKILL when hex20.py dies, however it dies (Linux's
    PR_SET_PDEATHSIG), so that hex20, which runs on otherwise, never
    outlives it"""
    try:
        ctypes.CDLL(None, use_errno=True).prctl(1, signal.SIGKILL, 0, 0, 0)
    except (OSError, AttributeError):
        pass


class Hex20:
    def __init__(self, exe, romdir, autoload):
        self.master, slave = pty.openpty()
        tty.setraw(slave)
        fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack('HHHH', 24, 80, 0, 0))
        env = dict(os.environ, TERM='vt100', ESCDELAY='1000', SDL_AUDIODRIVER='dummy')
        self.proc = subprocess.Popen([exe, '-m', '2', '-w', '-a', '-r', romdir, autoload],
                                     stdin=slave, stdout=slave, stderr=slave, env=env,
                                     start_new_session=True, close_fds=True,
                                     preexec_fn=die_with_parent)
        os.close(slave)
        self.buf = b''

    def kill(self):
        if self.proc.poll() is None:
            self.proc.kill()
        self.proc.wait()
        os.close(self.master)

    def drain(self, seconds):
        """read the output for that long; a debugger prompt meanwhile is
        a panic (hex20 stopped by itself)"""
        end = time.monotonic() + seconds
        while True:
            left = end - time.monotonic()
            if left <= 0:
                return
            r, _, _ = select.select([self.master], [], [], left)
            if r:
                self._read()
                if PROMPT.search(self.buf[-64:]):
                    # the message hex20 printed before its prompt
                    text = re.sub(rb'\x1b(\[[0-?]*[ -/]*[@-~]|[()][0-9A-Za-z]|[^[()])', b'',
                                  self.buf[-400:])
                    lines = [l.strip() for l in re.split('[\r\n]', text.decode('latin1'))[:-1]]
                    raise Fail('hex20 stopped: ' + ([l for l in lines if l] or ['?'])[-1])
                self.buf = self.buf[-4096:]

    def _read(self):
        try:
            d = os.read(self.master, 65536)
        except OSError:
            d = b''
        if not d:
            raise Fail('hex20 exited (status %s)' % self.proc.wait())
        self.buf += d

    def prompt(self, timeout=30):
        end = time.monotonic() + timeout
        while not PROMPT.search(self.buf[-64:]):
            left = end - time.monotonic()
            if left <= 0:
                raise Fail('no debugger prompt: %r' % self.buf[-300:])
            r, _, _ = select.select([self.master], [], [], left)
            if r:
                self._read()
        out, self.buf = self.buf, b''
        return out.decode('latin1').replace('\r', '')

    def brk(self):
        debug('break')
        self.drain(0)
        self.buf = b''
        os.killpg(self.proc.pid, signal.SIGINT)
        self.prompt()

    def cmd(self, line):
        debug('cmd ' + line)
        os.write(self.master, line.encode() + b'\n')
        return self.prompt()

    def cont(self):
        os.write(self.master, b'c\n')

    def ram(self):
        mem = bytearray(0x8000)
        for line in self.cmd('m').split('\n'):
            m = DUMP.match(line)
            if m:
                a = int(m.group(1), 16)
                mem[a:a + 16] = bytes.fromhex(m.group(2))
        return mem


def debug(msg):
    if os.environ.get('HEX20_DEBUG'):
        sys.stderr.write('%.2f %s\n' % (time.monotonic(), msg))


def word(mem, a):
    return mem[a] << 8 | mem[a + 1]


def virtual_screen(mem):
    start, cols, rows = word(mem, 0x270), mem[0x276] + 1, mem[0x277] + 1
    lines = [bytes(mem[start + r * cols:start + (r + 1) * cols]).decode('latin1')
             for r in range(rows)]
    return lines


def cursor_line(mem):
    """the virtual screen's line with the cursor"""
    start, cols = word(mem, 0x270), mem[0x276] + 1
    top = word(mem, 0x274)
    row = (top - start) // cols + mem[0x279]
    lines = virtual_screen(mem)
    return lines[row] if 0 <= row < len(lines) else ''


def lcd(mem):
    return [bytes(mem[0x220 + r * 20:0x234 + r * 20]).decode('latin1') for r in range(4)]


def printable(s):
    return ''.join(c if ' ' <= c <= '~' else '.' for c in s).rstrip()


def screen_text(mem):
    lines = [printable(l) for l in virtual_screen(mem)]
    while lines and not lines[-1]:
        lines.pop()
    return '\n'.join(lines)


def entry_and_marker(s19):
    """the program's entry (from S9) and where crt0's first instruction,
    STS RT_ENTRYS, stores S"""
    image, entry = {}, None
    for line in open(s19):
        line = line.strip()
        if line.startswith('S1'):
            n, a = int(line[2:4], 16), int(line[4:8], 16)
            for k, b in enumerate(bytes.fromhex(line[8:8 + 2 * (n - 3)])):
                image[a + k] = b
        elif line.startswith('S9'):
            entry = int(line[4:8], 16)
    if entry is None or image.get(entry) != 0xBF:
        raise Fail('%s: no STS at the entry point' % s19)
    return entry, image[entry + 1] << 8 | image[entry + 2]


def keys_list(text):
    """the keys to type, each as the bytes the console reads for it"""
    out = []
    for part in re.split(r'(\{F[1-5]\})', text):
        if re.fullmatch(r'\{F[1-5]\}', part):
            out.append(b'\x1bO' + b'PQRST'[int(part[2]) - 1:int(part[2])])
        else:
            out += [c.encode('latin1') for c in part.replace('\n', '\r')]
    return out


def run(args):
    opts = {'-n': 'T.BIN', '-s': 'lcd', '-t': '120', '-k': None}
    basic = []
    while args and args[0].startswith('-'):
        o = args.pop(0)
        if o == '-b':
            basic.append(args.pop(0))
        elif o in opts:
            opts[o] = args.pop(0)
        else:
            raise Fail('unknown option ' + o)
    if len(args) != 5 or opts['-s'] not in ('lcd', 'program'):
        sys.stderr.write(__doc__)
        sys.exit(2)
    exe, romdir, wav, s19, memset = args
    _, marker = entry_and_marker(s19)
    keys = keys_list(open(opts['-k'], encoding='latin1').read()) if opts['-k'] else []
    deadline = time.monotonic() + float(opts['-t'])
    lines = basic + ['MEMSET &H' + memset]
    text = ''.join(l + '\r' for l in lines) + 'LOADM"CAS1:%s",,R:REM ' % opts['-n']
    with tempfile.NamedTemporaryFile('w', suffix='.bas', encoding='latin1') as auto:
        auto.write(text)
        auto.flush()
        hx = Hex20(exe, romdir, auto.name)
        try:
            return session(hx, wav, marker, keys, opts['-s'], deadline)
        finally:
            hx.kill()


def session(hx, wav, marker, keys, what, deadline):
    # LOADM waiting for the tape
    while True:
        hx.drain(0.3)
        hx.brk()
        mem = hx.ram()
        if any(l.startswith('Searching') for l in virtual_screen(mem)):
            break
        if time.monotonic() > deadline:
            raise Fail('LOADM never got to "Searching"')
        hx.cont()
    if 'Warp Mode: Off' in hx.cmd('w'):
        hx.cmd('w')
    out = hx.cmd('g ' + wav)
    if 'Failed' in out:
        raise Fail('hex20 could not play %s: %s' % (wav, out.split('\n')[1]))
    hx.cont()
    started = False
    typed = False
    while True:
        hx.drain(2.0 if typed is None else 0.5)
        if typed is None:
            typed = True
        hx.brk()
        mem = hx.ram()
        if word(mem, marker):
            started = True
        line = cursor_line(mem)
        prompt = line.rstrip().endswith('>')
        if started and prompt and (typed or not keys):
            break
        if prompt and not started:
            raise Fail('LOADM ended without running the program; screen:\n' +
                       screen_text(mem))
        if time.monotonic() > deadline:
            raise Fail('the program never returned to BASIC (%s; $0270: %s); screen:\n%s' % (
                'never started' if not started else 'still running',
                bytes(mem[0x270:0x280]).hex(' '), screen_text(mem)))
        hx.cont()
        if started and keys and not typed:
            # after the debugger has read its "c" line (its stdio buffer
            # would take keys sent with it), on the console
            # one at a time, a tenth of a second apart (as typed: the
            # ROM loses a key that follows a PF key too closely)
            hx.drain(0.5)
            for k in keys:
                os.write(hx.master, k)
                hx.drain(0.1)
            typed = None            # give the console time to take them
    if what == 'lcd':
        return [printable(l) for l in lcd(mem)]
    lines = [printable(l) for l in virtual_screen(mem)]
    found = [k for k, l in enumerate(lines) if l.startswith('Found: ')]
    if not found:
        raise Fail('no "Found:" line left on the virtual screen:\n' + '\n'.join(lines))
    lines = lines[found[-1] + 1:]
    while lines and not lines[-1]:
        lines.pop()
    return lines


def terminated(signum, frame):
    raise Fail('terminated by signal %d' % signum)


def main():
    signal.signal(signal.SIGTERM, terminated)
    signal.signal(signal.SIGHUP, terminated)
    try:
        lines = run(sys.argv[1:])
    except Fail as e:
        sys.stderr.write('hex20.py: %s\n' % e)
        sys.exit(1)
    while lines and not lines[-1]:
        lines.pop()
    sys.stdout.write(''.join(l + '\n' for l in lines))


if __name__ == '__main__':
    main()
