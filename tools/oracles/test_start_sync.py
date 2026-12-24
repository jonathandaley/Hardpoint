"""Self-check for start_sync (red / green). Run from the repo root: python3 -m tools.oracles.test_start_sync"""
from . import start_sync as o

A = ["Mech_0_0", False, False, False, True, False, 1]
B = ["Mech_r0_s1", False, False, False, True, False, 1]
STUCK = ["Mech_0_0", False, False, True, False, True, 0]
assert o.compare([[A], [B]], [[A], [B]]) is None
assert "staged" in o.compare([[A], []], [[STUCK], []])
assert "on the server Mech_0_0" in o.compare([[A, B], []], [[B], []])
assert "is missing, on the server Mech_r0_s1" in o.compare([[A, B], []], [[A], []])
assert "dropping is True" in o.compare([[A], []], [[["Mech_0_0", False, True, True, False, True, 0]], []])
assert o.compare([[["Mech_0_0", True, False, True, False, True, 0]], []], [[["Mech_0_0", True, False, False, False, False, 1]], []]) is None
print("start_sync self-test OK")
