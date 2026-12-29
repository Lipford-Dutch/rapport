module ImportLockTestHelper
  # Runs the block as on a disk that does not support locks.
  def without_import_locks
    original = File.instance_method(:flock)
    File.define_method(:flock) do |operation|
      raise Errno::ENOLCK if path.to_s.end_with?(Rapport::Importer::Upload::LOCK)

      original.bind_call(self, operation)
    end
    yield
  ensure
    File.define_method(:flock, original)
  end
end

ActiveSupport.on_load(:active_support_test_case) { include ImportLockTestHelper }
