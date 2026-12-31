"""Synthetic ELF/ZIP regressions, no SDK or production files required."""
import importlib.util
from pathlib import Path
import struct
import tempfile
import unittest
import zipfile

spec = importlib.util.spec_from_file_location("pages", Path(__file__).with_name("check-android-native-pages.py"))
pages = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pages)


def elf(abi, alignment=0x4000, offset=0, vaddr=0):
    header = bytearray(128)
    header[:6] = b"\x7fELF\x02\x01"
    struct.pack_into("<H", header, 18, {"arm64-v8a": 183, "x86_64": 62}[abi])
    struct.pack_into("<Q", header, 32, 64)
    struct.pack_into("<HH", header, 54, 56, 1)
    struct.pack_into("<IIQQQQQQ", header, 64, 1, 5, offset, vaddr, 0, 0, 0, alignment)
    return header + b"VERS_1.23.2\x00"


def elf32(machine=40):
    header = bytearray(64)
    header[:6] = b"\x7fELF\x01\x01"
    struct.pack_into("<H", header, 18, machine)
    return bytes(header)


class NativePageTests(unittest.TestCase):
    def test_pt_load(self):
        self.assertEqual(pages.check_elf(elf("arm64-v8a"), "arm64-v8a"), [0x4000])
        with self.assertRaises(ValueError):
            pages.check_elf(elf("arm64-v8a", 0x1000), "arm64-v8a")
        with self.assertRaises(ValueError):
            pages.check_elf(elf("x86_64"), "arm64-v8a")
        with self.assertRaises(ValueError):
            pages.check_elf(elf("arm64-v8a", vaddr=4096), "arm64-v8a")
        with self.assertRaises(ValueError):
            pages.check_elf(b"\x7fELF", "arm64-v8a")

    def archive(self, bundle, broken=False, missing=False, compressed=False, misaligned=False, abis=None, phones=False, drop=None, arm32=None):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "artifact.zip"
            with zipfile.ZipFile(path, "w") as z:
                for abi in sorted(abis or pages.ABI64):
                    for lib in ("libapp.so", "libflutter.so", "libonnxruntime.so"):
                        if missing and abi == "x86_64" and lib == "libonnxruntime.so":
                            continue
                        if (abi, lib) == drop:
                            continue
                        name = ("base/" if bundle else "") + f"lib/{abi}/{lib}"
                        info = zipfile.ZipInfo(name)
                        if compressed:
                            info.compress_type = zipfile.ZIP_DEFLATED
                        if not bundle and not misaligned:
                            # Valid extra field pads the local data offset to 16 KiB.
                            pad = (-(z.fp.tell() + 30 + len(name))) % pages.PAGE
                            if pad < 4:
                                pad += pages.PAGE
                            info.extra = struct.pack("<HH", 0xCAFE, pad - 4) + bytes(pad - 4)
                        if abi in pages.ABI64:
                            z.writestr(info, elf(abi, 0x1000 if broken and lib == "libonnxruntime.so" else 0x4000))
                        else:
                            z.writestr(info, arm32 if arm32 is not None else elf32())
            return pages.check_archive(path, bundle, phones)

    def test_apk(self):
        self.assertTrue(self.archive(False))
        self.assertFalse(self.archive(False, broken=True))
        self.assertFalse(self.archive(False, missing=True))
        self.assertFalse(self.archive(False, compressed=True))
        self.assertFalse(self.archive(False, misaligned=True))

    def test_phone_apk(self):
        arm = {"arm64-v8a", "armeabi-v7a"}
        self.assertTrue(self.archive(False, abis=arm, phones=True))
        self.assertFalse(self.archive(False, abis=arm | {"x86_64"}, phones=True))
        self.assertFalse(self.archive(False, abis=arm | {"x86"}, phones=True))
        self.assertFalse(self.archive(False, abis={"arm64-v8a"}, phones=True))
        for abi in arm:
            self.assertFalse(self.archive(False, abis=arm, phones=True, drop=(abi, "libonnxruntime.so")))
        self.assertFalse(self.archive(False, abis=arm, phones=True, broken=True))
        # The folder name is not proof: another architecture or a stub must not pass as 32-bit ARM.
        for wrong in (elf("arm64-v8a"), elf32(3), b"", b"stub"):
            self.assertFalse(self.archive(False, abis=arm, phones=True, arm32=wrong))
        # Without the flag (store bundle, generated universal APK) x86_64 is still required.
        self.assertFalse(self.archive(False, abis=arm))

    def test_bundle(self):
        self.assertTrue(self.archive(True))
        self.assertFalse(self.archive(True, broken=True))
        self.assertFalse(self.archive(True, missing=True))


if __name__ == "__main__":
    unittest.main()
