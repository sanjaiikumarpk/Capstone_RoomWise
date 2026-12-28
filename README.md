# RoomWise V1 – local run and validation
A static HTML, CSS and JavaScript app. No npm installation, Docker, database or backend required.
Only use synthetic meeting purposes. Reservations are stored per browser and per URL origin.
The local and Azure instances will not share reservations; the same deployed origin should retain its
existing browser storage across releases. No shared booking service, authentication or server-side booking metrics.

## Windows
1. Extract the ZIP, open the extracted directory, and open CMD there.
2. Verify Python 3 and Node.js 20+ are installed: `py --version`, `node --version`.
3. Run `node --test tests/logic.test.js`.
4. Run `py -m http.server 8000 --bind 127.0.0.1 --directory site`.
5. Open http://127.0.0.1:8000/ in the browser. Keep the CMD running.
   On Linux/macOS replace py with python3. No double-click/file:// mode is supported.
6. Stop the local server with Ctrl+C.

## Local acceptance checks
- Confirm dashboard loads and release shows 1.0.0 / local-starter.
- Book Cedar on a current/future date in the first slot. The active and total counts increase.
- Attempt the same room/date/slot: reject duplicate. Same slot in a different room should work.
- Cancel the first booking; filter by Cancelled; book its slot again. Refresh to verify persistence.
- Open /health.json and /version.json; confirm HTTP 200 and JSON content.
- Run the provided unit tests: all seven tests should pass. Capture evidence.

## File structure
- site/: deployable web root (index.html, styles.css, logic.js, app.js, health.json, version.json)
- tests/: Node built-in test runner tests (do not publish tests to web root)
- README.md: local steps
- .gitignore: avoids logs and temporary artifacts
Use the assignment brief for V2 requirements and Azure deployment tasks. The pipeline and IaC are intentionally not included.
