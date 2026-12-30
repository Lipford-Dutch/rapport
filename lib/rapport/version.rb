module Rapport
  # The one place the version lives; bin/rapport and the app both read it.
  VERSION = "0.5.2"

  # With the commit it was built from in the desktop app's copy: the release
  # workflow writes the file.
  def self.version_with_commit(root = File.expand_path("../..", __dir__))
    "#{VERSION} (commit #{File.read(File.join(root, "REVISION"))[0, 7]})"
  rescue SystemCallError
    VERSION
  end
end
