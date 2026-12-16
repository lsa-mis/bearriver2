require 'rails_helper'

RSpec.describe PaymentsController, type: :controller do
  let(:user) { create(:user) }
  let(:admin_user) { create(:admin_user) }
  let(:application) { create(:application, user: user) }
  let(:application_setting) { create(:application_setting, active_application: true) }
  let(:lodging) { create(:lodging, description: application.lodging_selection, cost: 150.0) }
  let(:partner_registration) { create(:partner_registration, cost: 75.0) }
  let(:payment) { create(:payment, user: user) }

  before do
    # Set up application settings
    application_setting
    # Set up associated records
    lodging
    partner_registration
    application.update!(partner_registration: partner_registration)
  end

  describe 'GET #index' do
    context 'when user is authenticated' do
      before { sign_in user }

      it 'redirects to root_url' do
        get :index
        expect(response).to redirect_to(root_url)
      end
    end

    context 'when user is not authenticated' do
      it 'redirects to sign in page' do
        get :index
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  describe 'POST #payment_receipt' do
    let(:valid_params) do
      {
        transactionType: 'Credit',
        transactionStatus: '1',
        transactionId: 'test_transaction_123',
        transactionTotalAmount: '10000',
        transactionDate: '202401011200',
        transactionAcountType: 'registration',
        transactionResultCode: '0',
        transactionResultMessage: 'Approved',
        orderNumber: "#{user.email.partition('@').first}-#{user.id}",
        timestamp: Time.current.to_i.to_s,
        hash: 'valid_hash_here'
      }
    end

    it 'accepts a callback whose hash is present but incorrect' do
      post :payment_receipt, params: valid_params.merge(hash: 'definitely-not-the-real-hash')

      expect(response).to redirect_to(all_payments_path)
      expect(flash[:notice]).to eq('Your Payment Was Successfully Recorded')
      expect(Payment.last.transaction_hash).to eq('definitely-not-the-real-hash')
    end

    it 'returns unprocessable content and writes an error callback when payment validations fail' do
      expect {
        post :payment_receipt, params: valid_params.except(:transactionTotalAmount)
      }.to change(Payment, :count).by(0).and change(PaymentGatewayCallback, :count).by(1)

      expect(response).to have_http_status(:unprocessable_content)
      callback = PaymentGatewayCallback.order(:id).last
      expect(callback.processing_status).to eq('error')
      expect(callback.payment_id).to be_nil
    end

    it 'returns unprocessable content when transactionDate is invalid' do
      expect {
        post :payment_receipt, params: valid_params.merge(transactionDate: 'not-a-date')
      }.not_to change(Payment, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(PaymentGatewayCallback.order(:id).last.processing_status).to eq('error')
    end

    context 'when user is authenticated' do
      before { sign_in user }

      context 'with valid payment callback parameters' do
        context 'when transaction_id does not exist' do
          it 'creates a new payment record' do
            expect {
              post :payment_receipt, params: valid_params
            }.to change(Payment, :count).by(1)
          end

          it 'updates application offer_status to registration_accepted' do
            post :payment_receipt, params: valid_params
            expect(application.reload.offer_status).to eq('registration_accepted')
          end

          it 'redirects to all_payments_path with success notice' do
            post :payment_receipt, params: valid_params
            expect(response).to redirect_to(all_payments_path)
            expect(flash[:notice]).to eq('Your Payment Was Successfully Recorded')
          end

          it 'creates payment with correct attributes' do
            post :payment_receipt, params: valid_params
            payment = Payment.last
            expect(payment.transaction_type).to eq('Credit')
            expect(payment.transaction_status).to eq('1')
            expect(payment.transaction_id).to eq('test_transaction_123')
            expect(payment.total_amount).to eq('10000')
            expect(payment.user_id).to eq(user.id)
            expect(payment.payer_identity).to eq(user.email)
            expect(payment.conf_year).to eq(ApplicationSetting.get_current_app_year)
          end

          it 'creates a payment even when account_type is missing from gateway params' do
            expect {
              post :payment_receipt, params: valid_params.except(:transactionAcountType)
            }.to change(Payment, :count).by(1)

            payment = Payment.last
            expect(payment.account_type).to be_nil
            expect(payment.transaction_type).to eq('Credit')
            expect(payment.transaction_id).to eq('test_transaction_123')
          end
        end

        context 'when transaction_id already exists' do
          before do
            create(:payment, transaction_id: 'test_transaction_123')
          end

          it 'does not create a new payment record' do
            expect {
              post :payment_receipt, params: valid_params
            }.not_to change(Payment, :count)
          end

          it 'redirects to all_payments_path' do
            post :payment_receipt, params: valid_params
            expect(response).to redirect_to(all_payments_path)
          end
        end
      end

      context 'with missing required parameters' do
        it 'returns forbidden status when hash is missing' do
          post :payment_receipt, params: valid_params.except(:hash)
          expect(response).to have_http_status(:forbidden)
        end

        it 'returns forbidden status when timestamp is missing' do
          post :payment_receipt, params: valid_params.except(:timestamp)
          expect(response).to have_http_status(:forbidden)
        end

        it 'returns forbidden status when transactionId is missing' do
          post :payment_receipt, params: valid_params.except(:transactionId)
          expect(response).to have_http_status(:forbidden)
        end
      end
    end

    context 'when user is not authenticated' do
      it 'processes callback without requiring user sign in' do
        post :payment_receipt, params: valid_params
        expect(response).to redirect_to(all_payments_path)
      end
    end
  end

  describe 'GET #payment_receipt' do
    let(:valid_params) do
      {
        transactionType: 'Credit',
        transactionStatus: '1',
        transactionId: 'get_transaction_123',
        transactionTotalAmount: '10000',
        transactionDate: '202401011200',
        transactionAcountType: 'registration',
        transactionResultCode: '0',
        transactionResultMessage: 'Approved',
        orderNumber: "#{user.email.partition('@').first}-#{user.id}",
        timestamp: Time.current.to_i.to_s,
        hash: 'valid_hash_here'
      }
    end

    it 'records a payment for a successful GET callback' do
      expect {
        get :payment_receipt, params: valid_params
      }.to change(Payment, :count).by(1)

      expect(response).to redirect_to(all_payments_path)
      expect(flash[:notice]).to eq('Your Payment Was Successfully Recorded')
    end

    it 'returns forbidden when required GET callback params are missing' do
      get :payment_receipt, params: valid_params.except(:hash)
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'POST #make_payment' do
    let(:amount) { '100' }

    context 'when user is authenticated' do
      before do
        sign_in user
        stub_nelnet_service
      end

      it 'redirects to generated payment URL' do
        post :make_payment, params: { amount: amount }
        expect(response).to be_redirect
        expect(response.location).to include('orderNumber=')
        expect(response.location).to include('amountDue=')
        expect(response.location).to include('hash=')
      end

      it 'generates URL with correct user account format' do
        post :make_payment, params: { amount: amount }
        expect(response.location).to include("orderNumber=#{user.email.partition('@').first}-#{user.id}")
      end

      it 'generates URL with correct amount in cents' do
        post :make_payment, params: { amount: amount }
        expect(response.location).to include('amountDue=10000') # 100 * 100
      end

      context 'with different amounts' do
        it 'truncates dollar-and-cent strings to whole dollars (Nelnet uses integer dollars)' do
          post :make_payment, params: { amount: '50.50' }
          expect(response).to be_redirect
          expect(response.location).to include('amountDue=5000')
        end

        it 'rejects zero amount' do
          post :make_payment, params: { amount: '0' }
          expect(response).to redirect_to(all_payments_path)
          expect(flash[:alert]).to eq('Please enter a valid payment amount.')
        end

        it 'rejects amount above current balance due' do
          post :make_payment, params: { amount: '500' }
          expect(response).to redirect_to(all_payments_path)
          expect(flash[:alert]).to eq('Please enter a valid payment amount.')
        end

        it 'rejects a negative amount' do
          post :make_payment, params: { amount: '-10' }
          expect(response).to redirect_to(all_payments_path)
          expect(flash[:alert]).to eq('Please enter a valid payment amount.')
        end

        it 'accepts an amount equal to the 2000 dollar cap when balance due is higher' do
          allow(controller).to receive(:current_balance_due).and_return(3000.0)

          post :make_payment, params: { amount: '2000' }

          expect(response).to be_redirect
          expect(response.location).to include('amountDue=200000')
        end

        it 'rejects an amount of 2001 when balance due is higher than the cap' do
          allow(controller).to receive(:current_balance_due).and_return(3000.0)

          post :make_payment, params: { amount: '2001' }

          expect(response).to redirect_to(all_payments_path)
          expect(flash[:alert]).to eq('Please enter a valid payment amount.')
        end

        it 'rejects payment when the user has no current application' do
          application.destroy!

          post :make_payment, params: { amount: amount }

          expect(response).to redirect_to(all_payments_path)
          expect(flash[:alert]).to eq('Please enter a valid payment amount.')
        end

        it 'rejects payment when balance due is zero' do
          allow(controller).to receive(:current_balance_due).and_return(0.0)

          post :make_payment, params: { amount: amount }

          expect(response).to redirect_to(all_payments_path)
          expect(flash[:alert]).to eq('Please enter a valid payment amount.')
        end

        it 'still redirects to the gateway when allow_payments is false' do
          application_setting.update!(allow_payments: false)
          expect(controller.send(:payments_open?)).to eq(false)

          post :make_payment, params: { amount: amount }

          expect(response).to be_redirect
          expect(response.location).to include('orderNumber=')
        end

        it 'floors a fractional balance due when validating the amount' do
          allow(controller).to receive(:current_balance_due).and_return(100.75)

          post :make_payment, params: { amount: '100' }
          expect(response).to be_redirect
          expect(response.location).to include('amountDue=10000')

          post :make_payment, params: { amount: '101' }
          expect(response).to redirect_to(all_payments_path)
          expect(flash[:alert]).to eq('Please enter a valid payment amount.')
        end
      end
    end

    context 'when user is not authenticated' do
      it 'redirects to sign in page' do
        post :make_payment, params: { amount: amount }
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  describe 'GET #make_payment' do
    context 'when user is authenticated' do
      before do
        sign_in user
        stub_nelnet_service
      end

      it 'redirects to the generated payment URL like POST' do
        get :make_payment, params: { amount: '100' }

        expect(response).to be_redirect
        expect(response.location).to include('orderNumber=')
        expect(response.location).to include('amountDue=10000')
        expect(response.location).to include('hash=')
      end
    end
  end

  describe 'GET #payment_show' do
    context 'when user is authenticated' do
      before { sign_in user }

      context 'when user has payments' do
        let!(:payment1) { create(:payment, :current_conference, user: user, total_amount: '5000', transaction_status: '1') }
        let!(:payment2) { create(:payment, :current_conference, user: user, total_amount: '3000', transaction_status: '1') }

        it 'assigns @users_current_payments' do
          get :payment_show
          expect(assigns(:users_current_payments)).to include(payment1, payment2)
        end

        it 'calculates total paid correctly' do
          get :payment_show
          expect(assigns(:ttl_paid)).to eq(80.0) # (5000 + 3000) / 100
        end

        it 'calculates total cost correctly' do
          get :payment_show
          expect(assigns(:total_cost)).to eq(175.0) # 100 (lodging) + 75 (partner)
        end

        it 'calculates balance due correctly' do
          get :payment_show
          expect(assigns(:balance_due)).to eq(95.0) # 175 - 80
        end

        context 'with subscription' do
          before { application.update!(subscription: true) }

          it 'includes subscription cost in total' do
            get :payment_show
            expect(assigns(:total_cost)).to eq(200.0) # 100 + 75 + 25 (subscription)
          end
        end

        context 'without subscription' do
          before { application.update!(subscription: false) }

          it 'does not include subscription cost in total' do
            get :payment_show
            expect(assigns(:total_cost)).to eq(175.0) # 100 + 75
          end
        end
      end

      context 'when user has no payments' do
        it 'redirects to root_url' do
          get :payment_show
          expect(response).to redirect_to(root_url)
        end
      end

      context 'when user has payments but none are settled' do
        let!(:payment) { create(:payment, :current_conference, user: user, transaction_status: '0') }

        it 'calculates total paid as zero' do
          get :payment_show
          expect(assigns(:ttl_paid)).to eq(0.0)
        end
      end

      context 'when user has a current-conference payment and no application' do
        before do
          application.destroy!
          create(:payment, :current_conference, user: user, transaction_status: '1')
        end

        it 'raises because the receipts page reads the missing application' do
          expect { get :payment_show }.to raise_error(NoMethodError)
        end
      end
    end

    context 'when user is not authenticated' do
      it 'redirects to sign in page' do
        get :payment_show
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  describe 'DELETE #destroy (moved to Admin::PaymentsController)' do
    it 'is no longer handled by PaymentsController' do
      expect(controller).not_to respond_to(:delete_manual_payment)
    end
  end

  describe 'private methods' do
    describe '#verify_payment_callback' do
      context 'with all required parameters' do
        it 'does not return forbidden status' do
          # Test through the public interface
          post :payment_receipt, params: {
            hash: 'valid_hash',
            timestamp: '1234567890',
            transactionId: 'test_123',
            transactionType: 'Credit',
            transactionStatus: '1',
            transactionTotalAmount: '10000',
            transactionDate: '202401011200',
            transactionAcountType: 'registration',
            transactionResultCode: '0',
            transactionResultMessage: 'Approved',
            orderNumber: "#{user.email.partition('@').first}-#{user.id}"
          }
          expect(response).not_to have_http_status(:forbidden)
        end
      end

      context 'with missing hash' do
        it 'returns forbidden status' do
          post :payment_receipt, params: {
            timestamp: '1234567890',
            transactionId: 'test_123',
            transactionType: 'Credit',
            transactionStatus: '1',
            transactionTotalAmount: '10000',
            transactionDate: '202401011200',
            transactionAcountType: 'registration',
            transactionResultCode: '0',
            transactionResultMessage: 'Approved',
            orderNumber: "#{user.email.partition('@').first}-#{user.id}"
          }
          expect(response).to have_http_status(:forbidden)
        end
      end

      context 'with missing timestamp' do
        it 'returns forbidden status' do
          post :payment_receipt, params: {
            hash: 'valid_hash',
            transactionId: 'test_123',
            transactionType: 'Credit',
            transactionStatus: '1',
            transactionTotalAmount: '10000',
            transactionDate: '202401011200',
            transactionAcountType: 'registration',
            transactionResultCode: '0',
            transactionResultMessage: 'Approved',
            orderNumber: "#{user.email.partition('@').first}-#{user.id}"
          }
          expect(response).to have_http_status(:forbidden)
        end
      end

      context 'with missing transactionId' do
        it 'returns forbidden status' do
          post :payment_receipt, params: {
            hash: 'valid_hash',
            timestamp: '1234567890',
            transactionType: 'Credit',
            transactionStatus: '1',
            transactionTotalAmount: '10000',
            transactionDate: '202401011200',
            transactionAcountType: 'registration',
            transactionResultCode: '0',
            transactionResultMessage: 'Approved',
            orderNumber: "#{user.email.partition('@').first}-#{user.id}"
          }
          expect(response).to have_http_status(:forbidden)
        end
      end

      context 'with missing orderNumber' do
        it 'returns forbidden status' do
          post :payment_receipt, params: {
            hash: 'valid_hash',
            timestamp: '1234567890',
            transactionId: 'test_123',
            transactionType: 'Credit',
            transactionStatus: '1',
            transactionTotalAmount: '10000',
            transactionDate: '202401011200',
            transactionAcountType: 'registration',
            transactionResultCode: '0',
            transactionResultMessage: 'Approved'
          }
          expect(response).to have_http_status(:forbidden)
        end
      end
    end

    describe '#generate_hash' do
      before do
        sign_in user
        stub_nelnet_service
      end

      context 'in development environment' do
        before do
          allow(Rails.env).to receive(:development?).and_return(true)
          allow(Rails.application.credentials).to receive(:NELNET_SERVICE).and_return({
            DEVELOPMENT_KEY: 'dev_key',
            DEVELOPMENT_URL: 'https://dev.example.com',
            PRODUCTION_KEY: 'prod_key',
            PRODUCTION_URL: 'https://prod.example.com'
          })
        end

        it 'uses development credentials' do
          post :make_payment, params: { amount: '100' }
          expect(response.location).to include('https://dev.example.com')
        end
      end

      context 'in production environment' do
        before do
          allow(Rails.env).to receive(:development?).and_return(false)
          allow(Rails.env).to receive(:staging?).and_return(false)
          allow(Rails.application.credentials).to receive(:NELNET_SERVICE).and_return({
            SERVICE_SELECTOR: 'PROD',
            DEVELOPMENT_KEY: 'dev_key',
            DEVELOPMENT_URL: 'https://dev.example.com',
            PRODUCTION_KEY: 'prod_key',
            PRODUCTION_URL: 'https://prod.example.com'
          })
        end

        it 'uses production credentials' do
          post :make_payment, params: { amount: '100' }
          expect(response.location).to include('https://prod.example.com')
        end
      end

      it 'generates URL with correct parameters' do
        post :make_payment, params: { amount: '100' }
        expect(response.location).to include('orderNumber=')
        expect(response.location).to include('orderType=English Department Online')
        expect(response.location).to include('orderDescription=Bearriver Conference Fees')
        expect(response.location).to include('amountDue=10000')
        expect(response.location).to include('hash=')
      end

      it 'creates user account in correct format' do
        post :make_payment, params: { amount: '100' }
        expected_account = "#{user.email.partition('@').first}-#{user.id}"
        expect(response.location).to include("orderNumber=#{expected_account}")
      end

      it 'omits the secret key from the payment query string' do
        post :make_payment, params: { amount: '100' }

        expect(response.location).to include('https://nelnet-dev.example.test')
        expect(response.location).not_to include('test_development_key')
        expect(response.location).not_to include('key=')
        expect(response.location).to include('retriesAllowed=1')
        expect(response.location).to include('timestamp=')
      end
    end

    describe '#current_application' do
      before { sign_in user }

      it 'finds the current user\'s active conference application' do
        app = controller.send(:current_application)
        expect(app).to eq(application)
      end
    end
  end

  describe 'authentication and authorization' do
    describe 'before_action filters' do
      it 'skips verify_authenticity_token for payment_receipt' do
        # Test that payment_receipt can be called without CSRF token
        post :payment_receipt, params: {
          transactionType: 'Credit',
          transactionStatus: '1',
          transactionId: 'test_transaction_123',
          transactionTotalAmount: '10000',
          transactionDate: '202401011200',
          transactionAcountType: 'registration',
          transactionResultCode: '0',
          transactionResultMessage: 'Approved',
          orderNumber: "#{user.email.partition('@').first}-#{user.id}",
          timestamp: Time.current.to_i.to_s,
          hash: 'valid_hash_here'
        }
        expect(response).not_to have_http_status(:unprocessable_content)
      end

      it 'requires user authentication for most actions' do
        get :index
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end
end
