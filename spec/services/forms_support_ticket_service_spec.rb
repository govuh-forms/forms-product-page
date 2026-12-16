require "rails_helper"
require "openssl"

RSpec.describe FormsSupportTicketService do
  let(:endpoint) { "http://127.0.0.1:43987/api/internal/support_enquiries" }
  let(:secret) { "fictional-qa-hmac-secret" }
  let(:requester) { { name: "Fictional user", email: "requester@example.invalid", discord_contact: nil } }
  let(:comment) { { body: "Please help with an existing GOV.UH form" } }

  around do |example|
    old_url = ENV["FORMS_SUPPORT_API_URL"]
    old_secret = ENV["FORMS_SUPPORT_API_SECRET"]
    begin
      ENV["FORMS_SUPPORT_API_URL"] = endpoint
      ENV["FORMS_SUPPORT_API_SECRET"] = secret
      example.run
    ensure
      ENV["FORMS_SUPPORT_API_URL"] = old_url
      ENV["FORMS_SUPPORT_API_SECRET"] = old_secret
    end
  end

  def signed_timestamp_and_signature(request)
    headers = request.headers.transform_keys(&:downcase)
    timestamp = headers.fetch("x-uh-support-timestamp")
    signature = headers.fetch("x-uh-support-signature")
    [timestamp, signature]
  end

  it "sends the actual support fields to the private loopback case receiver with a valid HMAC" do
    request_verified = false
    stub_request(:post, endpoint).to_return do |request|
      timestamp, signature = signed_timestamp_and_signature(request)
      request_verified = timestamp.match?(/\A\d{10}\z/) &&
        signature == OpenSSL::HMAC.hexdigest("SHA256", secret, "#{timestamp}.#{request.body}") &&
        JSON.parse(request.body).dig("support_enquiry", "category") == "using_forms"

      {
        status: 201,
        headers: { "Content-Type" => "application/json" },
        body: { reference: "UH-FORMS-QA123", access_token: "a" * 43 }.to_json
      }
    end

    result = described_class.create!(comment:, requester:, tags: ["govuk_forms_support"])

    expect(request_verified).to be(true)
    expect(result.fetch("reference")).to eq("UH-FORMS-QA123")
  end

  it "signs private case status queries without supplying the token in the HMAC payload" do
    token = "a" * 43
    verified = false
    stub_request(:get, "#{endpoint}/status/#{token}").to_return do |request|
      timestamp, signature = signed_timestamp_and_signature(request)
      verified = signature == OpenSSL::HMAC.hexdigest("SHA256", secret, "#{timestamp}.")
      { status: 200, body: { reference: "UH-FORMS-QA123", status: "open" }.to_json }
    end

    expect(described_class.status!(token).fetch("status")).to eq("open")
    expect(verified).to be(true)
  end

  it "refuses to send case material to an external support endpoint" do
    ENV["FORMS_SUPPORT_API_URL"] = "https://untrusted.example/support"
    expect {
      described_class.create!(comment:, requester:, tags: ["govuk_forms_support"])
    }.to raise_error(FormsSupportTicketService::DeliveryError, /Unsupported support service address/)
  end

  it "does not invent a receipt when the real internal receiver is unavailable" do
    stub_request(:post, endpoint).to_return(status: 503, body: "Service unavailable")
    expect {
      described_class.create!(comment:, requester:, tags: ["govuk_forms_support"])
    }.to raise_error(FormsSupportTicketService::DeliveryError, /did not accept the request/)
  end

  it "refuses malformed private case status tokens before making an HTTP request" do
    expect {
      described_class.status!("wrong token")
    }.to raise_error(FormsSupportTicketService::DeliveryError, /Invalid reference/)
  end
end
