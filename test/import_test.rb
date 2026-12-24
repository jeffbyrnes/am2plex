# frozen_string_literal: true

require 'am2plex'
require 'digest'
require 'fileutils'
require 'minitest/autorun'
require 'open3'
require 'tmpdir'

class ImportTest < Minitest::Test
  PLEX_SCHEMA = <<~SQL
    CREATE TABLE metadata_items (
      id INTEGER PRIMARY KEY, guid TEXT, metadata_type INTEGER, parent_id INTEGER,
      title TEXT, "index" INTEGER, library_section_id INTEGER, deleted_at INTEGER, hash TEXT
    );
    CREATE TABLE media_items (id INTEGER PRIMARY KEY, metadata_item_id INTEGER, deleted_at INTEGER);
    CREATE TABLE media_parts (id INTEGER PRIMARY KEY, media_item_id INTEGER, file TEXT, deleted_at INTEGER);
    CREATE TABLE metadata_item_settings (
      id INTEGER PRIMARY KEY, guid TEXT, account_id INTEGER, rating REAL,
      view_count INTEGER, skip_count INTEGER, last_viewed_at dt_integer(8), last_skipped_at dt_integer(8)
    );
    CREATE TABLE metadata_item_views (
      id INTEGER PRIMARY KEY, guid TEXT, account_id INTEGER, device_id INTEGER, metadata_type INTEGER,
      library_section_id INTEGER, thumb_url TEXT, grandparent_title TEXT, grandparent_guid TEXT,
      parent_index INTEGER, parent_title TEXT, title TEXT, "index" INTEGER, viewed_at dt_integer(8)
    );
    INSERT INTO metadata_items VALUES
      (1, 'artist', 8, NULL, 'Artist', NULL, 1, NULL, NULL),
      (2, 'album', 9, 1, 'Album', 2026, 1, NULL, NULL),
      (3, 'deluxe', 9, 1, 'Album (Deluxe Edition)', 2026, 1, NULL, NULL),
      (4, 'path', 10, 2, 'Plex Title', 1, 1, NULL, NULL),
      (5, 'edition', 10, 3, 'Same Title', 1, 1, NULL, NULL),
      (6, 'exact', 10, 2, 'Same Title', 1, 1, NULL, NULL),
      (7, 'ambiguous1', 10, 2, 'Ambiguous', 1, 1, NULL, NULL),
      (8, 'ambiguous2', 10, 2, 'Ambiguous', 1, 1, NULL, NULL);
    INSERT INTO media_items VALUES (1, 4, NULL);
    INSERT INTO media_parts VALUES (1, 1, '/mnt/Media/Music/Artist/Album/A+B%20.mp3', NULL);
    INSERT INTO metadata_item_settings VALUES (1, 'path', 2, 4.0, 9, 2, NULL, NULL);
    INSERT INTO metadata_item_settings VALUES (2, 'exact', 1, NULL, 0, 0, 2000000000, NULL);
  SQL

  def setup
    @directory = Dir.mktmpdir('am2plex-test')
    @database = File.join(@directory, 'plexdb.sqlite')
    with_database { |db| db.execute_batch(PLEX_SCHEMA) }
    File.write(File.join(@directory, 'config.yml'), "account_id: 1\ndevice_id: 5\n")
    exported_tracks = [
      { 'Name' => 'Renamed', 'Location' => 'file:///Volumes/Music/Media/Music/Artist/Album/A+B%2520.mp3' },
      { 'Name' => 'Same Title', 'Album' => 'Album' },
      { 'Name' => 'Ambiguous', 'Album' => 'Album' },
      { 'Name' => 'Same Title', 'Album' => 'Album', 'Location' => 'https://example.test/stream' }
    ]
    File.write(File.join(@directory, 'apple-music.xml'), library_xml(exported_tracks))
  end

  def teardown
    FileUtils.remove_entry(@directory)
  end

  def test_dry_run_leaves_the_database_unchanged_and_reports_ambiguous_tracks
    before = Digest::SHA256.file(@database).hexdigest
    output, status = run_cli('--dry-run')

    assert status.success?, output
    assert_includes output, 'Tracks matched: 2 out of 3'
    assert_equal({ 'Ambiguous' => 'Ambiguous' }, JSON.parse(File.read(File.join(@directory, 'missing_tracks.json'))))
    assert_equal before, Digest::SHA256.file(@database).hexdigest
    refute_path_exists "#{@database}-wal"
  end

  def test_import_adds_plays_skips_and_ratings_to_the_selected_account
    output, status = run_cli(stdin_data: "y\n")

    assert status.success?, output
    with_database do |db|
      assert_equal [[1, 3], [2, 9]], db.execute(<<~SQL)
        SELECT account_id, view_count FROM metadata_item_settings WHERE guid = 'path' ORDER BY account_id
      SQL
      assert_equal [2, 8.5], db.get_first_row(<<~SQL)
        SELECT skip_count, rating FROM metadata_item_settings WHERE guid = 'path' AND account_id = 1
      SQL
      assert_equal 7.5, db.get_first_value("SELECT rating FROM metadata_item_settings WHERE guid = 'album'")
      assert_equal 2_000_000_000, db.get_first_value(<<~SQL)
        SELECT last_viewed_at FROM metadata_item_settings WHERE guid = 'exact' AND account_id = 1
      SQL
      assert_equal [['exact', 3], ['path', 3]], db.execute(<<~SQL)
        SELECT guid, count(*) FROM metadata_item_views WHERE account_id = 1 AND device_id = 5 GROUP BY guid ORDER BY guid
      SQL
    end
  end

  def test_a_write_failure_rolls_back_preceding_tracks
    with_database do |db|
      db.execute_batch(<<~SQL)
        CREATE TRIGGER fail_later BEFORE INSERT ON metadata_item_views WHEN NEW.guid = 'exact'
        BEGIN SELECT RAISE(ABORT, 'fixture write failure'); END;
      SQL
    end
    output, status = run_cli(stdin_data: "y\n")

    refute status.success?, output
    assert_includes output, 'fixture write failure'
    with_database do |db|
      assert_equal 0, db.get_first_value('SELECT count(*) FROM metadata_item_views')
      assert_equal 9, db.get_first_value("SELECT view_count FROM metadata_item_settings WHERE guid = 'path'")
    end
  end

  private

  def run_cli(*, stdin_data: '')
    cli = File.expand_path('../exe/am2plex', __dir__)
    Open3.capture2e(RbConfig.ruby, cli, *, chdir: @directory, stdin_data: stdin_data)
  end

  def with_database(&)
    SQLite3::Database.new(@database, &)
  end

  def library_xml(tracks)
    entries = tracks.each_with_index.map do |track, index|
      fields = {
        'Track ID' => index + 1, 'Artist' => 'Artist', 'Location' => "/fallback/#{index}.mp3",
        'Track Number' => 1, 'Play Count' => 3, 'Skip Count' => 2, 'Rating' => 85, 'Album Rating' => 75
      }.merge(track)
      fields_xml = fields.map do |key, value|
        tag = value.is_a?(Integer) ? 'integer' : 'string'
        "<key>#{key}</key><#{tag}>#{value}</#{tag}>"
      end.join
      "<key>#{index + 1}</key><dict>#{fields_xml}<key>Play Date UTC</key><date>2026-01-01T00:00:00Z</date></dict>"
    end.join
    <<~XML
      <?xml version="1.0" encoding="UTF-8"?>
      <plist version="1.0"><dict><key>Tracks</key><dict>#{entries}</dict></dict></plist>
    XML
  end
end
