require "rails_helper"

feature "GOV.UH Forms Support", type: :system do
  scenario "offers the existing three categories of support" do
    visit support_path
    expect(page).to have_text("What do you need help with?")
    expect(page).to have_field("support_form[i_need_help_with]", type: :radio, visible: :all).exactly(3).times
  end

  scenario "shows the published help route when first-party case intake is unavailable" do
    allow(FormsSupportTicketService).to receive(:configured?).and_return(false)

    visit support_path
    choose "I work in a government service team and need help using GOV.UH Forms", visible: :all
    click_button "Continue"

    expect(page).to have_text("The GOV.UH Forms support form is not currently accepting messages.")
    expect(page).to have_link("Government Digital Service contact information")
    expect(page).not_to have_button("Send")
  end

  context "with the existing first-party case receiver configured" do
    before do
      allow(FormsSupportTicketService).to receive(:configured?).and_return(true)
      allow(FormsSupportTicketService).to receive(:create!).and_return(
        { "reference" => "UH-FORMS-QA123", "access_token" => "a" * 43 }
      )
    end

    scenario "submits a form-help enquiry and shows its private reference" do
      visit support_path
      choose "I work in a government service team and need help using GOV.UH Forms", visible: :all
      click_button "Continue"

      fill_in "Your message", with: "I need help using the form"
      fill_in "Your name", with: "Fictional user"
      fill_in "Email address (optional)", with: "test@example.invalid"
      click_button "Send"

      expect(page).to have_text("UH-FORMS-QA123")
      expect(page).to have_link("Save your private case-status link")
      expect(FormsSupportTicketService).to have_received(:create!)
    end

    scenario "submits a general question without relying on an external ticket provider" do
      visit support_path
      choose "I work in a government service team and have a question about GOV.UH Forms", visible: :all
      click_button "Continue"

      fill_in "Your question", with: "Please advise on the existing published form"
      fill_in "Your name", with: "Fictional user"
      fill_in "Email address (optional)", with: "test@example.invalid"
      click_button "Send"

      expect(page).to have_text("UH-FORMS-QA123")
    end

    scenario "does not claim a case was received when the private receiver fails" do
      allow(FormsSupportTicketService).to receive(:create!).and_raise(
        FormsSupportTicketService::DeliveryError, "Connection refused"
      )

      visit support_path
      choose "I work in a government service team and need help using GOV.UH Forms", visible: :all
      click_button "Continue"

      fill_in "Your message", with: "I need help using the form"
      fill_in "Your name", with: "Fictional user"
      fill_in "Email address (optional)", with: "test@example.invalid"
      click_button "Send"

      expect(page).to have_text("Your message has not been sent. Please try again.")
      expect(page).not_to have_text("UH-FORMS-QA123")
    end
  end

  scenario "takes a public enquiry to the competent government contact service" do
    visit support_path
    choose "I’m a member of the public with a question about a government form or service", visible: :all
    click_button "Continue"

    expect(page).to have_current_path("https://www.gov.uhrblx.com/contact", url: true)
  end
end
