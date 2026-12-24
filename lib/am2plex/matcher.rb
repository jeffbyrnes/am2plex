# frozen_string_literal: true

module Am2plex
  # Indexes the Plex library once per import and returns only unambiguous matches.
  class Matcher
    def initialize(config)
      @artist_mapping = config.artist_mapping
      @album_mapping = config.album_mapping
      @track_mapping = config.track_mapping
      @path_index = build_path_index
      @title_index = build_title_index
    end

    def match(track)
      location = MatchText.apple_file_path(track['Location'])
      path_ids = @path_index.fetch(MatchText.path_key(location), [])
      id = path_ids.one? ? path_ids.first : match_metadata(track)
      PlexTrack.find(id) if id
    end

    private

    def match_metadata(track)
      title = @track_mapping.fetch(track['Name'], track['Name'])
      album = @album_mapping.fetch(track['Album'], track['Album'])
      title_key = MatchText.normalize(title)
      album_key = MatchText.normalize(album)
      return if title_key.empty? || album_key.empty?

      hits = @title_index.fetch(title_key, []).select do |candidate|
        candidate[:title] == title_key && candidate[:album] == album_key
      end
      hits = edition_matches(title, album) if hits.empty?
      disambiguate(hits, track)&.fetch(:id)
    end

    def edition_matches(title, album)
      title_key = MatchText.base(title)
      album_key = MatchText.base(album)
      return [] if title_key.empty? || album_key.empty?

      @title_index.fetch(title_key, []).select { |candidate| candidate[:album_base] == album_key }
    end

    def disambiguate(hits, track)
      return hits.first if hits.size <= 1

      artist = track['Album Artist'] || track['Artist']
      artist_key = MatchText.normalize(@artist_mapping.fetch(artist, artist))
      unless artist_key.empty?
        by_artist = hits.select { |candidate| candidate[:artist] == artist_key }
        hits = by_artist unless by_artist.empty?
      end

      if track['Track Number']
        by_number = hits.select { |candidate| candidate[:number] == track['Track Number'] }
        hits = by_number unless by_number.empty?
      end

      hits.first if hits.one?
    end

    def build_path_index
      sql = <<~SQL
        SELECT t.id, mp.file
        FROM metadata_items t
        JOIN media_items mi ON mi.metadata_item_id = t.id
        JOIN media_parts mp ON mp.media_item_id = mi.id
        WHERE t.metadata_type = 10 AND mp.file IS NOT NULL
          AND t.deleted_at IS NULL AND mi.deleted_at IS NULL AND mp.deleted_at IS NULL
      SQL
      PlexTrack.with_connection do |connection|
        paths = connection.select_rows(sql).group_by { |_, path| MatchText.path_key(path) }
        paths.delete('')
        paths.transform_values { |rows| rows.map(&:first).uniq }
      end
    end

    def build_title_index
      artists = PlexArtist.pluck(:id, :title).to_h
      albums = PlexAlbum.where(deleted_at: nil).pluck(:id, :title, :parent_id).to_h do |id, title, artist_id|
        [id, [MatchText.normalize(title), MatchText.base(title), MatchText.normalize(artists[artist_id])]]
      end

      index = Hash.new { |hash, key| hash[key] = [] }
      PlexTrack.where(deleted_at: nil).pluck(:id, :title, :parent_id, :index).each do |id, title, album_id, number|
        next unless albums.key?(album_id)

        album, album_base, artist = albums.fetch(album_id)
        title_key = MatchText.normalize(title)
        title_base = MatchText.base(title)
        candidate = { id: id, title: title_key, album: album, album_base: album_base, artist: artist, number: number }
        index[title_key] << candidate
        index[title_base] << candidate unless title_base == title_key
      end
      index
    end
  end
end
