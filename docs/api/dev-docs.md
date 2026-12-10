# Developer Guides (in the web app)

> **Status:** implemented 2026-12-04 (local only; not deployed yet) · Feature: F-49
> For the web. The app doesn't call these: they serve the guides you're reading.

The guides under `docs/api`, `docs/mobile` and `docs/business-rules.md` are served as they are, so the web shows them at **Developer guides** (`/dev-docs`). Each guide is split into sections: the text before the first `##` heading is **Overview**, then one per `##` heading. Anyone with `dev_docs.track` can mark a section done; the marks are shared by the whole team, with who marked it and when.

| Method | Path | Permission | Purpose |
|---|---|---|---|
| GET | `/dev-docs` | `dev_docs.view` | Groups (`api`, `mobile`, `reference`) with their guides, in menu order, and each guide's `sectionCount`, `doneCount`, `changedCount` |
| GET | `/dev-docs/:group/:name` | `dev_docs.view` | One guide: `title`, `trackable`, the whole file in `markdown`, and `sections` |
| PUT | `/dev-docs/:group/:name/sections/:key/done` | `dev_docs.track` | Mark done. Marking again takes the current text as read. Returns the section |
| DELETE | `/dev-docs/:group/:name/sections/:key/done` | `dev_docs.track` | Clear the mark. Returns the section |

```json
// GET /dev-docs/api/targets → sections[1]
{ "key": "app-implementation", "title": "App implementation", "markdown": "- **SO target card:** …",
  "done": { "by": { "id": "uuid", "name": "Mobile Dev" }, "at": "2026-12-04T09:00:00.000Z", "changed": false } }
```
- `name` and `key` are lowercase slugs (`readme`, `app-implementation`). A repeated heading gets `-2`, `-3`.
- `done` is `null` until marked. `changed: true` means the section's text changed after it was marked: read it again and mark it again.
- The changelog is `trackable: false`; marking its sections is `404`. A guide or section that isn't listed is `404`; a malformed name is `400`.
- Renaming a heading changes its key, so its old mark no longer shows.
