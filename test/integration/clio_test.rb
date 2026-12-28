require "test_helper"

class ClioTest < ActionDispatch::IntegrationTest
  setup do
    setup_ledger
    post demo_identity_path, params: { identity: @reviewer.demo_key }, as: :json
    @options = { "CLIO_REGION" => "CA", "CLIO_CLIENT_ID" => "test-app", "CLIO_CLIENT_SECRET" => "fictional",
      "CLIO_REDIRECT_URI" => "http://127.0.0.1:3100/clio/callback", "CLIO_MATTER_ID" => "41", "CLIO_USER_ID" => "7" }
    @settings = Clio::Settings.new(@options)
    @token = { "access_token" => "access-value", "refresh_token" => "refresh-value", "expires_in" => 3600 }
    @rows = JSON.parse(Rails.root.join("db/samples/clio.json").read)["data"]
    @calls = []
    @responses = []
    @transport = lambda do |uri, req|
      @calls << [uri, req]
      status, json = @responses.shift || flunk("Unexpected request to #{uri.path}")
      [status, JSON.generate(json)]
    end
    @client = Clio::Client.new(@settings, transport: @transport)
  end

  def connected
    @connection ||= begin
      link = ClioConnection.new(workspace: @reviewer.workspace, reviewer: @reviewer, region: "CA", mapping: @settings.mapping)
      link.store_tokens!(@token)
      link
    end
  end

  def reconcile(rows)
    @responses << [200, { data: rows }]
    Clio::Reconcile.call(connected, client: @client)
  end

  test "local sample uses no external connection or billable interval" do
    2.times { post clio_sample_path }
    assert_equal 2, ImportedActivity.count
    assert_empty ClioConnection.all
    assert_empty TimeEntry.all
    assert_empty Review.all
    get imports_path
    assert_select ".clio-import .invoice-line", 2
    assert_select ".clio-setup", 1
    assert_select ".clio-import a[href=?]", "https://www.clio.com/en-ca/signup-select/?product=manage"
    assert_includes response.body, "20 min"
    post demo_identity_path, params: { identity: "north-reviewer" }, as: :json
    post clio_sample_path
    assert_response :forbidden
    get imports_path
    assert_not_includes response.body, "Check trademark classes"
  end

  test "OAuth uses selected region, one-use state, encrypted credentials and two-page reads" do
    Clio::Client.stub(:new, @client) do
      post clio_authorize_path
      url = URI(response.location)
      assert_equal "ca.app.clio.com", url.host
      args = URI.decode_www_form(url.query).to_h
      assert_equal @settings.callback, args["redirect_uri"]
      assert_not_includes url.to_s, @settings.secret
      get clio_callback_path, params: { state: "wrong", code: "test" }
      assert_response :forbidden
      assert_empty @calls
      post clio_authorize_path
      state = URI.decode_www_form(URI(response.location).query).to_h.fetch("state")
      @responses << [200, @token] << [200, { data: [@rows.first], meta: { paging: {
        next: "https://ca.app.clio.com/api/v4/activities.json?page_token=second" } } }] << [200, { data: [@rows.last] }]
      get clio_callback_path, params: { state: state, code: "test" }
      assert_redirected_to imports_path
      assert_equal ["POST", "GET", "GET"], @calls.map { |_, req| req.method }
      assert_equal "/oauth/token", @calls.first.first.path
      assert_equal "TimeEntry", URI.decode_www_form(@calls[1].first.query).to_h["type"]
      assert_equal "Bearer access-value", @calls.last.last["Authorization"]
      assert_equal 2, ImportedActivity.count
      assert_not_includes ClioConnection.sole.credentials, "refresh-value"
      assert_equal "access-value", ClioConnection.sole.tokens["access_token"]
      get clio_callback_path, params: { state: state, code: "test" }
      assert_response :forbidden
      post clio_disconnect_path
      assert_empty ClioConnection.all
      assert_equal 2, ImportedActivity.count
    end
  end

  test "refreshes once on 401 and retains a non-rotated refresh token" do
    @responses << [401, {}] << [200, { access_token: "fresh", expires_in: 3000 }]
    reconcile(@rows)
    assert_equal "refresh_token", URI.decode_www_form(@calls.second.last.body).to_h["grant_type"]
    assert_equal "Bearer fresh", @calls.last.last["Authorization"]
    assert_equal "refresh-value", connected.reload.tokens["refresh_token"]
  end

  test "connected reviewer sees only the latest mapped records in the import total" do
    Clio::Settings.stub(:new, @settings) do
      reconcile(@rows)
      post clio_sample_path
      get imports_path
      assert_select ".heading form[action=?] button.primary", clio_sync_path, text: "Sync Clio"
      assert_select ".clio-summary strong", text: "2 time entries · 1 hr 5 min"
      assert_select ".clio-import .invoice-line", 4
      assert_select ".clio-archive", text: "Outside the latest import"
      assert_select ".sample-actions form[action=?]", clio_sample_path
      assert_select ".clio-settings form[action=?]", clio_disconnect_path

      reconcile([@rows.last])
      get imports_path
      assert_select ".clio-summary strong", text: "1 time entry · 45 min"
      assert_select ".clio-import .invoice-line .reason", text: /Absent from the latest import/
      reconcile([@rows.last.merge("quantity_redacted" => true)])
      get imports_path
      assert_select ".clio-summary strong", text: /1 time entry · Total unavailable/
      reconcile([])
      get imports_path
      assert_select ".clio-summary strong", text: "0 time entries"
      assert_empty TimeEntry.all
      assert_empty Review.all
    end
  end

  test "a failed page, invalid mapping and unexpected origin cannot partially change a snapshot" do
    reconcile(@rows)
    previous = ImportedActivity.order(:id).pluck(:latest)
    @responses << [200, { data: [], meta: { paging: { next: "https://example.org/api/v4/activities.json" } } }]
    assert_raises(Clio::Error) { Clio::Reconcile.call(connected, client: @client) }
    assert_equal 2, @calls.size
    @responses << [200, { data: [], meta: { paging: { next: "https://ca.app.clio.com/api/v4/activities.json?page_token=2" } } }]
    @responses << [429, {}]
    assert_raises(Clio::Error) { Clio::Reconcile.call(connected, client: @client) }
    assert_raises(Clio::Error) { reconcile([@rows.first.merge("matter" => { "id" => 50 })]) }
    assert_equal previous, ImportedActivity.order(:id).pluck(:latest)
    assert_empty ImportedActivity.where.not(missing_since: nil)
  end

  test "incomplete or malformed pages keep the last known good import intact" do
    reconcile(@rows)
    received = ImportedActivity.order(:id).pluck(:latest, :last_seen_at)
    [{ data: [], meta: { paging: false } }, { data: [], meta: { paging: { next: false } } },
      { data: [@rows.first.merge("note" => [])] }, { data: [@rows.first.merge("quantity_redacted" => "no")] },
      { data: [@rows.first, @rows.first] }].each do |page|
      @responses << [200, page]
      assert_raises(Clio::Error) { Clio::Reconcile.call(connected, client: @client) }
      assert_equal received, ImportedActivity.order(:id).pluck(:latest, :last_seen_at)
      assert_empty ImportedActivity.where.not(missing_since: nil)
    end
  end

  test "scheduled reconciliation catches missed changes and preserves original data" do
    reconcile(@rows)
    record = ImportedActivity.find_by!(external_id: "801")
    changed = @rows.first.merge("note" => "Corrected", "quantity_redacted" => true)
    @responses << [200, @token] << [200, { data: [changed] }]
    travel 7.hours do
      Clio::Maintenance.run(client: @client)
      assert_equal "Corrected", record.reload.latest["note"]
      assert_nil record.latest["seconds"]
      assert_equal 1200, record.original["seconds"]
      assert ImportedActivity.find_by!(external_id: "802").missing_since
      assert_empty TimeEntry.all
      travel 1.minute
      reconcile(@rows)
      assert_not ImportedActivity.find_by!(external_id: "802").missing_since
    end
  end

  test "one-time handshake, valid signatures, repeated notices and renewal" do
    client = Clio::Client.new(Clio::Settings.new(@options.merge("CLIO_WEBHOOK_ORIGIN" => "https://example.test")), transport: @transport)
    @responses << [201, { data: { id: 203, expires_at: 2.days.from_now.iso8601 } }]
    Clio::Subscription.maintain!(connected, client: client)
    path = "/clio/events/#{connected.callback_key}"
    body = { data: { webhook_id: 203 } }
    post path, params: body, headers: { "X-Hook-Secret" => "secret-test" }, as: :json
    assert_response :ok
    assert_equal "secret-test", response.headers["X-Hook-Secret"]
    assert_not_includes connected.reload.hook_secret, "secret-test"
    post path, params: body, headers: { "X-Hook-Secret" => "unexpected" }, as: :json
    assert_response :forbidden
    raw = JSON.generate(data: { id: 801 }, meta: { event: "deleted", webhook_id: 203 })
    signature = OpenSSL::HMAC.hexdigest("SHA256", "secret-test", raw)
    headers = { "X-Hook-Signature" => signature, "CONTENT_TYPE" => "application/json" }
    post path, params: raw + " ", headers: headers
    assert_response :forbidden
    assert_nil connected.reload.requested_at
    2.times do
      post path, params: raw, headers: headers
      assert_response :ok
    end
    assert connected.reload.requested_at
    @responses << [200, { data: @rows }] << [200, { data: { id: 203, expires_at: 28.days.from_now.iso8601 } }]
    2.times { Clio::Maintenance.run(client: client) }
    assert_equal %w[POST GET PATCH], @calls.map { |_, req| req.method }
    assert_nil connected.reload.requested_at
    assert_equal 2, ImportedActivity.count
    # A delayed deletion must not erase the current API record.
    post path, params: raw, headers: headers
    @responses << [200, { data: @rows }]
    Clio::Maintenance.run(client: client)
    assert_equal 2, ImportedActivity.where(missing_since: nil).count
  end
end
