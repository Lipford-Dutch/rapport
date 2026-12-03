# rapport

A self-hosted, open-source web CRM for any business, shaped to an industry by a pack: a folder
of plain files that sets the pipeline stages, custom fields and templates. No
trade is built in. Install the auto-dealer pack and it is a dealership CRM;
write your own pack and it is yours.

**Status:** early. The app installs and runs; CRM features arrive milestone by milestone. The build plan is [docs/PLAN.md](docs/PLAN.md).

## Run it

Needs Ruby 3.4 (see `.ruby-version`) with the usual tools for building native gems, and nothing else: no Node, no Redis, no database server.

```bash
bin/setup    # installs gems, prepares the database, starts the app on http://localhost:3000
```

New to Rails? Start with [docs/RAILS.md](docs/RAILS.md).

## License

MIT
