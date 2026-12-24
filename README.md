# am2plex — Apple Music to Plex

Import play counts, skip counts, last-played and last-skipped dates, and track and album ratings from an Apple Music library export into a copy of your Plex database.

## Install

Use Ruby 3.2 or later. From a checkout:

```sh
gem build am2plex.gemspec
gem install ./am2plex-*.gem
am2plex --version
```

To work on the code, run `bundle install` and use `bundle exec am2plex`.

## Prepare the files

1. In Music, choose **File → Library → Export Library…** and save the XML.
2. Stop Plex Media Server before copying its database. Keep an untouched backup and use a separate working copy for the import. If Plex has pending SQLite journal files, use a consistent database backup rather than copying the main file alone.
3. Copy [the example config](config/config.yml) alongside the XML and working database. Update the paths and import settings.

By default, `am2plex` looks for `config.yml` in the current directory, then `config/config.yml`. Use `--config PATH` to choose another file. Relative paths in the YAML are resolved from that file's directory.

| Setting | Purpose |
| --- | --- |
| `library` | Apple Music library export. Defaults to `apple-music.xml`. |
| `database` | Working copy of the Plex database. Defaults to `plexdb.sqlite`. |
| `minimum_plays`, `minimum_skips` | A track qualifies if it meets either threshold. Defaults to 3 plays and 2 skips. The thresholds also apply to tracks with ratings. |
| `default_date` | Fallback when a track has neither a play or skip date nor a modified date. Use `YYYY-MM-DD`. |
| `account_id`, `device_id` | Account that receives the history and device attributed to imported plays. A dry run lists IDs found in the database's play history. |
| `import_plays`, `import_skips`, `import_track_ratings`, `import_album_ratings` | Enable each type of import independently. All default to `true`. |
| `artist_mapping`, `album_mapping`, `track_mapping` | Optional JSON files mapping Apple Music names to Plex names. Defaults to the corresponding `*_mapping.json` filenames next to the config. |

## Preview and refine matches

```sh
am2plex --config config/config.yml --dry-run
```

A dry run opens the Plex database read-only and writes `missing_tracks.json`, `missing_albums.json`, and `missing_artists.json` in the current directory. Keep any existing copies of those reports you want to retain.

The importer considers tracks with local file paths and skips Apple Music streaming tracks. It first looks for a unique matching file path. For mirrored libraries with a `Media/Music` directory on both sides, it compares paths below that directory. If the path fails to identify a track, it compares normalized album and track titles. Artist and track number can resolve ties. Tracks with unresolved ties appear in the missing reports.

Use those reports as starting points for mapping files. Move a copy beside your config, rename it to the corresponding `*_mapping.json`, and change the values to the names used in Plex. For example, an artist mapping could contain `{"Jay Z": "JAY-Z"}`. Artist mappings help resolve ties during title matching. Album and track mappings change the names used for that lookup.

## Import

```sh
am2plex --config config/config.yml
```

Check the selected account and device in the config, then confirm the prompt. The import adds plays and skips to the database's existing counts. Running it twice against the same copy adds those counts twice. Start from the untouched backup if you need to repeat an import with different settings.

With Plex stopped, replace its database with the updated copy at the original path, retaining the original filename and permissions. Start Plex and check that history and ratings appear under the intended account.

## Run the checks

```sh
bundle exec rubocop
bundle exec ruby -Ilib test/import_test.rb
```
