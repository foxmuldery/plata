#!/usr/bin/env python3
"""
Ag47 Byte-Exact Android APK Delta Patcher (AG47BDP1) — Zero external dependencies, Zero GPL.

Generates a GZIP-compressed COPY/INSERT binary patch that reconstructs the EXACT byte-for-byte
signed target APK (preserving APK Signature Scheme v2/v3 intact) with cryptographic SHA-256 verification
on both base and target APKs.

Usage:
  python3 scripts/apk_delta.py make <old.apk> <new.apk> <out.agdelta>
  python3 scripts/apk_delta.py apply <old.apk> <in.agdelta> <rebuilt.apk>
"""

import gzip
import hashlib
import io
import mmap
import os
import struct
import sys
import tempfile
import time
import zipfile
from typing import Dict, List, Tuple

MAGIC = b"AG47BDP1"
OP_COPY = 1
OP_INSERT = 2
OP_END = 3
BLOCK_SIZE = 256
MAX_TARGET_BYTES = 64 * 1024 * 1024
MAX_INSERT_CHUNK_BYTES = 16 * 1024 * 1024


def sha256_bytes(data: bytes) -> bytes:
    return hashlib.sha256(data).digest()


def extract_zip_entry_spans(apk_bytes: bytes, path: str) -> Dict[Tuple[str, int, int], Tuple[int, int]]:
    """Map (filename, crc, compress_size) -> (raw_start_offset, raw_length) inside the APK."""
    spans: Dict[Tuple[str, int, int], Tuple[int, int]] = {}
    with zipfile.ZipFile(path, "r") as zf:
        infos = sorted(zf.infolist(), key=lambda i: i.header_offset)
        for idx, info in enumerate(infos):
            start = info.header_offset
            # Local file header ends right before next entry's header (or start of CD / signing block).
            # Compute exact local entry span from local file header + compressed payload + optional data descriptor.
            if start + 30 > len(apk_bytes) or apk_bytes[start:start + 4] != b"PK\x03\x04":
                continue
            fname_len, extra_len = struct.unpack_from("<HH", apk_bytes, start + 26)
            data_start = start + 30 + fname_len + extra_len
            data_end = data_start + info.compress_size
            # Check if next entry starts right after data_end (or with data descriptor 12/16 bytes)
            span_end = data_end
            if idx + 1 < len(infos):
                next_off = infos[idx + 1].header_offset
                if data_end <= next_off <= data_end + 20:
                    span_end = next_off
            if span_end <= len(apk_bytes):
                spans[(info.filename, info.CRC, info.compress_size)] = (start, span_end - start)
    return spans


def build_block_index(old_bytes: bytes, step: int = BLOCK_SIZE) -> Dict[bytes, int]:
    """Index 64-bit / 16-byte prefixes of fixed blocks in old_bytes for fast sub-entry COPY matching."""
    index: Dict[bytes, int] = {}
    n = len(old_bytes)
    limit = n - BLOCK_SIZE
    pos = 0
    while pos <= limit:
        key = old_bytes[pos:pos + 16]
        if key not in index:
            index[key] = pos
        pos += step
    return index


