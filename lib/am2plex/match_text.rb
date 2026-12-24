# frozen_string_literal: true

require 'uri'

module Am2plex
  # Normalizes Apple Music and Plex paths and titles before comparing them.
  module MatchText
    module_function

    EDITION = /
      [\[(]\s*
      (?:(?:\d{4}\s+)?remaster(?:ed)?(?:\s+\d{4})? |
         (?:deluxe|expanded|bonus|\w+\s+anniversary)(?:\s+edition)? |
         reissue)
      \s*[\])]
    /ix
    MUSIC_ROOT = %r{\A.*?/media/music/}i
    LOCAL_FILE_URL = %r{\Afile://(?:localhost)?(?=/)}i

    def normalize(name)
      name.to_s.unicode_normalize(:nfkd)
          .gsub(/\p{Mn}/, '')
          .downcase
          .gsub(/[’‘'`]/, '')
          .gsub('&', ' and ')
          .gsub(/[^[:alnum:]]+/, ' ')
          .strip
          .sub(/\Athe /, '')
    end

    def base(name)
      normalize(name.to_s.gsub(EDITION, ''))
    end

    def apple_file_path(location)
      return unless location.is_a?(String)
      return location if location.start_with?('/')
      return unless LOCAL_FILE_URL.match?(location)

      path = URI::DEFAULT_PARSER.unescape(location.sub(LOCAL_FILE_URL, ''))
      path if path.valid_encoding?
    end

    def path_key(path)
      path.to_s.sub(MUSIC_ROOT, '').unicode_normalize(:nfc).downcase
    end
  end
end
