# Rails in rapport

A short map for contributors who have not worked in Rails before. rapport is a
Rails 8.1 app used the way Rails ships, so the
[Rails Guides](https://guides.rubyonrails.org) apply as written.

## Where things live

| Path | What is there |
|---|---|
| `app/models/` | Records and their rules. Business logic goes here or in plain Ruby objects, never in controllers or views. |
| `app/controllers/` | One controller per resource; thin, they call models. |
| `app/views/` | ERB templates. `layouts/application.html.erb` is the page frame. |
| `app/helpers/` | View helpers, such as `icon` in `icons_helper.rb`. |
| `app/assets/stylesheets/` | Plain CSS, no build step. `tokens.css` holds every color, size and font token; other files use only its variables. |
| `app/assets/fonts/`, `app/assets/images/icons/` | Hanken Grotesk and the Lucide icons, each with its licence. |
| `app/javascript/` | Stimulus controllers, loaded through import maps (`config/importmap.rb`). No Node. |
| `config/routes.rb` | Every URL the app answers. |
| `config/database.yml`, `config/storage.yml` | Databases and uploads; both sit under `RAPPORT_DATA` (`lib/rapport/data_dir.rb`). |
| `db/migrate/`, `db/schema.rb` | Schema changes and the schema they produce. |
| `lib/rapport/` | Code that is not a web concern: the CLI dispatcher (`cli.rb`) and the version (`version.rb`). |
| `bin/rapport` | The command line; add a command in `lib/rapport/cli.rb`. |
| `test/` | Minitest: `models/`, `controllers/`, `helpers/`, `lib/`, `system/` (headless Chrome) and `fixtures/`. |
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
