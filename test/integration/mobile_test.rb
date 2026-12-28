require "test_helper"

class MobileTest < ActionDispatch::IntegrationTest
  setup do
    setup_ledger
    @headers = { "Authorization" => "Bearer #{MobileAccess.issue(@writer)}" }
  end

  test "stateless device posts the same operation twice and reads only its own matters" do
    get "/api/v1/account", headers: @headers
    assert_equal @writer.id, response.parsed_body["id"]
    assert_equal @writer.workspace.matters.ids.sort, response.parsed_body["matters"].pluck("id").sort
    [201, 200].each do |code|
      post "/api/v1/time_entries", headers: @headers, params: @a, as: :json
      assert_response code
    end
    get "/api/v1/matters/#{@other.id}/draft", headers: @headers
    assert_response :not_found
    assert_equal 1, AuditEvent.count
  end

  test "tampering and expiry cannot switch to the browser identity" do
    post "/demo/identity", params: { identity: @writer.demo_key }, as: :json
    post "/api/v1/time_entries", headers: { "Authorization" => "Bearer invalid" }, params: @a, as: :json
    assert_response :unauthorized
    travel 25.hours do
      post "/api/v1/time_entries", headers: @headers, params: @a, as: :json
      assert_response :unauthorized
    end
    assert_empty TimeEntry.all
    assert_raises(LedgerError) { MobileAccess.issue(@reviewer) }
  end
end