def diff_gap(
    old_bytes: bytes,
    new_bytes: bytes,
    new_start: int,
    new_end: int,
    block_index: Dict[bytes, int],
    ops: List[Tuple[int, int, int]],
) -> None:
    """Find >= BLOCK_SIZE exact byte matches inside a changed/non-entry region."""
    n_old = len(old_bytes)
    pos = new_start
    pending_start = new_start

    while pos + BLOCK_SIZE <= new_end:
        key = new_bytes[pos:pos + 16]
        old_pos = block_index.get(key)
        if old_pos is not None and old_bytes[old_pos:old_pos + BLOCK_SIZE] == new_bytes[pos:pos + BLOCK_SIZE]:
            # Expand backwards as far as possible within pending insert
            back = 0
            max_back = min(pos - pending_start, old_pos)
            while back < max_back and old_bytes[old_pos - back - 1] == new_bytes[pos - back - 1]:
                back += 1
            match_new_start = pos - back
            match_old_start = old_pos - back

            # Flush any pending insert before this match
            if match_new_start > pending_start:
                ops.append((OP_INSERT, pending_start, match_new_start - pending_start))

            # Expand forward in fast chunks
            m_len = back + BLOCK_SIZE
            max_fwd = min(new_end - match_new_start, n_old - match_old_start)
            while m_len + 4096 <= max_fwd and old_bytes[match_old_start + m_len:match_old_start + m_len + 4096] == new_bytes[match_new_start + m_len:match_new_start + m_len + 4096]:
                m_len += 4096
            while m_len + 64 <= max_fwd and old_bytes[match_old_start + m_len:match_old_start + m_len + 64] == new_bytes[match_new_start + m_len:match_new_start + m_len + 64]:
                m_len += 64
            while m_len < max_fwd and old_bytes[match_old_start + m_len] == new_bytes[match_new_start + m_len]:
                m_len += 1

            ops.append((OP_COPY, match_old_start, m_len))
            pos = match_new_start + m_len
            pending_start = pos
        else:
            pos += 64

    if new_end > pending_start:
        ops.append((OP_INSERT, pending_start, new_end - pending_start))


def merge_ops(ops: List[Tuple[int, int, int]]) -> List[Tuple[int, int, int]]:
    """Coalesce adjacent contiguous COPY or INSERT ops to minimize stream overhead."""
    merged: List[Tuple[int, int, int]] = []
    for op, off, length in ops:
        if length <= 0:
            continue
        if merged and merged[-1][0] == op:
            prev_op, prev_off, prev_len = merged[-1]
            if op == OP_COPY and prev_off + prev_len == off:
                merged[-1] = (op, prev_off, prev_len + length)
                continue
            if op == OP_INSERT and prev_off + prev_len == off:
                merged[-1] = (op, prev_off, prev_len + length)
                continue
        merged.append((op, off, length))
    return merged


