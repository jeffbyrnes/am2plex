# frozen_string_literal: true

require 'active_record'

module Am2plex
  # Per-account state for a metadata item: rating, view/skip counts, timestamps.
  class PlexMetadataItemSetting < Database::Record
    self.table_name = 'metadata_item_settings'
  end

  # A single recorded play of a metadata item (one row per listen).
  class PlexMetadataItemView < Database::Record
    self.table_name = 'metadata_item_views'
  end

  # Plex uses one table for artists, albums, and tracks.
  class PlexMetadataItem < Database::Record
    self.table_name = 'metadata_items'

    def self.instance_method_already_implemented?(method_name)
      return true if method_name == 'hash'

      super
    end

    def set_rating(rating, account_id)
      setting_for(account_id).update!(rating: rating)
    end

    private

    def setting_for(account_id)
      PlexMetadataItemSetting.find_or_initialize_by(guid: guid, account_id: account_id)
    end
  end

  # An artist row (metadata_type 8).
  class PlexArtist < PlexMetadataItem
    has_many :albums, foreign_key: 'parent_id', class_name: 'Am2plex::PlexAlbum'
    default_scope { where(metadata_type: 8) }
  end

  # An album row (metadata_type 9).
  class PlexAlbum < PlexMetadataItem
    belongs_to :artist, foreign_key: 'parent_id', class_name: 'Am2plex::PlexArtist', inverse_of: :albums
    has_many :tracks, foreign_key: 'parent_id', class_name: 'Am2plex::PlexTrack'
    default_scope { where(metadata_type: 9) }
  end

  # A track row (metadata_type 10).
  class PlexTrack < PlexMetadataItem
    belongs_to :album, foreign_key: 'parent_id', class_name: 'Am2plex::PlexAlbum', inverse_of: :tracks
    has_many :metadata_item_views, primary_key: 'guid', foreign_key: 'guid',
                                   class_name: 'Am2plex::PlexMetadataItemView'
    default_scope { where(metadata_type: 10) }

    def add_listens(count, datetime, account_id, device_id)
      timestamp = datetime.to_i
      attributes = {
        thumb_url: '',
        account_id: account_id,
        guid: guid,
        metadata_type: 10,
        library_section_id: library_section_id,
        grandparent_title: album.artist.title,
        parent_index: album.index,
        parent_title: album.title,
        index: index,
        title: title,
        viewed_at: timestamp,
        grandparent_guid: album.artist.guid,
        device_id: device_id
      }
      count.times { metadata_item_views.create!(attributes) }

      setting = setting_for(account_id)
      setting.update!(
        view_count: setting.view_count.to_i + count,
        last_viewed_at: [setting.last_viewed_at&.to_i, timestamp].compact.max
      )
    end

    def add_skips(count, datetime, account_id)
      setting = setting_for(account_id)
      setting.update!(
        skip_count: setting.skip_count.to_i + count,
        last_skipped_at: [setting.last_skipped_at&.to_i, datetime.to_i].compact.max
      )
    end
  end
end
