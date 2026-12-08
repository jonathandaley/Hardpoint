"""Self-check for ammo_desync: a live mech's post-settle ammo gap fails; the same gap on a mech
that is dead on the server is not compared (chaos_58 / chaos_60: its refilling guns tick on after
death while the syncs stop). Run: python3 -m tools.oracles.test_ammo_desync
"""
from . import base, ammo_desync


def _ctx(hp_after_death):
    def snap(peer, t, ammo, hp):
        return {"tick": t, "mech_id": "Mech_0_0", "peer": peer, "owner": 7, "ammo": {"0": ammo}, "health": hp}
    server = base.PeerLog("server", [snap(1, t, 10 + (t > 200), 100.0 if t < 150 else hp_after_death)
                                     for t in range(400)],
                          [{"tick": 50, "type": "fired", "mech_id": "Mech_0_0"}])
    client = base.PeerLog("client_1", [snap(7, t, 10, 100.0) for t in range(400)], [])
    return {"primary": {"server": server, "client_1": client}, "thresholds": {}}


def main():
    assert ammo_desync.run(_ctx(100.0))["verdict"] == base.FAIL, "a live mech's lasting gap must fail"
    assert ammo_desync.run(_ctx(0.0))["verdict"] == base.PASS, "a dead mech's ammo is not compared"
    print("test_ammo_desync: ok")


if __name__ == "__main__":
    main()
