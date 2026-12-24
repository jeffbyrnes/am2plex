# frozen_string_literal: true

require 'active_record'
require 'sqlite3'

module Am2plex
  # Connects importer models to a copy of the Plex SQLite database.
  module Database
    # Keeps the Plex connection separate from other Active Record models.
    class Record < ActiveRecord::Base
      self.abstract_class = true
    end

    module_function

    def connect(path, readonly: false)
      # Active Record defaults to WAL. Keep the copy's existing journal mode,
      # including rollback journal mode when opening it read-only.
      journal_mode = nil
      SQLite3::Database.new(path, readonly: true) { |db| journal_mode = db.journal_mode }

      Record.establish_connection(
        adapter: 'sqlite3',
        database: path,
        readonly: readonly,
        readwrite: !readonly,
        timeout: 5000,
        pragmas: { journal_mode: journal_mode }
      )
    end
  end
end
