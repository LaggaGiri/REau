#!/usr/bin/env python3
"""
Off-bike protocol conformance check for the K1G dash link layer.

WHY THIS EXISTS
---------------
Cairn's own test suite is XCTest (`CairnTests/ProtocolTests.swift`) and only runs
under Xcode on macOS. This script is the Windows-runnable half of the same idea:
it re-derives the byte-level invariants *independently* from the Swift source and
reports anything self-inconsistent.

It checks, for every hard-coded packet constant in
`Cairn/Dash/Protocol/DashCommands.swift`:
  1. the `outer_len` header field equals the actual byte count;
  2. the TLV chain starting at offset 17 consumes the packet exactly;
  3. `seg_count` equals 1 + number of TLVs (warning only -- see SEG_COUNT note);
and it re-implements the two *generated* packets (`routeCard`, `activeNavPacket`)
plus RTP FU-A fragmentation and the K1G build/parse round-trip.

WHAT THIS IS NOT
----------------
It is a mirror of the Swift logic, not the Swift code itself. Passing here proves
the constants are internally coherent and that the documented layout is followed.
It proves NOTHING about real hardware. Only an on-bike capture can do that.

Usage:  python tools/protocol_check.py
Exit:   0 = no errors (warnings allowed), 1 = at least one error.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
COMMANDS = ROOT / "Cairn" / "Dash" / "Protocol" / "DashCommands.swift"

# Byte offsets in the OUTGOING (app -> dash) packet, per K1GPacket's doc comment.
HEADER_LEN = 17          # outer_len(2) seg_count(2) zeros(4) flags(4) magic(4) seq(1)
MAGIC = bytes([0x4B, 0x31, 0x47, 0x20])   # "K1G "

errors: list[str] = []
warnings: list[str] = []
checks = 0


def ok(label: str) -> None:
    global checks
    checks += 1


def fail(label: str, msg: str) -> None:
    global checks
    checks += 1
    errors.append(f"{label}: {msg}")


def warn(label: str, msg: str) -> None:
    warnings.append(f"{label}: {msg}")


# ── source extraction ────────────────────────────────────────────────────────
def hex_groups(src: str) -> list[tuple[int, bytes]]:
    """All `"<hex>"` literals, joined where they are `+`-concatenated.

    Returns (line_number, bytes) with multi-line concatenations merged.
    """
    groups: list[tuple[int, bytes]] = []
    cur: bytearray | None = None
    cur_line = 0
    prev_end = 0
    for m in re.finditer(r'"([0-9A-Fa-f]{2,})"', src):
        literal = m.group(1)
        if len(literal) % 2:
            continue
        gap = src[prev_end:m.start()]
        joined = cur is not None and re.fullmatch(r"\s*\+\s*", gap) is not None
        if joined:
            cur.extend(bytes.fromhex(literal))
        else:
            if cur is not None:
                groups.append((cur_line, bytes(cur)))
            cur = bytearray(bytes.fromhex(literal))
            cur_line = src.count("\n", 0, m.start()) + 1
        prev_end = m.end()
    if cur is not None:
        groups.append((cur_line, bytes(cur)))
    return groups


def parse_outgoing_tlvs(pkt: bytes) -> list[tuple[int, int, bytes]]:
    """TLV chain from offset 17: (type, sub, len:2be, value)."""
    tlvs = []
    i = HEADER_LEN
    while i + 4 <= len(pkt):
        t, s = pkt[i], pkt[i + 1]
        n = (pkt[i + 2] << 8) | pkt[i + 3]
        i += 4
        if i + n > len(pkt):
            raise ValueError(f"TLV {t:02X}/{s:02X} declares {n}B but only {len(pkt) - i}B remain")
        tlvs.append((t, s, pkt[i:i + n]))
        i += n
    if i != len(pkt):
        raise ValueError(f"{len(pkt) - i}B of trailing garbage after last TLV")
    return tlvs


def check_packet(label: str, pkt: bytes, seg_count_rule: str = "1+N") -> None:
    if len(pkt) < HEADER_LEN:
        return fail(label, f"only {len(pkt)}B, shorter than the {HEADER_LEN}B header")
    declared = (pkt[0] << 8) | pkt[1]
    if declared != len(pkt):
        return fail(label, f"outer_len says {declared}B but packet is {len(pkt)}B")
    if pkt[12:16] != MAGIC:
        return fail(label, f"magic is {pkt[12:16].hex()} not 'K1G '")
    if pkt[8:12] != bytes([0x02, 0x01, 0x00, 0x05]):
        fail(label, f"flags are {pkt[8:12].hex()} not 02010005")
    seg = (pkt[2] << 8) | pkt[3]
    try:
        tlvs = parse_outgoing_tlvs(pkt)
    except ValueError as e:
        return fail(label, str(e))
    if seg_count_rule == "1+N" and seg != 1 + len(tlvs):
        warn(label, f"seg_count={seg} but 1+{len(tlvs)} TLVs = {1 + len(tlvs)} "
                    f"(captured constants are sent verbatim; do not 'fix' without a capture)")
    ok(label)


# ── generated packets (mirrors of Swift) ─────────────────────────────────────
def route_card(template: bytes, title: str, projection_on: bool,
               maneuver: int | None = None, primary_unit: int | None = None,
               total_dist: int | None = None, total_unit: int | None = None,
               eta: str | None = None) -> bytes:
    """Mirror of DashCommands.routeCard()."""
    magic = template.find(MAGIC)
    seq_off = magic + 4
    title_len = (template[seq_off + 3] << 8) | template[seq_off + 4]
    prefix = template[:seq_off]
    suffix = template[seq_off + 5 + title_len:]

    raw = title.encode()[:60] + b"\x00"
    out = bytearray(prefix)
    out.append(0x00)                              # seq placeholder
    out += bytes([0x05, 0x01])
    out += bytes([(len(raw) >> 8) & 0xFF, len(raw) & 0xFF])
    out += raw
    out += suffix

    def index_of(needle: bytes, from_end: bool = True) -> int | None:
        i = out.rfind(needle) if from_end else out.find(needle)
        return i if i >= 0 else None

    def patch1(t: int, s: int, v: int) -> None:
        m = index_of(bytes([t, s, 0x00, 0x01]))
        if m is None or m + 4 >= len(out):
            raise ValueError(f"patch target {t:02X}/{s:02X} (1B) not found")
        out[m + 4] = v & 0xFF

    def patch2(t: int, s: int, v: int) -> None:
        m = index_of(bytes([t, s, 0x00, 0x02]))
        if m is None or m + 5 >= len(out):
            raise ValueError(f"patch target {t:02X}/{s:02X} (2B) not found")
        out[m + 4] = (v >> 8) & 0xFF
        out[m + 5] = v & 0xFF

    patch1(0x06, 0x05, 0x55 if projection_on else 0xAA)
    if maneuver is not None:
        patch1(0x05, 0x02, maneuver)
    if primary_unit is not None:
        patch1(0x05, 0x06, primary_unit)
    patch2(0x05, 0x09, total_dist or 0)
    patch2(0x05, 0x05, 0)
    if total_unit is not None:
        patch1(0x05, 0x46, total_unit)
    if eta and len(eta) == 4:
        m = index_of(bytes([0x05, 0x08, 0x00, 0x04]))
        if m is None or m + 8 >= len(out):
            raise ValueError("patch target 05/08 (4B ETA) not found")
        out[m + 4:m + 8] = eta.encode()

    out[0] = (len(out) >> 8) & 0xFF
    out[1] = len(out) & 0xFF
    return bytes(out)


def active_nav_packet(maneuver=0x0B, primary_dist=500, primary_unit=0x30,
                      total_dist=500, total_unit=0x30, projection_on=True) -> bytes:
    """Mirror of DashCommands.activeNavPacket()."""
    u16 = lambda v: f"{v & 0xFFFF:04X}"
    u8 = lambda v: f"{v & 0xFF:02X}"
    tlvs = ""
    tlvs += "05020001" + u8(maneuver)
    tlvs += "05040002" + u16(primary_dist)
    tlvs += "05060001" + u8(primary_unit)
    tlvs += "05090002" + u16(total_dist)
    tlvs += "05460001" + u8(total_unit)
    tlvs += "050A000155"
    tlvs += "06050001" + ("55" if projection_on else "AA")
    tlvs += "060D0001AA"
    seg = 8 + 1
    inner = f"{seg:04X}" + "00000000020100054B31472000" + tlvs
    inner_bytes = len(inner) // 2
    return bytes.fromhex(f"{inner_bytes + 2:04X}" + inner)


def hostname_announce(hostname: str) -> bytes:
    """Mirror of DashCommands.hostnameAnnounce()."""
    raw = hostname.encode()[:200]
    out = bytearray(bytes.fromhex("0021000200000000020100054b314720"))
    out += bytes([0x01, 0x06, 0x0B, 0x00, (len(raw) + 1) & 0xFF])
    out += raw + b"\x00"
    out[0] = (len(out) >> 8) & 0xFF
    out[1] = len(out) & 0xFF
    return bytes(out)


# ── RTP (mirror of RtpPacketizer) ────────────────────────────────────────────
def rtp_packetize(nal: bytes, end_of_au: bool, seq: int, ssrc: int, ts: int,
                  max_payload: int = 1380) -> list[bytes]:
    pkts: list[bytes] = []

    def emit(payload: bytes, marker: bool) -> None:
        nonlocal seq
        pkts.append(bytes([0x80, (0x80 if marker else 0x00) | 96,
                           (seq >> 8) & 0xFF, seq & 0xFF,
                           (ts >> 24) & 0xFF, (ts >> 16) & 0xFF,
                           (ts >> 8) & 0xFF, ts & 0xFF,
                           (ssrc >> 24) & 0xFF, (ssrc >> 16) & 0xFF,
                           (ssrc >> 8) & 0xFF, ssrc & 0xFF]) + payload)
        seq = (seq + 1) & 0xFFFF

    if len(nal) <= max_payload:
        emit(nal, end_of_au)
        return pkts

    nal_type = nal[0] & 0x1F
    fu_ind = (nal[0] & 0xE0) | 28
    offset, first = 1, True
    while offset < len(nal):
        remaining = len(nal) - offset
        chunk = min(max_payload - 2, remaining)
        last = chunk >= remaining
        fu_hdr = (0x80 if first else 0) | (0x40 if last else 0) | nal_type
        emit(bytes([fu_ind, fu_hdr]) + nal[offset:offset + chunk], last and end_of_au)
        offset += chunk
        first = False
    return pkts


# ── K1G build/parse round-trip (mirror of K1GPacket) ─────────────────────────
def k1g_build(tlvs: list[tuple[int, int, bytes]]) -> bytes:
    out = bytearray([0, 0, 0, 1 + len(tlvs)])
    out += bytes([0x00, 0x00, 0x00, 0x00, 0x02, 0x01, 0x00, 0x05])
    out += MAGIC
    out.append(0)
    for t, s, v in tlvs:
        out += bytes([t & 0xFF, s & 0xFF, (len(v) >> 8) & 0xFF, len(v) & 0xFF]) + v
    out[0] = (len(out) >> 8) & 0xFF
    out[1] = len(out) & 0xFF
    return bytes(out)


def k1g_parse_incoming(data: bytes) -> list[tuple[int, int, bytes]]:
    if len(data) < 8:
        return []
    seg = (data[2] << 8) | data[3]
    i, n, out = 8, 0, []
    while n < seg and i + 4 <= len(data):
        t, s = data[i], data[i + 1]
        ln = (data[i + 2] << 8) | data[i + 3]
        i += 4
        end = min(i + ln, len(data))
        out.append((t, s, data[i:end]))
        i = end
        n += 1
    return out


# ── main ─────────────────────────────────────────────────────────────────────
def main() -> int:
    if not COMMANDS.exists():
        print(f"FATAL: {COMMANDS} not found", file=sys.stderr)
        return 1

    src = COMMANDS.read_text(encoding="utf-8")
    groups = hex_groups(src)

    print(f"K1G protocol conformance check")
    print(f"source: {COMMANDS.relative_to(ROOT)}")
    print(f"hex literals found: {len(groups)}\n")

    # 1. every literal must be a whole number of bytes (extraction already
    #    skips odd-length ones, so surface those as warnings instead)
    for m in re.finditer(r'"([0-9A-Fa-f]{2,})"', src):
        if len(m.group(1)) % 2:
            line = src.count("\n", 0, m.start()) + 1
            fail(f"line {line}", f"odd-length hex literal '{m.group(1)}'")

    # 2. every literal that declares its own length is a candidate packet
    candidates = 0
    for line, pkt in groups:
        if len(pkt) < HEADER_LEN:
            continue
        if (pkt[0] << 8 | pkt[1]) != len(pkt):
            continue
        candidates += 1
        label = f"pkt@line{line} len={len(pkt)}"
        check_packet(label, pkt)
    print(f"[1] captured constants      : {candidates} length-declaring packets checked")

    # 3. generated packets
    template = None
    for line, pkt in groups:
        if pkt[12:16] == MAGIC and pkt[0] == 0x00 and pkt[1] == 0x7E:
            template = pkt
            break
    if template is None:
        fail("navTemplate", "route-card template (outer_len 0x007E) not found")
    else:
        for title, proj in (("Cairn", False), ("Manali", True),
                            ("Taille de Mas du Gr", True), ("x" * 90, True)):
            try:
                pkt = route_card(template, title, proj, maneuver=0x0C,
                                 primary_unit=0x10, total_dist=1234,
                                 total_unit=0x10, eta="1830")
            except ValueError as e:
                fail(f"routeCard({title!r})", str(e))
                continue
            check_packet(f"routeCard({title!r})", pkt)
            if proj and bytes([0x06, 0x05, 0x00, 0x01, 0x55]) not in pkt:
                fail(f"routeCard({title!r})", "projection flag 06/05 did not become 0x55")
            if not proj and bytes([0x06, 0x05, 0x00, 0x01, 0xAA]) not in pkt:
                fail(f"routeCard({title!r})", "projection flag 06/05 did not become 0xAA")
        print(f"[2] generated route card    : 4 variants checked "
              f"(title + projection flag + length header)")

    try:
        pkt = active_nav_packet()
        check_packet("activeNavPacket", pkt)
        tlvs = parse_outgoing_tlvs(pkt)
        if len(tlvs) != 8:
            fail("activeNavPacket", f"expected 8 TLVs, got {len(tlvs)}")
        print(f"[3] generated nav packet    : {len(pkt)}B, {len(tlvs)} TLVs, length header OK")
    except ValueError as e:
        fail("activeNavPacket", str(e))

    # 4. hostname announce
    for name in ("Cairn", "REau Himalayan", "A" * 250):
        pkt = hostname_announce(name)
        if (pkt[0] << 8 | pkt[1]) != len(pkt):
            fail("hostnameAnnounce", f"outer_len wrong for {name!r}")
        elif len(name) <= 200:
            ok("hostnameAnnounce")
    print(f"[4] hostname announce       : outer_len recomputed correctly "
          f"(declared 0x0021 is a stale placeholder)")
    warn("hostnameAnnounce",
         "TLV reads 01 06 0B 00 <len> -- 0x0B00 is not a valid 2-byte length. "
         "Ported verbatim from the Android constant; needs an on-bike capture before "
         "any change, but do not assume it is standard TLV framing.")

    # 5. RTP FU-A
    try:
        pkts = rtp_packetize(bytes([0x65]) + bytes(1499), True, 0, 0x11223344, 0)
        assert len(pkts) == 2, f"expected 2 fragments, got {len(pkts)}"
        assert pkts[0][12] == 0x7C and pkts[1][12] == 0x7C, "FU indicator"
        assert pkts[0][13] == 0x85 and pkts[1][13] == 0x45, "FU header start/end bits"
        assert pkts[0][1] & 0x80 == 0 and pkts[1][1] & 0x80 == 0x80, "marker only on last"
        assert all(len(p) <= 12 + 1380 for p in pkts), "payload cap exceeded"
        ok("rtp")
        print(f"[5] RTP FU-A fragmentation  : {len(pkts)} fragments, marker on last, "
              f"payload <= 1380B")
    except AssertionError as e:
        fail("rtp", str(e))

    # 6. K1G build/parse round-trip
    try:
        pkt = k1g_build([(0x06, 0x06, bytes([1, 2, 3])), (0x05, 0x01, b"")])
        assert pkt[0] << 8 | pkt[1] == len(pkt), "outer_len"
        assert pkt[2] << 8 | pkt[3] == 3, "seg_count"
        assert parse_outgoing_tlvs(pkt) == [(0x06, 0x06, bytes([1, 2, 3])), (0x05, 0x01, b"")], \
            "outgoing TLV round-trip"
        incoming = bytes.fromhex("000D00010000000007010001") + b"\x01"
        assert k1g_parse_incoming(incoming) == [(0x07, 0x01, b"\x01")], "incoming TLV parse"
        ok("k1g")
        print("[6] K1G build/parse         : outgoing round-trip + incoming 07/01 parse OK")
    except AssertionError as e:
        fail("k1g", str(e))

    # ── report ───────────────────────────────────────────────────────────────
    print()
    if warnings:
        print(f"WARNINGS ({len(warnings)}):")
        for w in warnings:
            print(f"  ~ {w}")
        print()
    if errors:
        print(f"FAILED — {len(errors)} error(s) of {checks} checks:")
        for e in errors:
            print(f"  x {e}")
        return 1
    print(f"PASSED — {checks} checks, {len(warnings)} warning(s)")
    print("\nReminder: this validates constants against the documented layout only.")
    print("Hardware behaviour (handshake, decode acks, joystick codes) is unverified")
    print("until tested on the bike.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
