#!/usr/bin/env python3
"""Reject missing/misaligned native binaries in APKs and AABs (Android 16 KiB)."""
import argparse
import re
import struct
import sys
import zipfile

PAGE = 16384
ABI64 = {"arm64-v8a", "x86_64"}
NATIVE = re.compile(r"^(?:[^/]+/)?lib/([^/]+)/([^/]+\.so)$")


def check_elf(data, abi):
    if len(data) < 64 or data[:5] != b"\x7fELF\x02" or data[5] not in (1, 2):
        raise ValueError("not a valid ELF64 header")
    endian = "<" if data[5] == 1 else ">"
    # e_machine identifies the ABI, not just a directory name.
    if struct.unpack_from(endian + "H", data, 18)[0] != {"arm64-v8a": 183, "x86_64": 62}[abi]:
        raise ValueError("ELF machine does not match ABI")
    phoff = struct.unpack_from(endian + "Q", data, 32)[0]
    entsize, count = struct.unpack_from(endian + "HH", data, 54)
    if entsize < 56 or not count or phoff + entsize * count > len(data):
        raise ValueError("invalid ELF program headers")
    alignments = []
    for index in range(count):
        kind, _, offset, vaddr, _, filesz, memsz, alignment = struct.unpack_from(
            endian + "IIQQQQQQ", data, phoff + index * entsize
        )
        if kind != 1:  # PT_LOAD
            continue
        if (alignment < PAGE or alignment & (alignment - 1)
                or offset % PAGE != vaddr % PAGE
                or filesz > memsz or offset + filesz > len(data)):
            raise ValueError(f"invalid PT_LOAD alignment/segment: {alignment:#x}")
        alignments.append(alignment)
    if not alignments:
        raise ValueError("no PT_LOAD segments")
    return alignments


def check_archive(path, bundle=False):
    errors = []
    found = {abi: set() for abi in ABI64}
    with zipfile.ZipFile(path) as archive, open(path, "rb") as raw:
        seen = set()
        for member in archive.infolist():
            match = NATIVE.fullmatch(member.filename)
            if not match:
                continue
            abi, lib = match.groups()
            if abi not in ABI64:
                # Still prohibit the unused Java/JNI binding in all ABIs.
                if lib == "libonnxruntime4j_jni.so":
                    errors.append(f"{member.filename}: unexpected Java runtime")
                continue
            if member.filename in seen:
                errors.append(f"{member.filename}: duplicate ZIP member")
            seen.add(member.filename)
            if lib == "libonnxruntime4j_jni.so":
                errors.append(f"{member.filename}: unexpected Java runtime")
            found[abi].add(lib)
            try:
                data = archive.read(member)
                alignments = check_elf(data, abi)
                # The selected official AAR exports this ELF symbol version.
                # Runtime code also checks OrtEnv.version before inference.
                if lib == "libonnxruntime.so" and b"VERS_1.23.2\x00" not in data:
                    raise ValueError("unexpected ONNX Runtime symbol version")
                if not bundle:
                    # The APK must use direct, aligned native-library loading.
                    if member.compress_type != zipfile.ZIP_STORED:
                        raise ValueError("native library compressed in APK")
                    raw.seek(member.header_offset)
                    header = raw.read(30)
                    if len(header) != 30 or header[:4] != b"PK\x03\x04":
                        raise ValueError("invalid ZIP local header")
                    name_len, extra_len = struct.unpack_from("<HH", header, 26)
                    if (member.header_offset + 30 + name_len + extra_len) % PAGE:
                        raise ValueError("APK ZIP data offset is not 16 KiB aligned")
                print(f"PASS {member.filename}: {', '.join(hex(a) for a in alignments)}")
            except (ValueError, struct.error) as exc:
                errors.append(f"{member.filename}: {exc}")
        for abi, libs in found.items():
            for lib in ("libapp.so", "libflutter.so", "libonnxruntime.so"):
                if lib not in libs:
                    errors.append(f"{abi}: missing required {lib}")
    for err in errors:
        print(f"FAIL {err}", file=sys.stderr)
    return not errors


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("artifact")
    parser.add_argument("--bundle", action="store_true", help="AAB: check ELF; generated APK ZIP alignment is separate")
    args = parser.parse_args()
    try:
        return 0 if check_archive(args.artifact, args.bundle) else 1
    except (OSError, ValueError, zipfile.BadZipFile) as exc:
        print(f"FAIL archive: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
