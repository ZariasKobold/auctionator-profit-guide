# CLAUDE.md: Auctionator Profit Guide

A plugin for Auctionator on WoW Forever that finds profitable flips. The plan is in `DESIGN.md`. Its own git repo (https://github.com/ZariasKobold/auctionator-profit-guide), living inside the Wow Mods folder next to Adventure Guide Forever (whose repo ignores this folder).

## Files

| File | What it is |
|---|---|
| `AuctionatorProfitGuide_Forever.toc` / `.toc` | Both list the same files (a test checks). The version lives only in their `## Version:` line. |
| `Core.lua` | Namespace `APG`, saved variables (`AuctionatorProfitGuideDB`), `/apg` command table, secret-value helpers. |
| `Probe.lua` | `/apg probe`: captures API availability and returned values as plain-text lines in `AuctionatorProfitGuideDB.probe`. |
| `tests/test_probe.py` | Loads the real Lua in Lua 5.1 with stubbed WoW API. |

## Commands

```
python -m venv .venv
.venv\Scripts\python.exe -m pip install lupa
.venv\Scripts\python.exe -m unittest discover tests     # must pass before any change is done
```

## Rules

- **Auctionator's source is off limits.** Its repo has an AGENTS.md asking AI tools not to use the repository as a reference. Use only the public `Auctionator.API.v1` and what the probe reports. Don't read or copy files from the Auctionator addon folder.
- **No automated buying.** The addon finds and ranks; every purchase is the player's click.
- Same coding rules as Adventure Guide Forever: Lua 5.1 only, every file starts `local ADDON, APG = ...`, allowed globals listed at the top of `Core.lua` (a test fails on new ones), guard API returns with `APG:Readable` / `APG:IsUsable`, one event frame per module with a handler table, saved variables only from `ADDON_LOADED` on.
- The probe never stores raw API values (a secret can't be saved), only text from `Probe.Describe`.

## Forever market facts

- Rulesets, not realms: each ruleset plus faction is one market (Auctionator's price DB keys look like `PvP Alliance`).
- Faction houses take 5%, the neutral house 15% (from guides; the probe measures it from sale invoices).
- Full scan works, once per 15 minutes.

## Git and versioning

Conventional commits. Run the tests before committing. For a release: bump `## Version:` in both TOCs, commit, tag `vX.Y.Z`, push the tag, and build the zip with
`git archive --format=zip --prefix=AuctionatorProfitGuide/ -o AuctionatorProfitGuide-vX.Y.Z.zip vX.Y.Z`.
