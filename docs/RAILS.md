# Rails in rapport

A short map for contributors who have not worked in Rails before. rapport is a
Rails 8.1 app used the way Rails ships, so the
[Rails Guides](https://guides.rubyonrails.org) apply as written.

## Where things live

| Path | What is there |
|---|---|
| `app/models/` | Records and their rules (`User`, `Session`, `ApiToken`, `ApiIdempotencyKey`, `Contact`, `Company`, `Pipeline`, `Stage`, `Deal`, `DealStageChange`, `Activity`, `Task`, `CustomField`, `Tag`, `Tagging`, `InstalledPack`, `SavedView`, `MessageTemplate`, `TaskSchedule`, `ScheduleRun`, `DomainEvent`, `Webhook`, `WebhookDelivery`, `InboundWebhook`, the `Link*` and `LinkedRecord` models for connected apps; `WorkspaceSetting`, one install-wide value per key, such as the currency and the business name and phone; `MergedRecord`, the map from a merged contact's or company's old id to the record it went into, so old links and lookups still land; `DismissedDuplicate`, a pair marked "Not duplicates"), plain Ruby objects (`Page`, `DealBoard`, `Today`, `BulkEdit`, `RecordMerge`, `RecordErase`, `LostReasons`, `TemplateChoices`, `TaskCalendar`), and shared concerns (`Archivable`, `Trackable`, `HasCustomFields`, `HasOwner`, `HasFiles`, `HasPicture`, `Taggable`, `Searchable`, `DuplicateDetectable`, `EmitsDomainEvents`). Business logic goes here or in plain Ruby objects, never in controllers or views. |
| `app/controllers/` | One controller per resource plus `ApiTokensController`, `DiscoveryController`, `McpController`, `Api::V1::*`, `LinkApi::*` (connected apps), and shared concerns (`Authentication`, `TokenAuthentication`, `InlineEditable`, `RecordListable`, `CsvStreaming`, `PipelineSelectable` for the `?pipeline=` select, `PipelineEditor`, `DuplicateWarning`); thin, they call models. Settings: `SettingsController` is the `/settings` page of sections (the list lives in `SettingsHelper`), `GeneralSettingsController` the owner-only General page; Users, Custom fields, Pipelines, Packs, API & Agents, Webhooks and Connected apps keep their own controllers. `DuplicatesController` is the duplicates page, over `lib/rapport/duplicates_finder.rb`. `SearchController` and `ImportsController` call `lib/rapport/`. |
| `app/views/` | ERB templates. `layouts/application.html.erb` is the app shell, `layouts/auth.html.erb` is for sign-in and setup, and `shared/` holds reusable shell, heading, table, list controls, custom fields, tags, inline edit, detail and workspace partials; `activities/_timeline` and `tasks/_linked` render on any record page. |
| `app/helpers/` | View helpers, such as `icon` (`icons_helper.rb`), sidebar navigation (`navigation_helper.rb`), custom fields and tags (`custom_fields_helper.rb`), avatars, dates, and sorting (`application_helper.rb`). |
| `app/assets/stylesheets/` | Plain CSS, no build step. `tokens.css` holds every color, size and font token; other files use only its variables. |
| `app/assets/fonts/`, `app/assets/images/` | Hanken Grotesk, Lucide icons (`icons/`), and rapport logos (`logo/`), each with its licence. |
| `app/javascript/` | Stimulus controllers in `app/javascript/controllers/` (`shortcuts`, `drawer`, `theme`, `menu`, `board` for the deal board's drag and drop, `filters` and `list-filter` for typed filter rows, `combobox` for record pickers, `search` for the search dialog, `import-mapping`, `duplicate-check`, `merge-variables` for the template form, `settings-nav` and more), each imported and registered by hand in `controllers/index.js`; `test/javascript_controllers_test.rb` fails when one is missing. Loaded through import maps (`config/importmap.rb`). No Node. |
| `app/jobs/` | Background jobs, run by Solid Queue: webhook delivery and release of deliveries held while a webhook was paused, connected-app deliveries and pulls, and the daily job that emits rotting and due-task events and prunes old events and delivery logs. |
| `config/routes.rb` | Every URL the app answers. |
| `config/database.yml`, `config/storage.yml` | Databases and uploads; both sit under `RAPPORT_DATA` (`lib/rapport/data_dir.rb`). |
| `db/migrate/`, `db/schema.rb`, `db/seeds.rb` | Schema changes, the schema they produce, and the idempotent seed that installs the general pack. |
| `lib/rapport/` | Code that is not a web concern: the CLI dispatcher (`cli.rb`), one file per CLI command (`cli/*.rb`, with `local_mode.rb` for the local and remote rule), the shared record layer (`records.rb`, `records/`), the stdio MCP server (`mcp/`), the REST API's OpenAPI and skill documents (`api/`), `packs/` (pack loader, validator, installer, exporter, first-run install), `views/` (`Query`, `FilterApplier`, `Tokens` for `@me` and `@today`, `FieldTypes` and `FilterValues` for typed filters, `Columns` for the column chooser, `PipelineViews`), `search.rb` and `search/` (the FTS5 index and the "matched in" explainer), `duplicates_finder.rb` (likely duplicate pairs for the duplicates page), `reports/` (the summary, its tables and the drill-down to deals), `templates/` (the renderer, its variables, custom values and the business setting), `money.rb` (the workspace currency), `webhooks/` (delivery, signing, the address guard and inbound leads), `link/` (Link v1 for connected apps), `backup/` (backup archive writer, reader and restorer), `settings.rb` (settings read from the environment), `importer/` (CSV file, mapping, matcher, preview, runner, deal outcome, export, upload; see `docs/IMPORT.md`), `data_dir.rb`, and `version.rb`. |
| `Dockerfile`, `compose.yml`, `.env.example` | The production image and how to run it; see `docs/DEPLOY.md`. |
| `packs/` | Installable industry packs (`packs/general/` is installed by default); see `docs/PACKS.md`. |
| `bin/rapport` | The command line; add a command by adding a file under `lib/rapport/cli/`. |
| `test/` | Minitest: `models/`, `controllers/`, `helpers/`, `lib/`, `system/` (headless Chrome), `fixtures/`, and `golden/` JSON snapshots. |
| `storage/` | Databases and uploads when `RAPPORT_DATA` is unset. Ignored by git. |

## Where the data goes

`RAPPORT_DATA` is the directory for every SQLite database and uploaded file.
Unset, it is `storage/` in the app. Set it to keep data elsewhere, for example
`RAPPORT_DATA=~/rapport-data bin/dev`.

## The five commands

```bash
bin/setup                  # install gems, prepare the database, start the server
bin/dev                    # run the app on http://localhost:3000
bin/rails test             # the unit and controller tests (bin/rails test:system for the browser tests)
bin/rails generate ...     # a model, migration or controller where Rails expects it
bash scripts/accept.sh     # the full gate: lint, security scan, all tests, CLI checks
```

System tests need Chrome or Chromium. Where only Chromium is installed it is
found on `PATH`; set `CHROME_BIN` (and `CHROMEDRIVER_BIN`) to point elsewhere.
