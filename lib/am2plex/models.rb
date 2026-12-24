# frozen_string_literal: true

require 'active_record'

module Am2plex
  # Per-account state for a metadata item: rating, view/skip counts, timestamps.
  class PlexMetadataItemSetting < ActiveRecord::Base
    self.table_name = 'metadata_item_settings'
  end

  # A single recorded play of a metadata item (one row per listen).
  class PlexMetadataItemView < ActiveRecord::Base
    self.table_name = 'metadata_item_views'
  end

  # Plex uses one table for artists, albums, and tracks.
  class PlexMetadataItem < ActiveRecord::Base
    self.table_name = 'metadata_items'

    def self.instance_method_already_implemented?(method_name)
      return true if method_name == 'hash'

      super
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
    has_one :metadata_item_setting, primary_key: 'guid', foreign_key: 'guid',
                                    class_name: 'Am2plex::PlexMetadataItemSetting'
    default_scope { where(metadata_type: 9) }

    def set_rating(rating, account_id)
      build_metadata_item_setting unless metadata_item_setting
      metadata_item_setting.update(rating: rating, account_id: account_id)
    end
  end

  # A track row (metadata_type 10).
  class PlexTrack < PlexMetadataItem
    belongs_to :album, foreign_key: 'parent_id', class_name: 'Am2plex::PlexAlbum', inverse_of: :tracks
    has_one :metadata_item_setting, primary_key: 'guid', foreign_key: 'guid',
                                    class_name: 'Am2plex::PlexMetadataItemSetting'
    has_many :metadata_item_views, primary_key: 'guid', foreign_key: 'guid',
                                   class_name: 'Am2plex::PlexMetadataItemView'
    default_scope { where(metadata_type: 10) }

    def set_rating(rating, account_id)
      build_metadata_item_setting unless metadata_item_setting
      metadata_item_setting.update(rating: rating, account_id: account_id)
    end

    def add_listen_at(datetime, account_id, device_id)
      metadata_item_views.create(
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
        viewed_at: datetime.to_i,
        grandparent_guid: album.artist.guid,
        device_id: device_id
      )

      build_metadata_item_setting unless metadata_item_setting
      metadata_item_setting.update(
        view_count: (metadata_item_setting.view_count || 0) + 1,
        last_viewed_at: datetime.to_i
      )
    end

    def add_skip_at(datetime, _account_id, _device_id)
      build_metadata_item_setting unless metadata_item_setting
      metadata_item_setting.update(
        skip_count: (metadata_item_setting.skip_count || 0) + 1,
        last_skipped_at: datetime.to_i
      )
    end
  end
end