def make_patch(old_path: str, new_path: str, out_path: str) -> dict:
    """Memory-mapped, streaming delta generator (zero full-APK heap copies)."""
    t0 = time.time()
    base_size = os.path.getsize(old_path)
    target_size = os.path.getsize(new_path)
    if base_size <= 0 or target_size <= 0:
        raise ValueError("Base and target APKs must be non-empty files")
    if target_size > MAX_TARGET_BYTES:
        raise ValueError(f"Target APK size {target_size} exceeds limit {MAX_TARGET_BYTES}")

    base_sha = _sha256_file(old_path)
    target_sha = _sha256_file(new_path)

    with open(old_path, "rb") as old_f, open(new_path, "rb") as new_f:
        with mmap.mmap(old_f.fileno(), 0, access=mmap.ACCESS_READ) as old_mm, \
                mmap.mmap(new_f.fileno(), 0, access=mmap.ACCESS_READ) as new_mm:
            old_spans = extract_zip_entry_spans(old_mm, old_path)
            new_spans = extract_zip_entry_spans(new_mm, new_path)

            # 1) Match identical ZIP entries directly using zero-copy memoryview slices
            old_mv = memoryview(old_mm)
            new_mv = memoryview(new_mm)
            try:
                exact_regions: List[Tuple[int, int, int]] = []  # (new_start, old_start, length)
                for key, (new_start, new_len) in new_spans.items():
                    old_match = old_spans.get(key)
                    if old_match is None:
                        continue
                    old_start, old_len = old_match
                    if old_len == new_len and old_mv[old_start:old_start + old_len] == new_mv[new_start:new_start + new_len]:
                        exact_regions.append((new_start, old_start, new_len))

                exact_regions.sort(key=lambda r: r[0])

                # Remove any overlapping exact regions defensively
                clean_regions: List[Tuple[int, int, int]] = []
                cursor = 0
                for ns, os_, ln in exact_regions:
                    if ns < cursor:
                        continue
                    clean_regions.append((ns, os_, ln))
                    cursor = ns + ln

                # 2) Build block index once for remaining gaps (changed DEX/resources/CD/signing block)
                block_index = build_block_index(old_mm, step=BLOCK_SIZE)
                ops: List[Tuple[int, int, int]] = []
                cur = 0
                for ns, os_, ln in clean_regions:
                    if ns > cur:
                        diff_gap(old_mm, new_mm, cur, ns, block_index, ops)
                    ops.append((OP_COPY, os_, ln))
                    cur = ns + ln
                if cur < target_size:
                    diff_gap(old_mm, new_mm, cur, target_size, block_index, ops)

                ops = merge_ops(ops)

                # 3) Stream header (uncompressed) + GZIP-compressed opcode stream directly to disk
                header = MAGIC + struct.pack(">Q", target_size) + base_sha + target_sha
                copy_bytes = 0
                insert_bytes = 0
                tmp_patch = f"{out_path}.tmp"
                try:
                    with open(tmp_patch, "wb") as out_f:
                        out_f.write(header)
                        with gzip.GzipFile(fileobj=out_f, mode="wb", compresslevel=9, mtime=0) as gz:
                            for op, off, length in ops:
                                if op == OP_COPY:
                                    gz.write(struct.pack(">BQI", OP_COPY, off, length))
                                    copy_bytes += length
                                else:
                                    # Split large inserts into <= 1MB chunks so mobile reader uses bounded memory
                                    rem = length
                                    p = off
                                    while rem > 0:
                                        chunk = min(rem, 1024 * 1024)
                                        gz.write(struct.pack(">BI", OP_INSERT, chunk))
                                        # Stream from mmap in 64KB slices to avoid large transient byte copies
                                        sub_rem = chunk
                                        sub_p = p
                                        while sub_rem > 0:
                                            step = min(sub_rem, 65536)
                                            gz.write(new_mv[sub_p:sub_p + step])
                                            sub_p += step
                                            sub_rem -= step
                                        p += chunk
                                        rem -= chunk
                                    insert_bytes += length
                            gz.write(bytes((OP_END,)))
                    os.replace(tmp_patch, out_path)
                except Exception:
                    if os.path.exists(tmp_patch):
                        os.remove(tmp_patch)
                    raise
            finally:
                old_mv.release()
                new_mv.release()

    # 4) Mandatory streaming roundtrip verification on disk (bounded RAM)
    fd, tmp_rebuilt = tempfile.mkstemp(prefix="ag47_delta_verify_", suffix=".apk")
    os.close(fd)
    try:
        apply_patch_files(old_path, out_path, tmp_rebuilt)
        if os.path.getsize(tmp_rebuilt) != target_size or _sha256_file(tmp_rebuilt) != target_sha:
            if os.path.exists(out_path):
                os.remove(out_path)
            raise RuntimeError("Delta patch self-verification FAILED (SHA-256 mismatch)!")
    finally:
        if os.path.exists(tmp_rebuilt):
            os.remove(tmp_rebuilt)

    elapsed = time.time() - t0
    patch_size = os.path.getsize(out_path)
    patch_sha = _sha256_file(out_path).hex()
    ratio = (patch_size / max(target_size, 1)) * 100.0
    return {
        "patchSize": patch_size,
        "targetSize": target_size,
        "baseSize": base_size,
        "copyBytes": copy_bytes,
        "insertBytes": insert_bytes,
        "ratioPct": round(ratio, 2),
        "savingsPct": round(100.0 - ratio, 2),
        "baseSha256": base_sha.hex(),
        "targetSha256": target_sha.hex(),
        "patchSha256": patch_sha,
        "elapsedSec": round(elapsed, 2),
    }


def _read_exact(stream, n: int, label: str) -> bytes:
    buf = bytearray()
    while len(buf) < n:
        chunk = stream.read(n - len(buf))
        if not chunk:
            raise ValueError(f"Truncated delta stream while reading {label}")
        buf.extend(chunk)
    return bytes(buf)


