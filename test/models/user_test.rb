require "test_helper"
require "open3"

class UserTest < ActiveSupport::TestCase
  test "normalizes email_address and name" do
    user = User.new(name: "  Casey Lee  ", email_address: "  CASEY@Example.COM ", password: "password123")
    assert_equal "Casey Lee", user.name
    assert_equal "casey@example.com", user.email_address
  end

  test "validates name, email_address, role, and password length" do
    user = User.new(name: "", email_address: "bad", role: "admin", password: "short")
    assert_not user.valid?
    assert_includes user.errors[:name], "can't be blank"
    assert_includes user.errors[:email_address], "is invalid"
    assert_includes user.errors[:role], "is not included in the list"
    assert_includes user.errors[:password], "is too short (minimum is 8 characters)"
  end

  test "create_initial_owner creates owner when no users exist and returns nil otherwise" do
    delete_all_users

    owner = User.create_initial_owner(
      name: "First Owner",
      email_address: "first@example.com",
      password: "password123",
      password_confirmation: "password123"
    )
    assert owner.persisted?
    assert owner.owner?

    second = User.create_initial_owner(
      name: "Second Owner",
      email_address: "second@example.com",
      password: "password123",
      password_confirmation: "password123"
    )
    assert_nil second
    assert_equal 1, User.count
  end

  test "deactivate! sets deactivated_at and destroys active sessions" do
    member = users(:member)
    member.sessions.create!
    assert_equal 1, member.sessions.count

    member.deactivate!
    assert member.deactivated?
    assert_not member.active?
    assert_equal 0, member.sessions.count

    member.reactivate!
    assert member.active?
  end

  test "reset_password rejects blank password and clears sessions on success" do
    member = users(:member)
    member.sessions.create!

    assert_not member.reset_password(password: "", password_confirmation: "")
    assert_equal 1, member.sessions.count

    assert member.reset_password(password: "newpassword123", password_confirmation: "newpassword123")
    assert_equal 0, member.sessions.count
    assert member.reload.authenticate("newpassword123")
  end

  # Another request creating the owner is a write this connection's query
  # cache does not know about; the raw insert stands in for it.
  test "create_initial_owner sees an owner made after this request last looked" do
    delete_all_users
    attributes = { name: "Second", email_address: "second@example.com", password: "password123", password_confirmation: "password123" }

    User.cache do
      assert_not User.exists?
      User.lease_connection.raw_connection.execute(
        "INSERT INTO users (name, email_address, password_digest, role, calendar_token, created_at, updated_at) " \
        "VALUES ('First', 'first@example.com', 'x', 'owner', 'raw-token', datetime('now'), datetime('now'))"
      )
      assert_nil User.create_initial_owner(attributes)
    end
    assert_equal [ "first@example.com" ], User.pluck(:email_address)
  end

  test "concurrent create_initial_owner processes against a real database file create only one owner" do
    Dir.mktmpdir do |dir|
      env = { "RAILS_ENV" => "test", "RAPPORT_DATA" => dir }
      _out, err, status = Open3.capture3(env, "bin/rails", "db:prepare", chdir: Rails.root.to_s)
      assert status.success?, err

      code = <<~RUBY
        email = ARGV[0]
        owner = User.create_initial_owner(
          name: email, email_address: email, password: "password123", password_confirmation: "password123"
        )
        puts owner ? "created" : "skipped"
      RUBY

      procs = 2.times.map do |i|
        r, w = IO.pipe
        pid = Process.spawn(env, "bin/rails", "runner", code, "owner#{i}@example.com", chdir: Rails.root.to_s, out: w, err: File::NULL)
        w.close
        [ pid, r ]
      end

      results = procs.map do |pid, r|
        out = r.read.strip
        r.close
        Process.wait(pid)
        out
      end

      assert_equal [ "created", "skipped" ], results.sort
      count_out, err, status = Open3.capture3(env, "bin/rails", "runner", "puts User.count", chdir: Rails.root.to_s)
      assert status.success?, err
      assert_equal "1", count_out.strip
    end
  end

  test "the last active owner can be neither demoted nor deactivated" do
    owner = users(:owner)
    assert_raises(ActiveRecord::RecordInvalid) { owner.demote! }
    assert_raises(ActiveRecord::RecordInvalid) { owner.reload.deactivate! }
    assert owner.reload.owner? && owner.active?

    users(:member).promote!
    owner.deactivate!
    assert_raises(ActiveRecord::RecordInvalid) { users(:member).demote! }
    owner.reload.reactivate!
    assert_nothing_raised { users(:member).reload.demote! }
  end
end
