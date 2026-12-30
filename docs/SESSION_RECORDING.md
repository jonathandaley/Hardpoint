# Session recordings (T157)

With Settings > RECORD MATCHES on, every multiplayer session and every single-player match (T828) records
itself so a problem you noticed can be checked afterwards. It is written as you play: a match you quit
halfway is kept up to that point.

- **Where:** `~/.local/share/godot/app_userdata/Hardpoint/sessions/<date_time>/` on Linux
  (`%APPDATA%\Godot\app_userdata\Hardpoint\sessions\` on Windows). One folder per session (single player: per match),
  newest 3 kept (~15 MB per minute of a 5 v 5 per machine; a destroyed mech is written for one more second, T832).
- **What:** per-tick state of every mech (`server.jsonl` on the host, `client_<id>.jsonl` on a
  joiner), events, beacons, and a screenshot every 10 s (`*_<tick>.jpg`). A second match in the
  same session goes to `match2/`.
- **Reporting something:** copy the session folder from **each** machine into one folder (the host's
  and the joiner's files have different names), put it under `sessions_in/` in the project folder on the dev PC (git ignores it), and say
  roughly when it happened ("about 3 minutes in"). The agent cuts that window
  (`tools/session_window.py`) and runs the checks on it.

## Marking a moment: F9 (T556)

In a multiplayer match, press **F9** when something looks wrong ("MARKED" shows at the bottom). The
mark goes into the host's recording and log, and into your own if you record; say roughly when it
was and the agent cuts that window (`tools/session_window.py`). (The online server's recordings and
`tools/mine_sessions.py` were retired with it, T588; see the tag `online-archive`.)
