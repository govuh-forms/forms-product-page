require "rails_helper"

RSpec.describe SupportForm, type: :model do
  let(:valid_attributes) do
    {
      i_need_help_with: "using_forms",
      message: "I need help using GOV.UH Forms",
      name: "Fictional requester",
      email_address: "requester@example.invalid"
    }
  end

  describe "validations" do
    described_class::I_NEED_HELP_WITH_OPTIONS.each do |option|
      it "allows #{option} at the support choice stage" do
        expect(described_class.new(i_need_help_with: option)).to be_valid
      end
    end

    it "accepts a complete first-party support request" do
      expect(described_class.new(**valid_attributes)).to be_valid(:submit)
    end

    %i[i_need_help_with message name].each do |field|
      it "requires #{field} before submission" do
        form = described_class.new(**valid_attributes.except(field))
        expect(form).not_to be_valid(:submit)
        expect(form.errors[field]).not_to be_empty
      end
    end

    it "requires a question for a general Forms enquiry" do
      form = described_class.new(**valid_attributes.merge(i_need_help_with: "about_forms", message: ""))
      expect(form).not_to be_valid(:submit)
      expect(form.errors[:question]).not_to be_empty
    end

    it "does not submit questions for unrelated public services" do
      form = described_class.new(**valid_attributes.merge(i_need_help_with: "other_government_service"))
      expect(form).not_to be_valid(:submit)
    end

    it "accepts a Discord-only contact without requiring email" do
      form = described_class.new(**valid_attributes.except(:email_address).merge(discord_contact: "fictional-user"))
      expect(form).to be_valid(:submit)
    end

    it "accepts an email-only contact without requiring Discord" do
      expect(described_class.new(**valid_attributes)).to be_valid(:submit)
    end

    it "rejects missing contact details" do
      form = described_class.new(**valid_attributes.except(:email_address))
      expect(form).not_to be_valid(:submit)
      expect(form.errors[:base]).to include("Provide an email address or Discord username or user ID")
    end

    it "rejects invalid email addresses" do
      form = described_class.new(**valid_attributes.merge(email_address: "not-an-email-address"))
      expect(form).not_to be_valid(:submit)
      expect(form.errors[:email_address]).not_to be_empty
    end

    {
      name: 150,
      message: 10000,
      email_address: 254,
      discord_contact: 100
    }.each do |field, max|
      it "rejects #{field} longer than the receiving casework limit" do
        form = described_class.new(**valid_attributes.merge(field => "x" * (max + 1)))
        expect(form).not_to be_valid(:submit)
        expect(form.errors[field]).not_to be_empty
      end
    end
  end

  describe "#submit" do
    before do
      allow(FormsSupportTicketService).to receive(:create!).and_return(
        { "reference" => "UH-FORMS-TEST", "access_token" => "qa_private_status_token" }
      )
    end

    it "refuses an unrelated public-service enquiry without creating a support case" do
      form = described_class.new(**valid_attributes.merge(i_need_help_with: "other_government_service"))
      expect(form.submit).to be(false)
      expect(FormsSupportTicketService).not_to have_received(:create!)
    end

    it "passes the exact applicant contact and message to first-party casework" do
      form = described_class.new(**valid_attributes)
      expect(form.submit.fetch("reference")).to eq("UH-FORMS-TEST")
      expect(FormsSupportTicketService).to have_received(:create!).with(
        comment: { body: "I need help using GOV.UH Forms" },
        requester: {
          name: "Fictional requester", email: "requester@example.invalid", discord_contact: nil
        },
        tags: ["govuk_forms_support"]
      )
    end

    it "uses the existing general enquiry classification, not an external ticket service" do
      form = described_class.new(**valid_attributes.merge(i_need_help_with: "about_forms"))
      form.submit
      expect(FormsSupportTicketService).to have_received(:create!).with(
        hash_including(tags: ["govuk_forms_enquiries"])
      )
    end

    it "keeps Discord-only enquiries within the protected first-party receiver" do
      form = described_class.new(**valid_attributes.except(:email_address).merge(discord_contact: "fictional-user"))
      form.submit
      expect(FormsSupportTicketService).to have_received(:create!).with(
        hash_including(requester: {
          name: "Fictional requester", email: nil, discord_contact: "fictional-user"
        })
      )
    end

    it "never sends an overlength request to the receiving service" do
      form = described_class.new(**valid_attributes.merge(message: "x" * 10001))
      expect(form.submit).to be(false)
      expect(FormsSupportTicketService).not_to have_received(:create!)
    end
  end

  describe "#i_need_help_with_using_forms?" do
    it "matches only the native using-Forms category" do
      expect(described_class.new(i_need_help_with: "using_forms").i_need_help_with_using_forms?).to be(true)
      [nil, "", "about_forms", "other_government_service"].each do |value|
        expect(described_class.new(i_need_help_with: value).i_need_help_with_using_forms?).to be(false)
      end
    end
  end
end
