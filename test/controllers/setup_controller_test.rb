require "test_helper"

class SetupControllerTest < ActionDispatch::IntegrationTest
  test "redirects every page to setup when no users exist" do
    delete_all_users

    get contacts_path
    assert_redirected_to setup_path

    get new_session_path
    assert_redirected_to setup_path
  end

  test "creates initial owner, installs selected pack, and signs them in" do
    delete_all_users
    InstalledPack.delete_all

    get setup_path
    assert_response :success
    assert_match "Starter pack", response.body
    assert_match "general", response.body

    assert_difference -> { User.count }, 1 do
      post setup_path, params: {
        pack_name: "general",
        load_sample: "1",
        user: {
          name: "First Owner",
          email_address: "owner@startup.example",
          password: "password123",
          password_confirmation: "password123"
        }
      }
    end

    assert_redirected_to root_path
    owner = User.last
    assert owner.owner?
    assert_equal "owner@startup.example", owner.email_address
    assert InstalledPack.exists?(name: "general", version: "1.1.0")
    assert Contact.exists?(external_id: "gen-c-1")
  end

  test "setup is inaccessible once a user exists" do
    get setup_path
    assert_redirected_to new_session_path

    assert_no_difference -> { User.count } do
      post setup_path, params: {
        user: {
          name: "Late Owner",
          email_address: "late@example.com",
          password: "password123",
          password_confirmation: "password123"
        }
      }
    end
    assert_redirected_to new_session_path
  end

  test "two simultaneous setup submissions create only one owner" do
    # Disable transactional test wrapping for true cross-thread DB visibility.
    delete_all_users

    barrier = Queue.new
    results = []
    mutex = Mutex.new

    threads = 2.times.map do |i|
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          barrier.pop
          user = User.create_initial_owner(
            name: "Owner #{i}",
            email_address: "owner#{i}@example.com",
            password: "password123",
            password_confirmation: "password123"
          )
          mutex.synchronize { results << user }
        end
      end
    end

    2.times { barrier << :go }
    threads.each(&:join)

    assert_equal 1, results.compact.count(&:persisted?)
    assert_equal 1, results.count(&:nil?)
    assert_equal 1, User.count
  end

  test "choosing a pack with its own pipeline at first run makes it the main one and archives the unused default" do
    delete_all_users
    InstalledPack.delete_all
    Deal.delete_all
    pipelines(:long).destroy!

    post setup_path, params: { pack_name: "auto-dealer", user: { name: "First Owner", email_address: "owner@store.example",
      password: "password123", password_confirmation: "password123" } }
    assert_redirected_to root_path
    assert_equal "road_to_the_sale", Pipeline.current.key
    assert pipelines(:default).reload.archived?
  end
end