def apply_patch_bytes(old_bytes: bytes, patch_blob: bytes, max_output_bytes: int = MAX_TARGET_BYTES) -> bytes:
    if len(patch_blob) < 80 or patch_blob[:8] != MAGIC:
        raise ValueError("Invalid AG47BDP1 patch magic")
    if max_output_bytes <= 0 or max_output_bytes > MAX_TARGET_BYTES:
        raise ValueError(f"Invalid max_output_bytes budget: {max_output_bytes}")
    target_size = struct.unpack_from(">Q", patch_blob, 8)[0]
    if target_size <= 0 or target_size > max_output_bytes:
        raise ValueError(f"Unreasonable target APK size: {target_size} (limit={max_output_bytes})")
    base_sha = patch_blob[16:48]
    target_sha = patch_blob[48:80]

    actual_base_sha = sha256_bytes(old_bytes)
    if actual_base_sha != base_sha:
        raise ValueError(f"Base APK SHA-256 mismatch: expected {base_sha.hex()}, got {actual_base_sha.hex()}")

    out = bytearray()
    remaining_budget = target_size
    base_len = len(old_bytes)
    saw_end = False

    with gzip.GzipFile(fileobj=io.BytesIO(patch_blob[80:]), mode="rb") as gz:
        while True:
            op_b = gz.read(1)
            if not op_b:
                raise ValueError("Truncated delta stream: missing explicit OP_END")
            op = op_b[0]
            if op == OP_END:
                saw_end = True
                break
            if op == OP_COPY:
                old_off, length = struct.unpack(">QI", _read_exact(gz, 12, "OP_COPY args"))
                if old_off < 0 or length <= 0 or old_off > base_len or length > base_len - old_off:
                    raise ValueError(f"OP_COPY out of bounds (offset={old_off}, len={length}, baseLen={base_len})")
                if length > remaining_budget:
                    raise ValueError(f"OP_COPY exceeds remaining output budget (len={length}, remaining={remaining_budget})")
                remaining_budget -= length
                out.extend(old_bytes[old_off:old_off + length])
            elif op == OP_INSERT:
                length = struct.unpack(">I", _read_exact(gz, 4, "OP_INSERT length"))[0]
                if length <= 0 or length > MAX_INSERT_CHUNK_BYTES:
                    raise ValueError(f"OP_INSERT invalid chunk length: {length}")
                if length > remaining_budget:
                    raise ValueError(f"OP_INSERT exceeds remaining output budget (len={length}, remaining={remaining_budget})")
                remaining_budget -= length
                out.extend(_read_exact(gz, length, "OP_INSERT payload"))
            else:
                raise ValueError(f"Unknown opcode: {op}")

        if not saw_end:
            raise ValueError("Delta stream ended without OP_END")
        if gz.read(1):
            raise ValueError("Trailing data detected after OP_END in delta stream")

    if remaining_budget != 0 or len(out) != target_size:
        raise ValueError(f"Rebuilt size mismatch: expected {target_size}, got {len(out)}")
    if sha256_bytes(bytes(out)) != target_sha:
        raise ValueError("Rebuilt APK SHA-256 verification failed")
    return bytes(out)


def _sha256_file(path: str) -> bytes:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while True:
            chunk = f.read(65536)
            if not chunk:
                break
            h.update(chunk)
    return h.digest()


