"""Self-check for parity's death rule: a death a logging client never saw fails; a death just after
the client left for the menus (chaos_62) is not judged. Run: python3 -m tools.oracles.test_parity
"""
from . import base, parity


def _ctx(client_ticks, seen):
    snap = lambda t, peer: {"tick": t, "mech_id": "Mech_0_0", "peer": peer, "owner": 0, "health": 100.0 if t < 500 else 0.0}
    server = base.PeerLog("server", [snap(t, 1) for t in range(1000)], [{"tick": 500, "type": "died", "mech_id": "Mech_0_0"}])
    client = base.PeerLog("client_1", [snap(t, 7) for t in client_ticks],
                          [{"tick": 505, "type": "died_seen", "mech_id": "Mech_0_0"}] if seen else [])
    return {"primary": {"server": server, "client_1": client}, "thresholds": {}}


def main():
    there = list(range(1000))
    assert parity.run(_ctx(there, True))["verdict"] == base.PASS
    assert parity.run(_ctx(there, False))["verdict"] == base.FAIL, "a logging client that missed a death fails"
    away = list(range(494)) + list(range(800, 1000))  # left 6 ticks before the death, back at 800
    assert parity.run(_ctx(away, False))["verdict"] != base.FAIL, "a client away at the death is not judged on it"
    print("test_parity: ok")


if __name__ == "__main__":
    main()
