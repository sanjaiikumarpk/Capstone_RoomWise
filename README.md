# RoomWise V2 – local run and validation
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
- Confirm dashboard loads and release shows 2.0.0 / local-starter.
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
Use the assignment brief for V2 requirements. Terraform infrastructure is defined in `infra/`; CI and the gated Azure deployment workflow are defined under `.github/workflows/`.

## V2 attendee counts

RoomWise 2.0.0 adds attendee counts to new reservations. The room capacities are:

- Cedar: 6 attendees
- Maple: 12 attendees
- Oak: 20 attendees

Attendee counts must be positive whole numbers and cannot exceed the selected room's capacity. Validation occurs in the application booking logic as well as in the form.

The existing `roomwise-reservations-v1` localStorage key is preserved. Existing V1 bookings without an attendee count remain available and display `Not recorded`. V2 bookings save `attendeeCount` in their existing booking structure.

## CI/CD deployment

The existing `RoomWise CI` workflow validates the application and publishes the commit-specific artifact `roomwise-release-<commit-sha>`. The `RoomWise CI/CD` workflow waits for a successful CI push run on `main`, downloads that exact artifact, and requires approval through the GitHub Environment named `production` before requesting an Azure OIDC token.

Configure these GitHub repository variables using the trainer-provided values:

- `AZURE_CLIENT_ID`: client ID of the approved user-assigned managed identity used for GitHub OIDC authentication
- `AZURE_TENANT_ID`
- `AZURE_SUBSCRIPTION_ID`
- `AZURE_RESOURCE_GROUP`: `RG-Birlasoft09`
- `AZURE_VM_NAME`: `sanjaipk-roomwise-bs09-vm`
- `RELEASE_STORAGE_ACCOUNT`: `sanjaipkroomwisestorage`
- `RELEASE_CONTAINER`: `roomwise-releases`
- `AZURE_VM_MANAGED_IDENTITY_CLIENT_ID`: the same client ID as `AZURE_CLIENT_ID` (`7676e3ec-cf42-4323-a707-c7f4726eb6ff`), used by the VM for Blob runtime access

Configure the `production` environment with required reviewers before enabling deployments. Its approval job is separate from the OIDC-enabled deployment job so the existing main-ref federated subject remains in effect. The deployment workflow does not create permissions; the GitHub OIDC identity needs authorized Blob data-plane upload/read access and VM Run Command permission. Missing permissions must be resolved by the trainer; do not add credentials or role assignments through this repository.

Release blobs are immutable and named `roomwise-<commit-sha>.zip` and `roomwise-<commit-sha>.zip.sha256`. The container remains private. The VM downloads through its attached user-assigned managed identity. Nginx serves `/var/www/roomwise/current`, which points to a versioned release under `/var/www/roomwise/releases/`.

The Ansible playbook contains a migration that copies the existing web-root assets into an `ansible-bootstrap` release before creating `current` and changing the Nginx root. Review the live root and Nginx configuration before running that migration; it has not been run as part of CI/CD implementation.

### Deployment evidence

Capture the successful `RoomWise CI` run and its artifact name; the artifact ZIP listing and matching SHA-256 check; the `RoomWise CI/CD` run showing the successful CI run ID, `production` approval, and Azure login; the private Blob names/properties; and the VM deployment record in `/var/log/roomwise-deployments.log`. Verify the homepage, required static assets, `/health.json`, and `/version.json` commit from the VM or through an approved tunnel. Exercise rollback only against a controlled test release or after a separately approved production test. Do not include tokens, key material, or secret values in evidence.
