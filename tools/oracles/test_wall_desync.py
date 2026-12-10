"""Self-check for wall_desync (T663): a client whose wall shows up a few ticks after the server's (RPC latency) and
goes a few ticks later passes; one built at its own spot (1 m off), one turned 0.2 rad, one kept after the server
dropped it, and a run where no wall ever went up fail. T674: two walls at once -- both copied passes, the second
missing fails; a run asking for two at once (wall_min_count 2) with only one ever up fails. Run: python3 -m tools.oracles.test_wall_desync
"""
from . import base, wall_desync

UP, DOWN = 200, 680
WALL = [10.0, 1.55, -4.0, 0.3, 3.9]
WALL2 = [14.0, 1.55, -1.0, 1.8, 3.9]


def _ctx(client_wall, lag=5, client_down=None, server_wall=True, server_walls=None, need=1):
    def snap(peer, t, w):
        return {"tick": t, "mech_id": "Mech_0_1", "peer": peer, "owner": 7, "wall": w}
    down = DOWN + lag if client_down is None else client_down
    sw = server_walls or [WALL]
    cw = client_wall if client_wall and isinstance(client_wall[0], list) else [client_wall]
    server = base.PeerLog("server", [snap(1, t, [list(w) for w in sw] if server_wall and UP <= t < DOWN else [])
                                     for t in range(900)], [])
    client = base.PeerLog("client_1", [snap(7, t, [list(w) for w in cw] if server_wall and UP + lag <= t < down else [])
                                       for t in range(900)], [])
    return {"primary": {"server": server, "client_1": client}, "thresholds": {"wall_min_count": need}}


def main():
    assert wall_desync.run(_ctx(WALL))["verdict"] == base.PASS, "a late-by-latency copy at the same spot must pass"
    off = list(WALL)
    off[0] += 1.0
    assert wall_desync.run(_ctx(off))["verdict"] == base.FAIL, "a wall 1 m off must fail"
    turned = list(WALL)
    turned[3] += 0.2
    assert wall_desync.run(_ctx(turned))["verdict"] == base.FAIL, "a wall turned 0.2 rad must fail"
    assert wall_desync.run(_ctx(WALL, client_down=DOWN + 120))["verdict"] == base.FAIL, "a wall kept 2 s too long must fail"
    assert wall_desync.run(_ctx(WALL, server_wall=False))["verdict"] == base.FAIL, "a run with no wall must fail"
    two = [WALL, WALL2]
    assert wall_desync.run(_ctx(two, server_walls=two, need=2))["verdict"] == base.PASS, "two walls copied must pass"
    assert wall_desync.run(_ctx([WALL], server_walls=two))["verdict"] == base.FAIL, "the second wall missing must fail"
    assert wall_desync.run(_ctx(WALL, need=2))["verdict"] == base.FAIL, "asked for two at once, one only must fail"
    print("test_wall_desync: ok")


if __name__ == "__main__":
    main()
