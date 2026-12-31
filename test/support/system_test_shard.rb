require "zlib"

# Each runner sees all the names, but Minitest shuffles them independently.
# A stable checksum puts the same test on the same runner in every process.
module SystemTestShard
  def self.select(suite, methods, shard)
    index, count = shard.split("/", -1).map { |part| Integer(part, 10) }
    raise ArgumentError, "bad browser shard #{shard.inspect}" unless shard.count("/") == 1 && index.between?(0, count - 1)

    methods.select { |name| Zlib.crc32("#{suite}##{name}") % count == index }
  end
end
