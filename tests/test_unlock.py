#!/usr/bin/python3
"""Offline tests: the unlock logic against a simulated modem. Needs no hardware."""
import hashlib
import importlib.machinery
import importlib.util
import pathlib
import struct
import sys
import unittest

sys.dont_write_bytecode = True
PATH = str(pathlib.Path(__file__).resolve().parent.parent / "dw5934e-fcc-unlock")
loader = importlib.machinery.SourceFileLoader("unlock", PATH)
u = importlib.util.module_from_spec(importlib.util.spec_from_loader("unlock", loader))
loader.exec_module(u)
u.syslog.syslog = lambda *_: None

MCFG, IMEI = "FDE2.F0.0.0.1.2.OP.002", "123456789012345"
OK, BAD = struct.pack("<HH", 0, 0), struct.pack("<HH", 1, 1)


class Modem:
    def __init__(self, apps="062", foxap=True):
        self.apps, self.foxap, self.unlocked = apps, foxap, False
        self.cids, self.auths = {}, 0

    def send(self, f):
        service, cid = f[4], f[5]
        ctl = service == 0
        fmt = "<BBHH" if ctl else "<BHHH"
        _, txn, msg, _ = struct.unpack_from(fmt, f, 6)
        body, t = f[6 + struct.calcsize(fmt):], {}
        while body:
            k, n = struct.unpack_from("<BH", body)
            t[k], body = body[3:3 + n], body[3 + n:]
        out, result = b"", OK
        if ctl and msg == 0x22:
            if t[1][0] == 0xE4 and not self.foxap:
                result = struct.pack("<HH", 1, 31)
            else:
                self.cids[t[1][0]] = 7
                out = u.tlv(1, t[1] + b"\x07")
        elif ctl and msg == 0x23:
            assert self.cids.pop(t[1][0]) == t[1][1]
        else:
            assert self.cids[service] == cid
            if (service, msg) == (0xE3, 0x555E):
                out = u.tlv(1, {0: MCFG, 2: self.apps}[t[1][0]].encode())
            elif (service, msg) == (0x02, 0x25):
                out = u.tlv(0x11, IMEI.encode())
            elif (service, msg) == (0xE4, 0x5571):
                self.auths += 1
                salt, got = t[1][:4], t[1][4:].decode()
                want = hashlib.md5(b"FDE2.F0.0.0.1.2" + self.apps.encode() +
                                   IMEI.encode() + salt + b"FDE2").hexdigest()
                self.unlocked = got == want and t[2] == b"0"
                result = OK if self.unlocked else BAD
            else:
                raise AssertionError(f"unexpected message {service:#x} {msg:#x}")
        tlvs = u.tlv(2, result) + out
        sdu = struct.pack(fmt, 1 if ctl else 2, txn, msg, len(tlvs)) + tlvs
        return struct.pack("<BHBBB", 1, len(sdu) + 5, 0x80, service, cid) + sdu


class Tests(unittest.TestCase):
    def run_unlock(self, modem):
        qmi = u.Qmi(modem.send)
        try:
            u.unlock(qmi)
        finally:
            qmi.release()
            self.assertEqual(modem.cids, {}, "a QMI client was not released")

    def test_unlock(self):
        m = Modem()
        self.run_unlock(m)
        self.assertTrue(m.unlocked)
        self.assertEqual(m.auths, 1)

    def test_no_foxap_service(self):
        m = Modem(foxap=False)
        with self.assertRaisesRegex(u.UnlockError, "QMI error 31"):
            self.run_unlock(m)

    def test_old_firmware_is_not_tried(self):
        m = Modem(apps="046")
        with self.assertRaisesRegex(u.UnlockError, "too old"):
            self.run_unlock(m)
        self.assertEqual(m.auths, 0)

    def test_broken_replies(self):
        good = Modem().send(u.build(0, 0, 1, 0x22, u.tlv(1, b"\xe3")))
        u.parse(good, 0, 0, 1, 0x22)
        for n in range(len(good)):
            with self.assertRaises(u.UnlockError):
                u.parse(good[:n], 0, 0, 1, 0x22)
        with self.assertRaises(u.UnlockError):
            u.parse(good, 0, 0, 2, 0x22)

    def test_frame_bytes(self):
        self.assertEqual(u.build(0, 0, 1, 0x22, u.tlv(1, b"\xe4")).hex(),
                         "010f0000000000012200040001" + "0100e4")


if __name__ == "__main__":
    unittest.main()