def apply_patch_files(old_path: str, patch_path: str, out_path: str, max_output_bytes: int = MAX_TARGET_BYTES) -> None:
    """Streaming file-to-file delta applier (bounded RAM; never loads full base or target APK into memory)."""
    if max_output_bytes <= 0 or max_output_bytes > MAX_TARGET_BYTES:
        raise ValueError(f"Invalid max_output_bytes budget: {max_output_bytes}")
    base_len = os.path.getsize(old_path)
    actual_base_sha = _sha256_file(old_path)

    try:
        with open(patch_path, "rb") as pf:
            header = _read_exact(pf, 80, "AG47BDP1 header")
            if header[:8] != MAGIC:
                raise ValueError("Invalid AG47BDP1 patch magic")
            target_size = struct.unpack_from(">Q", header, 8)[0]
            if target_size <= 0 or target_size > max_output_bytes:
                raise ValueError(f"Unreasonable target APK size: {target_size} (limit={max_output_bytes})")
            base_sha = header[16:48]
            target_sha = header[48:80]
            if actual_base_sha != base_sha:
                raise ValueError(f"Base APK SHA-256 mismatch: expected {base_sha.hex()}, got {actual_base_sha.hex()}")

            remaining_budget = target_size
            written_total = 0
            saw_end = False
            target_hasher = hashlib.sha256()

            with open(old_path, "rb") as bf, open(out_path, "wb") as out_f, gzip.GzipFile(fileobj=pf, mode="rb") as gz:
                while True:
                    op_b = gz.read(1)
                    if not op_b:
                        raise ValueError("Truncated delta stream: missing explicit OP_END")
                    op = op_b[0]
                    if op == OP_END:
                        saw_end = True
                        break
                    if op == OP_COPY:
                        old_off, length = struct.unpack(">QI", _read_exact(gz, 12, "OP_COPY args"))
                        if old_off < 0 or length <= 0 or old_off > base_len or length > base_len - old_off:
                            raise ValueError(f"OP_COPY out of bounds (offset={old_off}, len={length}, baseLen={base_len})")
                        if length > remaining_budget:
                            raise ValueError(f"OP_COPY exceeds remaining output budget (len={length}, remaining={remaining_budget})")
                        remaining_budget -= length
                        bf.seek(old_off)
                        rem = length
                        while rem > 0:
                            chunk = bf.read(min(rem, 65536))
                            if not chunk:
                                raise ValueError("Unexpected EOF reading base APK")
                            out_f.write(chunk)
                            target_hasher.update(chunk)
                            rem -= len(chunk)
                            written_total += len(chunk)
                    elif op == OP_INSERT:
                        length = struct.unpack(">I", _read_exact(gz, 4, "OP_INSERT length"))[0]
                        if length <= 0 or length > MAX_INSERT_CHUNK_BYTES:
                            raise ValueError(f"OP_INSERT invalid chunk length: {length}")
                        if length > remaining_budget:
                            raise ValueError(f"OP_INSERT exceeds remaining output budget (len={length}, remaining={remaining_budget})")
                        remaining_budget -= length
                        rem = length
                        while rem > 0:
                            chunk = _read_exact(gz, min(rem, 65536), "OP_INSERT payload")
                            out_f.write(chunk)
                            target_hasher.update(chunk)
                            rem -= len(chunk)
                            written_total += len(chunk)
                    else:
                        raise ValueError(f"Unknown opcode: {op}")

                if not saw_end:
                    raise ValueError("Delta stream ended without OP_END")
                if gz.read(1):
                    raise ValueError("Trailing data detected after OP_END in delta stream")

            if remaining_budget != 0 or written_total != target_size:
                raise ValueError(f"Rebuilt size mismatch: expected {target_size}, got {written_total}")
            if target_hasher.digest() != target_sha:
                raise ValueError("Rebuilt APK SHA-256 verification failed")
    except Exception:
        if os.path.exists(out_path):
            os.remove(out_path)
        raise


def main() -> None:
    if len(sys.argv) < 5:
        print("Usage:\n  apk_delta.py make <old.apk> <new.apk> <out.agdelta>\n  apk_delta.py apply <old.apk> <in.agdelta> <rebuilt.apk>")
        sys.exit(2)
    cmd = sys.argv[1]
    if cmd == "make":
        import json
        stats = make_patch(sys.argv[2], sys.argv[3], sys.argv[4])
        print(json.dumps(stats, indent=2))
    elif cmd == "apply":
        apply_patch_files(sys.argv[2], sys.argv[3], sys.argv[4])
        print("OK: Patch applied & verified SHA-256.")
    else:
        sys.exit(2)


if __name__ == "__main__":
    main()
