# Tools

Python 3.10+ with `lupa` for the tests (`python -m pip install lupa`). Run everything from the addon folder.

| Tool | What it does |
|---|---|
| `wowhead/extract_market.js` | Runs in a normal browser on wowhead.com. Reads recipes from each profession's page, and who sells each item on a Wowhead item list. Saves progress in the browser and stops at Wowhead's human verification. **Never automate past that.** Instructions are at the top of the file. |
| `build_data.py` | Turns `wowhead/vendors.json` and `wowhead/recipes.json` into `Data/Generated/Vendors.lua` and `Recipes.lua`. Both inputs are optional. Reports anything it couldn't read. |
| `lua_writer.py` | Writes Python data as tidy Lua tables (shared with Adventure Guide Forever). |

Never edit `Data/Generated/` by hand.

Wowhead's page data isn't documented, so the first real run of the extractor may need its field names adjusted. `build_data.py` lists any entries it couldn't read.
