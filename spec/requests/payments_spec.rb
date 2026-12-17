require 'rails_helper'

RSpec.describe "Payments", type: :request do
  let(:user) { create(:user) }
  let(:admin_user) { create(:admin_user) }
  let(:application) { create(:application, user: user) }
  let(:payment) { create(:payment, user: user) }

  describe "GET /payments" do
    it "redirects to root_url" do
      sign_in user
      get payments_path
      expect(response).to redirect_to(root_url)
    end

    it "redirects unsigned visitors to the sign in page" do
      get payments_path
      expect(response).to redirect_to(new_user_session_path)
    end
  end

  describe "GET /payments/payment_show" do
    context "when user is not signed in" do
      it "redirects to sign in page" do
        get all_payments_path
        expect(response).to redirect_to(new_user_session_path)
      end
    end

    context "when user is signed in but has no payments" do
      before do
        sign_in user
        allow_any_instance_of(PaymentsController).to receive(:current_application) do |controller|
          controller.instance_variable_set(:@current_application, application)
        end
        create(:lodging, description: application.lodging_selection, cost: 100.0)
        application.update!(partner_registration: create(:partner_registration, cost: 0.0), subscription: false)
      end

      it "redirects to root" do
        get all_payments_path
        expect(response).to redirect_to(root_url)
      end
    end

    context "when user is signed in and has payments" do
      before do
        sign_in user
        allow_any_instance_of(PaymentsController).to receive(:user_has_payments?).and_return(true)
        allow_any_instance_of(PaymentsController).to receive(:payments_open?).and_return(true)
        allow_any_instance_of(PaymentsController).to receive(:current_application) do |controller|
          controller.instance_variable_set(:@current_application, application)
        end
        create(:lodging, description: application.lodging_selection, cost: 100.0)
        application.update!(partner_registration: create(:partner_registration, cost: 0.0), subscription: false)
        create(:payment, :current_conference, user: user, transaction_status: '1', total_amount: '3000')

        allow_any_instance_of(PaymentsController).to receive(:current_application_settings).and_return(
          double(subscription_cost: 25.0, payments_directions: 'Payment instructions', allow_payments: true)
        )
      end

      it "renders helper text explaining partial payments" do
        get all_payments_path
        expect(response.body).to include("The amount is prefilled with your full balance due, but you can enter a different amount to make a partial payment.")
      end
    end
  end

  describe "POST /payments/make_payment" do
    context "when user is not signed in" do
      it "redirects to sign in page" do
        post make_payment_path, params: { amount: "100" }
        expect(response).to redirect_to(new_user_session_path)
      end
    end

    context "when user is signed in" do
      before do
        sign_in user
        allow_any_instance_of(PaymentsController).to receive(:current_application) do |controller|
          controller.instance_variable_set(:@current_application, application)
        end
        create(:lodging, description: application.lodging_selection, cost: 300.0)
        application.update!(partner_registration: create(:partner_registration, cost: 0.0), subscription: false)
        allow_any_instance_of(PaymentsController).to receive(:current_application_settings).and_return(
          double(subscription_cost: 25.0)
        )
        allow_any_instance_of(PaymentsController).to receive(:current_balance_due).and_return(300.0)
        allow_any_instance_of(PaymentsController).to receive(:generate_hash).and_return("https://payment-url.example.com")
      end

      it "redirects to the payment URL" do
        post make_payment_path, params: { amount: "100" }
        expect(response).to redirect_to("https://payment-url.example.com")
      end

      it "supports paying the full balance amount" do
        expect_any_instance_of(PaymentsController)
          .to receive(:generate_hash).with(user, 200).and_return("https://payment-url.example.com")

        post make_payment_path, params: { amount: "200" }
        expect(response).to redirect_to("https://payment-url.example.com")
      end

      it "supports paying a partial balance amount" do
        expect_any_instance_of(PaymentsController)
          .to receive(:generate_hash).with(user, 75).and_return("https://payment-url.example.com")

        post make_payment_path, params: { amount: "75" }
        expect(response).to redirect_to("https://payment-url.example.com")
      end

      it "accepts whole-dollar amounts formatted like decimals (e.g. registration_fee from DB)" do
        expect_any_instance_of(PaymentsController)
          .to receive(:generate_hash).with(user, 50).and_return("https://payment-url.example.com")

        post make_payment_path, params: { amount: "50.0" }
        expect(response).to redirect_to("https://payment-url.example.com")
      end

      it "rejects missing amount input" do
        post make_payment_path, params: { amount: "" }
        expect(response).to redirect_to(all_payments_path)
        expect(flash[:alert]).to eq("Please enter a valid payment amount.")
      end

      it "rejects non-numeric amount input" do
        post make_payment_path, params: { amount: "abc" }
        expect(response).to redirect_to(all_payments_path)
        expect(flash[:alert]).to eq("Please enter a valid payment amount.")
      end

      it "rejects non-positive amount input" do
        post make_payment_path, params: { amount: "0" }
        expect(response).to redirect_to(all_payments_path)
        expect(flash[:alert]).to eq("Please enter a valid payment amount.")
      end

      it "rejects amount above balance due" do
        post make_payment_path, params: { amount: "400" }
        expect(response).to redirect_to(all_payments_path)
        expect(flash[:alert]).to eq("Please enter a valid payment amount.")
      end

      it "rejects amount above MAX_PAYMENT_AMOUNT even when balance due is higher" do
        allow_any_instance_of(PaymentsController).to receive(:current_balance_due).and_return(3000.0)

        post make_payment_path, params: { amount: "2001" }

        expect(response).to redirect_to(all_payments_path)
        expect(flash[:alert]).to eq("Please enter a valid payment amount.")
      end

      it "accepts an amount equal to MAX_PAYMENT_AMOUNT when balance due is higher" do
        allow_any_instance_of(PaymentsController).to receive(:current_balance_due).and_return(3000.0)
        expect_any_instance_of(PaymentsController)
          .to receive(:generate_hash).with(user, 2000).and_return("https://payment-url.example.com")

        post make_payment_path, params: { amount: "2000" }

        expect(response).to redirect_to("https://payment-url.example.com")
      end
    end
  end

  describe "GET /payments/make_payment" do
    context "when user is signed in" do
      before do
        sign_in user
        allow_any_instance_of(PaymentsController).to receive(:current_balance_due).and_return(300.0)
        allow_any_instance_of(PaymentsController).to receive(:generate_hash).and_return("https://payment-url.example.com")
      end

      it "redirects to the payment URL like POST" do
        get make_payment_path, params: { amount: "100" }
        expect(response).to redirect_to("https://payment-url.example.com")
      end
    end
  end

  describe "POST /payments/payment_receipt" do
    context "when payment verification fails" do
      it "returns forbidden status" do
        post payment_receipt_path
        expect(response).to have_http_status(:forbidden)
      end
    end

    context "when payment verification passes" do
      let(:payment_params) do
        {
          "hash" => "valid_hash",
          "timestamp" => Time.current.to_i.to_s,
          "transactionId" => "new_transaction_id",
          "transactionType" => "Credit",
          "transactionStatus" => "1",
          "transactionTotalAmount" => "10000",
          "transactionDate" => Time.current.strftime("%m/%d/%Y"),
          "transactionAcountType" => "registration",
          "transactionResultCode" => "0",
          "transactionResultMessage" => "Approved",
          "orderNumber" => "#{user.email.partition('@').first}-#{user.id}"
        }
      end

      before do
        allow_any_instance_of(PaymentsController).to receive(:verify_payment_callback).and_return(true)

        mock_application = instance_double(Application)
        allow(mock_application).to receive(:update).and_return(true)
        allow_any_instance_of(PaymentsController).to receive(:current_application).and_return(mock_application)

        allow(ApplicationSetting).to receive(:get_current_app_year).and_return(Time.current.year)
      end

      context "when transaction_id already exists" do
        before do
          create(:payment, transaction_id: "existing_transaction_id")
          payment_params["transactionId"] = "existing_transaction_id"
        end

        it "does not create a new payment and redirects to all_payments_path" do
          expect {
            post payment_receipt_path, params: payment_params
          }.to change(PaymentGatewayCallback, :count).by(1)
          expect(response).to redirect_to(all_payments_path)
          expect(PaymentGatewayCallback.order(:id).last.processing_status).to eq('duplicate')
        end
      end

      context "when callback user cannot be resolved from orderNumber" do
        it "returns forbidden status" do
          payment_params["orderNumber"] = "missing-user-999999"
          expect {
            post payment_receipt_path, params: payment_params
          }.to change(PaymentGatewayCallback, :count).by(1)
          expect(response).to have_http_status(:forbidden)
          expect(PaymentGatewayCallback.order(:id).last.processing_status).to eq('rejected')
        end
      end

      it "creates a payment and records a callback audit row" do
        expect {
          post payment_receipt_path, params: payment_params
        }.to change(Payment, :count).by(1).and change(PaymentGatewayCallback, :count).by(1)

        expect(response).to redirect_to(all_payments_path)
        expect(PaymentGatewayCallback.order(:id).last.processing_status).to eq('recorded')
      end

      it "accepts a present but incorrect hash" do
        payment_params["hash"] = "definitely-not-the-real-hash"

        expect {
          post payment_receipt_path, params: payment_params
        }.to change(Payment, :count).by(1)

        expect(response).to redirect_to(all_payments_path)
        expect(Payment.last.transaction_hash).to eq("definitely-not-the-real-hash")
      end

      it "returns unprocessable content when payment validations fail" do
        payment_params.delete("transactionTotalAmount")

        expect {
          post payment_receipt_path, params: payment_params
        }.to change(PaymentGatewayCallback, :count).by(1)

        expect(Payment.count).to eq(0)
        expect(response).to have_http_status(:unprocessable_content)
        expect(PaymentGatewayCallback.order(:id).last.processing_status).to eq('error')
      end
    end
  end

  describe "GET /payments/payment_receipt" do
    let(:payment_params) do
      {
        "hash" => "valid_hash",
        "timestamp" => Time.current.to_i.to_s,
        "transactionId" => "get_transaction_id",
        "transactionType" => "Credit",
        "transactionStatus" => "1",
        "transactionTotalAmount" => "10000",
        "transactionDate" => Time.current.strftime("%m/%d/%Y"),
        "transactionAcountType" => "registration",
        "transactionResultCode" => "0",
        "transactionResultMessage" => "Approved",
        "orderNumber" => "#{user.email.partition('@').first}-#{user.id}"
      }
    end

    before do
      allow(ApplicationSetting).to receive(:get_current_app_year).and_return(Time.current.year)
    end

    it "records a payment for a successful GET callback" do
      expect {
        get payment_receipt_path, params: payment_params
      }.to change(Payment, :count).by(1).and change(PaymentGatewayCallback, :count).by(1)

      expect(response).to redirect_to(all_payments_path)
      expect(PaymentGatewayCallback.order(:id).last.processing_status).to eq('recorded')
    end

    it "returns forbidden when the hash is missing" do
      get payment_receipt_path, params: payment_params.except("hash")
      expect(response).to have_http_status(:forbidden)
    end

    it "returns forbidden when the callback user cannot be resolved" do
      payment_params["orderNumber"] = "missing-user-999999"

      expect {
        get payment_receipt_path, params: payment_params
      }.to change(PaymentGatewayCallback, :count).by(1)

      expect(response).to have_http_status(:forbidden)
      expect(PaymentGatewayCallback.order(:id).last.processing_status).to eq('rejected')
    end
  end

  describe 'DELETE /admin/payments/:id' do
    let!(:manual_payment) { create(:payment, transaction_type: 'ManuallyEntered') }

    context 'when admin user is not signed in' do
      it 'redirects to admin sign in page' do
        delete admin_payment_path(manual_payment)
        expect(response).to redirect_to(new_admin_user_session_path)
      end
    end

    context 'when admin user is signed in' do
      before { sign_in admin_user }

      it 'destroys the payment' do
        expect {
          delete admin_payment_path(manual_payment)
        }.to change(Payment, :count).by(-1)
      end

      it 'redirects to admin payments page' do
        delete admin_payment_path(manual_payment)
        expect(response).to redirect_to(admin_payments_path)
        expect(flash[:notice]).to eq('Payment was successfully deleted.')
      end
    end
  end
end
