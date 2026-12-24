# frozen_string_literal: true

require 'date'
require 'json'
require 'yaml'

module Am2plex
  # Loads import settings and resolves paths relative to the YAML file.
  class Config
    DEFAULTS = {
      'library' => 'apple-music.xml',
      'database' => 'plexdb.sqlite',
      'artist_mapping' => 'artist_mapping.json',
      'album_mapping' => 'album_mapping.json',
      'track_mapping' => 'track_mapping.json',
      'minimum_plays' => 3,
      'minimum_skips' => 2,
      'import_plays' => true,
      'import_skips' => true,
      'import_track_ratings' => true,
      'import_album_ratings' => true
    }.freeze

    def self.load(path)
      new(path)
    end

    def initialize(path)
      @dir = File.dirname(File.expand_path(path))
      data = YAML.safe_load_file(path, permitted_classes: [Date])
      data = {} if data.nil?
      raise Error, "Expected a YAML mapping in #{path}" unless data.is_a?(Hash)

      @data = DEFAULTS.merge(data)
      validate_preferences!
    rescue Psych::Exception, SystemCallError => e
      raise Error, "Cannot read config #{path}: #{e.message}"
    end

    def [](key)
      @data[key]
    end

    def library_path
      require_path('library')
    end

    def database_path
      require_path('database')
    end

    def artist_mapping
      load_mapping('artist_mapping')
    end

    def album_mapping
      load_mapping('album_mapping')
    end

    def track_mapping
      load_mapping('track_mapping')
    end

    def default_date
      value = self['default_date']
      value.nil? ? DateTime.now : DateTime.iso8601(value.to_s)
    rescue Date::Error
      raise Error, "Invalid default_date #{value.inspect}. Use YYYY-MM-DD."
    end

    def validate_import!
      validate_integer!('account_id', minimum: 1)
      validate_integer!('device_id', minimum: 1) if self['import_plays']
    end

    private

    def validate_preferences!
      %w[minimum_plays minimum_skips].each { |key| validate_integer!(key, minimum: 0) }
      %w[import_plays import_skips import_track_ratings import_album_ratings].each do |key|
        raise Error, "#{key} must be true or false" unless [true, false].include?(self[key])
      end
    end

    def validate_integer!(key, minimum:)
      value = self[key]
      raise Error, "#{key} must be an integer of at least #{minimum}" unless value.is_a?(Integer) && value >= minimum
    end

    def resolve(key)
      value = self[key]
      return if value.nil? || value == ''

      raise Error, "#{key} must be a file path" unless value.is_a?(String)

      File.expand_path(value, @dir)
    end

    def require_path(key)
      path = resolve(key)
      raise Error, "Config missing '#{key}' path" unless path
      raise Error, "#{key} file not found: #{path}" unless File.file?(path)

      path
    end

    def load_mapping(key)
      path = resolve(key)
      return {} unless path && File.exist?(path)

      mapping = JSON.parse(File.read(path))
      unless mapping.is_a?(Hash) && mapping.values.all? { |value| value.is_a?(String) && !value.strip.empty? }
        raise Error, "#{path} must contain a JSON object mapping names to nonempty strings"
      end

      mapping
    rescue JSON::ParserError, SystemCallError => e
      raise Error, "Cannot read mapping #{path}: #{e.message}"
    end
  end
end
