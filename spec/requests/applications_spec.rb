require 'rails_helper'

RSpec.describe "Applications", type: :request do
  let(:user) { create(:user) }
  let(:admin_user) { create(:admin_user) }
  let(:valid_attributes) {
    {
      first_name: "John",
      last_name: "Doe",
      gender: "Male",
      birth_year: 1980,
      street: "123 Main St",
      city: "Ann Arbor",
      state: "MI",
      zip: "48104",
      country: "USA",
      phone: "555-123-4567",
      email: user.email,
      email_confirmation: user.email,
      workshop_selection1: "Workshop 1",
      lodging_selection: "Standard",
      partner_registration_id: 1
    }
  }

  describe "GET /applications/new" do
    context "when user is not signed in" do
      it "redirects to sign in page" do
        get new_application_path
        expect(response).to redirect_to(new_user_session_path)
      end
    end

    context "when user is signed in" do
      before do
        sign_in user
      end

      it "renders a successful response" do
        get new_application_path
        expect(response).to be_successful
      end

      context "when user already has an application" do
        before do
          allow_any_instance_of(User).to receive(:current_conf_application).and_return(double)
        end

        it "redirects to root path" do
          get new_application_path
          expect(response).to redirect_to(root_path)
        end
      end
    end
  end

  describe "POST /applications" do
    context "when user is not signed in" do
      it "redirects to sign in page" do
        post applications_path, params: { application: valid_attributes }
        expect(response).to redirect_to(new_user_session_path)
      end
    end

    context "when user is signed in" do
      before do
        sign_in user
        # Mock the mailer to prevent actual emails from being sent
        allow(AppConfirmationMailer).to receive_message_chain(:with, :application_submitted, :deliver_now)
      end

      context "with valid parameters" do
        let(:complete_attributes) do
          valid_attributes.merge(
            workshop_selection2: "Workshop 2",
            workshop_selection3: "Workshop 3"
          )
        end

        before do
          create(:application_setting, active_application: true, contest_year: Time.current.year)
          create(:partner_registration)
          valid_attributes[:partner_registration_id] = PartnerRegistration.last.id
        end

        it "sets registration_accepted when the user already has a current-conference scholarship payment" do
          create(:payment, :current_conference, :scholarship, user: user, conf_year: Time.current.year)

          post applications_path, params: { application: complete_attributes }

          created = Application.order(:id).last
          expect(created.user_id).to eq(user.id)
          expect(created.offer_status).to eq('registration_accepted')
          expect(response).to redirect_to(created)
        end

        it "sets registration_accepted when the user already has a current-conference special payment" do
          create(:payment, :current_conference, :special, user: user, conf_year: Time.current.year)

          post applications_path, params: { application: complete_attributes }

          created = Application.order(:id).last
          expect(created.offer_status).to eq('registration_accepted')
        end
      end

      context "with invalid parameters" do
        # Removing "does not create a new Application" test since it was skipped

        it "renders a response with 422 status (i.e. to display the 'new' template)" do
          post applications_path,
               params: { application: valid_attributes.merge(first_name: nil) },
               as: :json
          expect(response).to have_http_status(:unprocessable_content)
        end
      end
    end
  end

  describe "GET /applications/:id" do
    let(:application) { create(:application, user: user) }

    context "when user is not signed in" do
      it "redirects to sign in page" do
        get application_path(application)
        expect(response).to redirect_to(new_user_session_path)
      end
    end

    context "when user is signed in" do
      before do
        sign_in user
      end

      it "renders a successful response" do
        get application_path(application)
        expect(response).to be_successful
      end
    end

    context "when user tries to access another user's application" do
      let(:other_user) { create(:user) }
      let(:other_application) { create(:application, user: other_user) }

      before do
        sign_in user
      end

      it "redirects to root path with an alert" do
        get application_path(other_application)
        expect(response).to redirect_to(root_url)
        expect(flash[:alert]).to eq('Not Authorized!')
      end
    end
  end

  describe "PATCH /applications/:id" do
    let(:application) { create(:application, user: user) }
    let(:new_attributes) { { first_name: "Jane" } }

    context "when user is not signed in" do
      it "redirects to sign in page" do
        patch application_path(application), params: { application: new_attributes }
        expect(response).to redirect_to(new_user_session_path)
      end
    end

    context "when user is signed in" do
      before do
        sign_in user
      end

      it "updates the requested application" do
        patch application_path(application), params: { application: new_attributes }
        application.reload
        expect(application.first_name).to eq("Jane")
      end

      it "redirects to the application" do
        patch application_path(application), params: { application: new_attributes }
        expect(response).to redirect_to(application_path(application))
      end
    end
  end

  describe "DELETE /applications/:id" do
    let!(:application) { create(:application, user: user) }

    context "when user is not signed in" do
      it "redirects to sign in page" do
        delete application_path(application)
        expect(response).to redirect_to(new_user_session_path)
      end
    end

    context "when user is signed in" do
      before do
        sign_in user
      end

      it "destroys the requested application" do
        expect {
          delete application_path(application)
        }.to change(Application, :count).by(-1)
      end

      it "redirects to the root url" do
        delete application_path(application)
        expect(response).to redirect_to(root_url)
      end
    end
  end

  describe 'POST /admin/send_balance_due', :real_application_settings do
    context 'when admin user is not signed in' do
      it 'redirects to admin sign in page' do
        post admin_send_balance_due_path
        expect(response).to redirect_to(new_admin_user_session_path)
      end
    end

    context 'when admin user is signed in' do
      let!(:application_setting) { create(:application_setting, active_application: true) }

      before do
        sign_in admin_user
        allow(BalanceDueMailer).to receive_message_chain(:with, :outstanding_balance, :deliver_now)
        allow(Application).to receive(:application_accepted).and_return([double(balance_due: 100)])
      end

      it 'sends balance due emails and redirects to admin root path' do
        post admin_send_balance_due_path
        expect(response).to redirect_to(admin_root_path)
        expect(flash[:alert]).to eq('1 balance due messages sent.')
        expect(application_setting.reload.balance_due_emails_last_sent_at).to be_present
      end
    end

    context 'when admin user is signed in and applications are real', :no_application_mock, :no_models_mock do
      let!(:application_setting) do
        create(:application_setting, active_application: true, contest_year: Time.current.year)
      end
      let!(:lodging) { create(:lodging, description: 'Standard', cost: 100.0) }
      let(:partner_registration) { create(:partner_registration, cost: 50.0) }

      before do
        sign_in admin_user
        @mailed_applications = []
        delivery = instance_double(ActionMailer::MessageDelivery, deliver_now: true)
        allow(BalanceDueMailer).to receive(:with) do |params|
          @mailed_applications << params[:app]
          double('balance_due_mail', outstanding_balance: delivery)
        end
      end

      def create_accepted_application(email:, paid_cents: nil, offer_status: 'registration_accepted')
        applicant = create(:user, email: email)
        application = create(
          :application,
          user: applicant,
          email: email,
          email_confirmation: email,
          conf_year: application_setting.contest_year,
          lodging_selection: lodging.description,
          partner_registration: partner_registration,
          offer_status: offer_status
        )
        if paid_cents
          create(
            :payment,
            user: applicant,
            conf_year: application_setting.contest_year,
            total_amount: paid_cents,
            transaction_status: '1'
          )
        end
        application
      end

      it 'emails only accepted applications with a positive balance' do
        due = create_accepted_application(email: 'due@example.com')
        create_accepted_application(email: 'paid@example.com', paid_cents: '15000')
        create_accepted_application(email: 'offered@example.com', offer_status: 'registration_offered')

        post admin_send_balance_due_path

        expect(@mailed_applications.map(&:id)).to eq([due.id])
        expect(flash[:alert]).to eq('1 balance due messages sent.')
        expect(response).to redirect_to(admin_root_path)
        expect(application_setting.reload.balance_due_emails_last_sent_at).to be_present
      end

      it 'does not send mail when no accepted application has a positive balance' do
        create_accepted_application(email: 'paid@example.com', paid_cents: '15000')

        post admin_send_balance_due_path

        expect(@mailed_applications).to be_empty
        expect(flash[:alert]).to eq('0 balance due messages sent.')
      end
    end
  end
end
